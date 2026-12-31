use std::collections::BTreeMap;
use std::path::Path;
use std::sync::Arc;
use std::{fs, io};

use concord_common::sync::lock;
use concord_config::mitm::module::ListEdit;
use concord_proto::types::{ApplySetup, ApplySource, ConfigApplyParams};
use concord_proto::ApiError;
use serde::Serialize;
use serde_json::{json, Value as Json};

use super::params::Params;
use super::sources::Sources;
use crate::fetch::Fetch;
use crate::files::{resolve, FINAL_CONFIG, PROVIDERS};
use crate::making::{self, on_parse_stack, Files, Final, Kept, LeftOut, Listed};
use crate::recipe::{HostFacts, Setup};
use crate::run::status::{Summary, Tailnet};
use crate::run::{Composed, Inputs, Made};
use crate::settings::edits::Edits;
use crate::settings::Settings;
use crate::state::State;
use crate::updates::{no_core, Now};

type Answer<T> = std::result::Result<T, ApiError>;

pub(super) struct Making<'a, N> {
    pub now: &'a N,
    pub credential: &'a str,
    pub log: &'a (dyn Fn(&str) + Send + Sync),
    pub last: &'a Kept,
    /// The run is paused, and the Core still listens.
    pub direct: bool,
}

struct Config<T> {
    settings: Settings,
    profile: Option<i64>,
    setup: Setup,
    bypasses: Option<ListEdit>,
    made: Answer<T>,
}

impl<N: Now> Making<'_, N> {
    /// Without a config the Core is told why, and runs the empty one. Fails where
    /// the Core that downloads what it lacks is not there, which says nothing of
    /// the config.
    pub async fn composed(&self, settings: &Settings, may_have_tun: bool) -> Answer<Composed> {
        let core = &self.now.core().ok_or_else(no_core)?;
        let mut download_failed = None;
        let config = self.config(Some(core), may_have_tun, &mut download_failed, |_, made| {
            Ok(made)
        });
        let config = config.await;
        // It may lack what could not be downloaded any more.
        if self.now.core().is_none() {
            return Err(no_core());
        }
        let read = config.as_ref().map(|config| &config.settings);
        let settings = &read.unwrap_or(settings).clone();
        let params = Params {
            settings,
            credential: self.credential,
            developer_build: self.now.host().developer_build,
        };
        let mut setup = ApplySetup {
            options: params.options(),
            host: Some(params.host()),
            ..ApplySetup::default()
        };
        if let Ok(Config {
            profile, setup: of, ..
        }) = &config
        {
            setup.selection = serde_json::from_value(of.selection().clone()).unwrap_or_default();
            setup.selection_seq = Some(of.collected());
            setup.label = profile.map(|profile| profile.to_string());
        }
        let own = config
            .as_ref()
            .ok()
            .map(|config| Arc::new(config.setup.own()));
        let made = config.and_then(|config| match &config.made {
            Ok(made) => Ok((made.clone(), config)),
            Err(error) => Err(error.clone()),
        });
        let patch_when_unchanged = text(&params.unchanged());
        let (made, config) = match made {
            Ok(made) => made,
            Err(error) => {
                let error = match error.data.kind() {
                    "rejected" => error,
                    _ => ApiError::rejected(format!("build profile: {}", error.message), false),
                };
                let source = ApplySource::Fallback {
                    reason: error.message.clone(),
                    setup,
                };
                return Ok(Composed {
                    profile: settings.current_profile(),
                    apply_params: text(&ConfigApplyParams { source }),
                    picks: BTreeMap::new(),
                    patch_when_unchanged,
                    made: Err(error),
                    stamps: String::new(),
                    general: Json::Null,
                    summary: None,
                    bypasses: None,
                    tailnet: Arc::default(),
                    own,
                    left_out: Default::default(),
                    download_failed,
                });
            }
        };
        let inbound = params.tailscale_inbound(&made.ports);
        let beside = json!([setup.options, setup.host, inbound]);
        setup.tailscale_inbound = Some(inbound);
        let picks = setup.selection.clone();
        let path = resolve(&self.now.host().home, FINAL_CONFIG);
        let source = ApplySource::Whole {
            path: path.to_string_lossy().into_owned(),
            sha256: Some(made.sha256.clone()),
            setup,
        };
        Ok(Composed {
            profile: config.profile,
            apply_params: text(&ConfigApplyParams { source }),
            picks,
            patch_when_unchanged,
            made: Ok(Made {
                sha256: made.sha256,
                beside: beside.to_string(),
            }),
            stamps: config.setup.stamps(self.now.host()),
            general: made.general,
            summary: Some(Summary {
                groups: made.groups,
                proxies: made.proxies,
                rules: made.rules,
                mitm: settings.decrypts(),
            }),
            bypasses: config.bypasses,
            tailnet: Arc::new(Tailnet {
                settings: settings.tailscale().json().clone(),
                dialer: config.setup.tailnet_dialer(),
            }),
            own,
            left_out: LeftOut {
                off_tailnet: config.setup.off_tailnet(),
                ..made.left_out
            },
            download_failed,
        })
    }

    pub async fn listed(&self, may_have_tun: bool) -> Answer<Listed> {
        let core = self.now.core();
        let read = |files: &Files, made: Final| Ok((files.text()?, made.sha256));
        let config = self
            .config(core.as_ref(), may_have_tun, &mut None, read)
            .await?;
        let (text, sha256) = config.made?;
        let host = self.now.host().clone();
        // Apart from what holds `last`, which a start waits for.
        let listing = on_parse_stack(move || {
            let picks = config.setup.selection().clone();
            let picks = serde_json::from_value(picks).unwrap_or_default();
            let test_url = config.settings.patch().text("test-url");
            Files::of(&host).listed(&text, sha256, config.profile, &picks, test_url)
        });
        listing.await?
    }

    /// Without a Core nothing is downloaded, and no rule set of the app's is told apart.
    /// `has_no_file` in `run/events.rs` relies on the downloads being waited for here.
    async fn config<T: Send + 'static>(
        &self,
        core: Option<&N::Core>,
        may_have_tun: bool,
        download_failed: &mut Option<ApiError>,
        read_made: impl FnOnce(&Files, Final) -> Answer<T> + Send + 'static,
    ) -> Answer<Config<T>> {
        let (now, host) = (self.now, self.now.host());
        let (state, mut warnings) = (now.state(), vec![]);
        let net = now.net();
        let fetch = core.map(|core| Fetch {
            core: Some(core),
            net,
            state,
            host,
        });
        let read = |state: &mut State| {
            let setup = Setup::read_current(&state.database.conn, state.settings())?;
            let profile = setup.profile();
            if profile.is_some() && profile != state.settings().current_profile() {
                state.edit(Edits::default().set("/currentProfileId", profile))?;
            }
            Ok((profile, state.settings(), setup))
        };
        let (profile, _, setup) = state.run(read).await?;
        if let Some(fetch) = &fetch {
            if let Some(profile) = profile {
                *download_failed = fetch.missing_subscription(profile).await.err();
            }
            let tunnel_up = now.is_tunnel_up();
            fetch.rule_sets(&setup, tunnel_up, &mut warnings).await;
        }
        // The profile may be gone or edited by now. A custom one has one place for
        // its source, so what is read here is written before anything is read again.
        let facts = host.clone();
        let read = state.run(move |state| {
            let (profile, settings, setup) = read(state)?;
            let made = profile.map(|profile| make_directories(&facts.home, profile));
            let source = setup.source(&facts, None);
            Ok((profile, settings, setup, source, made))
        });
        let (profile, settings, setup, source, made) = read.await?;
        let source = match source {
            Ok(source) => source,
            Err(error) => {
                discard(host, self.last).await;
                return Err(error.into());
            }
        };
        let failed = made.and_then(|made| made.err());
        warnings.extend(failed.map(|error| error.to_string()));
        let (facts, last) = (host.clone(), self.last.clone());
        let setup = match self.direct {
            true => setup.sent_direct(),
            false => setup,
        };
        let making = on_parse_stack(move || {
            let recipe = setup.recipe(&facts, may_have_tun, source);
            let (said, made) = making::config(&facts, &recipe, &last, read_made);
            warnings.extend_from_slice(&recipe.warnings);
            warnings.extend(said);
            let config = Config {
                bypasses: recipe.bypasses,
                setup,
                settings,
                profile,
                made,
            };
            (warnings, config)
        });
        let (warnings, config) = making.await?;
        warnings.iter().for_each(|warning| (self.log)(warning));
        Ok(config)
    }
}

impl Sources {
    pub(super) async fn fake_ip(&self) -> Answer<Vec<String>> {
        let facts = self.host.clone();
        let read = self.state.run(move |state| {
            let setup = Setup::read_current(&state.database.conn, state.settings())?;
            let source = setup.source(&facts, None)?;
            Ok((setup, source))
        });
        let (setup, source) = read.await?;
        let (host, last, tun) = (self.host.clone(), self.last.clone(), self.wants_tun());
        let making = on_parse_stack(move || {
            making::fake_ip(&host, &setup.recipe(&host, tun, source), &last)
        });
        let (said, ranges) = making.await?;
        said.iter().for_each(|line| (self.log)(line));
        Ok(ranges)
    }
}

/// Beside the threads that serve, as whoever makes a config holds `last`.
pub(super) async fn discard(host: &HostFacts, last: &Kept) {
    let (host, last) = (host.clone(), last.clone());
    let discarded = on_parse_stack(move || lock(&last).discard(&host));
    let _ = discarded.await;
}

fn text(params: &impl Serialize) -> String {
    serde_json::to_string(params).expect("what the Core takes has text keys")
}

/// One a Core running elevated made may be out of reach until it does again.
fn make_directories(home: &Path, profile: i64) -> io::Result<()> {
    ["proxies", "rules"].iter().try_for_each(|kind| {
        fs::create_dir_all(resolve(home, &format!("{PROVIDERS}/{profile}/{kind}")))
    })
}

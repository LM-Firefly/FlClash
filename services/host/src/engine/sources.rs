use std::net::Ipv4Addr;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock, Weak};

use concord_common::sync::lock;
use concord_config::mitm::module::ListEdit;
use concord_proto::types::{ResourcePhase, UsageBatch};
use concord_proto::ApiError;
use futures_util::future::BoxFuture;
#[cfg(any(test, extension))]
use mcp::handed::CALLS;
use serde::Deserialize;
use serde_json::{json, Value as Json};
use tokio::sync::watch;

use super::compose::{discard, Making};
use super::params::Params;
use super::provided::Provided;
use super::records::Records;
use super::saves;
use super::texts::Texts;
use crate::fetch::Fetch;
use crate::icon_cache::Icons;
use crate::making::{Kept, Listed};
use crate::net::{Net, Proxy, Site, Terms};
use crate::recipe::{HostFacts, HostKind};
use crate::relay::{Caller, Relay};
use crate::run::gathering::Gathering;
use crate::run::replay::Record;
use crate::run::status::{self, unreachable_port, NoticeKind, Requests};
use crate::run::{Composed, Inputs, Saved, Syncing, Write};
use crate::settings::Settings;
use crate::state::{Shown, State};
use crate::updates::{Item, Now, Router, GEO_FILES};
use crate::usage::Usage;
use crate::worker::Worker;

/// The app's state as what the Core is run with.
pub(crate) struct Sources {
    pub state: Arc<Worker<State>>,
    pub usage: Arc<Worker<Usage>>,
    pub icons: Arc<Worker<Icons>>,
    pub settings: Shown,
    pub host: HostFacts,
    pub net: Net,
    /// Android's, which decides what the Core may ask of the system.
    pub sdk_int: Option<u32>,
    /// At boot or login, if the user has it do so.
    pub starts_itself: bool,
    /// The package of this app, which Android alone has a use for.
    pub own_app: String,
    pub relay: Relay,
    /// The Core inside the app where another one routes the traffic.
    pub reader: Option<Relay>,
    pub alone: Mutex<Alone>,
    pub record: Option<Record>,
    pub status: OnceLock<Arc<status::Shown>>,
    pub last: Kept,
    /// Of the modules in the last config that could be made.
    pub bypasses: watch::Sender<Option<ListEdit>>,
    /// Of what a config is made of, while no Core is there.
    pub changes: watch::Sender<()>,
    pub provided: tokio::sync::Mutex<Provided>,
    pub records: Arc<Records>,
    /// What the app found the system has it speak.
    pub language: watch::Sender<Option<String>>,
    /// What the extension reads and writes too.
    #[cfg(any(test, extension))]
    pub shared: Option<PathBuf>,
    pub log: Box<dyn Fn(&str) + Send + Sync>,
}

#[derive(Default, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(default)]
pub(crate) struct Alone {
    #[serde(skip)]
    pub has_app: bool,
    /// The fingerprint of the MITM CA, where the device trusts it.
    pub trusted_ca: Option<String>,
    /// What an app of before the Core saved its config was set up with.
    pub legacy: Json,
}

impl Sources {
    pub fn shown(&self) -> Result<(Settings, String), ApiError> {
        let shown = self.settings.borrow().clone();
        shown.ok_or_else(closed)
    }

    /// The last ones there were; the defaults only once the state is closed.
    fn latest(&self) -> (Settings, String) {
        self.shown()
            .unwrap_or_else(|_| (Settings::read(&json!({})), String::new()))
    }

    /// In the language of the setting, or the app's, or the one it began with.
    pub(super) fn texts(&self, settings: &Settings) -> &'static Texts {
        let told = self.language.borrow();
        let own = Some(settings.app().text("locale")).filter(|locale| !locale.is_empty());
        Texts::of(own.or(told.as_deref()).unwrap_or(&self.host.language))
    }

    pub(super) fn accepted(&self) -> PathBuf {
        self.host.home.join("accepted.json")
    }

    /// Takes its place among the writes before it returns.
    pub(crate) fn collect_but(
        &self,
        is_picking: impl Fn(i64, &str) -> bool + Send + 'static,
        waits: bool,
    ) -> BoxFuture<'static, ()> {
        let accepted = self.accepted();
        let collected = self.state.run(move |state| {
            if let Err(error) = saves::collect_saved(state, &accepted, is_picking, waits) {
                state.log(&format!("the picks the Core saved are not taken: {error}"));
            }
            Ok(())
        });
        Box::pin(async move { drop(collected.await) })
    }

    /// Of the extension, where the calls came to that.
    #[cfg(any(test, extension))]
    pub async fn take_calls(&self) {
        let Some(shared) = &self.shared else {
            return;
        };
        let left = shared.join(CALLS);
        let taken = self.usage.run(move |usage| Ok(usage.take_calls(&left)?));
        let lost = taken.await.unwrap_or_else(|error| vec![error.message]);
        for why in lost {
            (self.log)(&format!("calls that were left are not counted: {why}"));
        }
    }

    fn status(&self) -> status::Status {
        let shown = self.status.get().map(|shown| shown.status());
        shown.unwrap_or_default()
    }

    fn proxy(&self, settings: &Settings, credential: String) -> Result<Option<Proxy>, ApiError> {
        let status = self.status();
        match status.requests {
            Requests::Direct => return Ok(None),
            // The status hears of a Core that went only in its turn.
            Requests::Core if self.relay.caller().is_some() => {}
            Requests::Core | Requests::Nowhere => {
                status.check_port()?;
                return Err(unreachable_port("the Core is away"));
            }
        }
        let port = settings.patch()["mixed-port"].as_u64();
        let mixed = port.and_then(|port| Some((Ipv4Addr::LOCALHOST, port.try_into().ok()?).into()));
        let address = status.system_proxy.or(mixed);
        let address = address.ok_or_else(|| ApiError::internal("the mixed port is not a port"))?;
        Ok(Some(Proxy {
            address,
            credential,
        }))
    }

    pub async fn listed(&self) -> Result<Listed, ApiError> {
        let (_, credential) = self.latest();
        self.making(&credential).listed(self.wants_tun()).await
    }

    fn making<'a>(&'a self, credential: &'a str) -> Making<'a, Self> {
        Making {
            now: self,
            credential,
            log: &*self.log,
            last: &self.last,
            direct: self.status().direct,
        }
    }
}

fn closed() -> ApiError {
    ApiError::unavailable("settings", "the state is closed")
}

/// Weak, for the sources have the requests that ask it.
impl Site for Weak<Sources> {
    fn terms(&self) -> Result<Terms, ApiError> {
        let sources = self.upgrade().ok_or_else(closed)?;
        let (settings, credential) = sources.shown()?;
        let user_agent = settings.user_agent().unwrap_or(&sources.host.user_agent);
        Ok(Terms {
            user_agent: user_agent.to_owned(),
            checks_certificates: settings.checks_certificates(),
            proxy: sources.proxy(&settings, credential),
        })
    }

    fn log(&self, line: &str) {
        if let Some(sources) = self.upgrade() {
            (sources.log)(line);
        }
    }
}

impl Now for Sources {
    type Core = Caller;

    fn state(&self) -> &Worker<State> {
        &self.state
    }

    fn host(&self) -> &HostFacts {
        &self.host
    }

    fn net(&self) -> &Net {
        &self.net
    }

    fn settings(&self) -> Result<Settings, ApiError> {
        Ok(self.shown()?.0)
    }

    fn core(&self) -> Option<Caller> {
        self.reader.as_ref().unwrap_or(&self.relay).caller()
    }

    fn router(&self) -> Option<Router<Caller>> {
        let takes_requests = self.status().takes_requests();
        let core = match takes_requests {
            true => self.relay.caller(),
            false => self.core(),
        };
        Some(Router {
            core: core?,
            is_followed: takes_requests || self.reader.is_none(),
        })
    }

    fn is_tunnel_up(&self) -> bool {
        self.status().tunnel_up == Some(true)
    }
}

impl Inputs for Sources {
    async fn compose(&self, may_have_tun: bool, sync: Syncing) -> Result<Composed, ApiError> {
        self.end_downloads().await;
        self.collect(sync, self.relay.caller().is_some()).await;
        let (settings, credential) = self.latest();
        let making = self.making(&credential);
        let composed = making.composed(&settings, may_have_tun).await?;
        if composed.made.is_ok() {
            self.bypasses.send_replace(composed.bypasses.clone());
        }
        Ok(composed)
    }

    fn changed(&self) {
        self.changes.send_replace(());
        if let Some(shown) = self.status.get() {
            shown.edit(|status| status.config_edits += 1);
        }
    }

    async fn discard(&self) {
        discard(&self.host, &self.last).await;
    }

    async fn patch_params(&self, may_have_tun: bool) -> String {
        let (mut settings, credential) = self.latest();
        if self.status().direct {
            settings = settings.sent_direct();
        }
        let params = Params {
            settings: &settings,
            credential: &credential,
            developer_build: self.host.developer_build,
        };
        serde_json::to_string(&params.patch(may_have_tun)).expect("a patch has text keys")
    }

    fn init_params(&self) -> String {
        let mut params = json!({"home": self.host.home});
        if let Some(sdk_int) = self.sdk_int {
            params["sdkInt"] = sdk_int.into();
        }
        params.to_string()
    }

    fn pick(&self, profile: i64, group: &str, proxy: &str, saved: Saved) {
        if self.relay.caller().is_none() {
            drop(self.collect_but(|_, _| false, true));
        }
        let (group, proxy) = (group.to_owned(), proxy.to_owned());
        drop(self.state.run(move |state| {
            let before = saves::pick(state, profile, &group, &proxy);
            saved(before.map_err(ApiError::from));
            Ok(())
        }));
    }

    async fn undo_pick(
        &self,
        profile: i64,
        group: &str,
        picked: &str,
        before: &str,
    ) -> Result<(), ApiError> {
        let [group, picked, before] = [group, picked, before].map(str::to_owned);
        let undo =
            move |state: &mut State| saves::undo_pick(state, profile, &group, &picked, &before);
        self.state.change(undo).await
    }

    fn adopt(
        &self,
        mut changes: Vec<Write>,
        sync: Syncing,
    ) -> BoxFuture<'static, Result<Option<u16>, ApiError>> {
        let status = self.status();
        let adopt = move |state: &mut State| {
            changes.retain(|write| lock(&sync).still_takes(write));
            let is_picking = |profile, group: &str| lock(&sync).is_picking(profile, group);
            saves::adopt(state, changes, &status, is_picking)
        };
        Box::pin(self.state.change(adopt))
    }

    fn collect(&self, sync: Syncing, waits: bool) -> BoxFuture<'static, ()> {
        let is_picking = move |profile, group: &str| lock(&sync).is_picking(profile, group);
        self.collect_but(is_picking, waits)
    }

    fn adopted(&self) -> BoxFuture<'static, ()> {
        let passed = self.state.run(|_| Ok(()));
        Box::pin(async move { drop(passed.await) })
    }

    fn words(&self, kind: NoticeKind, detail: &Json) -> String {
        let (settings, _) = self.latest();
        let port = &settings.patch()["mixed-port"];
        self.texts(&settings).notice(kind, detail, port)
    }

    fn note_geo(&self, told: Option<(String, ResourcePhase, String)>) {
        drop(self.state.change(|state| {
            let downloads = &mut state.downloads;
            let Some((name, phase, error)) = told else {
                downloads.forget_geo();
                return Ok(());
            };
            if let Some(name) = GEO_FILES.into_iter().find(|known| *known == name) {
                downloads.take_geo(Item::Geo(name), phase, error);
            }
            Ok(())
        }));
    }

    async fn record_rule_sets(&self) {
        if !self.host.kind().leaves_rule_sets_to_core() {
            return;
        }
        let Some(core) = self.core() else {
            return;
        };
        let fetch = Fetch {
            core: Some(&core),
            net: &self.net,
            state: &self.state,
            host: &self.host,
        };
        let mut warnings = vec![];
        if let Err(error) = fetch.record_rule_sets(&mut warnings).await {
            warnings.push(error.to_string());
        }
        for warning in warnings {
            (self.log)(&format!("downloaded rule sets: {warning}"));
        }
    }

    fn starts_run(&self) -> bool {
        self.host.kind() != HostKind::Tunnel
    }

    fn replay(&self) -> Option<String> {
        let alone = lock(&self.alone);
        if self.record.is_none() || !self.starts_run() || alone.has_app {
            return None;
        }
        let (settings, credential) = self.latest();
        let params = Params {
            settings: &settings,
            credential: &credential,
            developer_build: self.host.developer_build,
        };
        let legacy = serde_json::from_value(alone.legacy.clone()).ok();
        let replay = params.replay(alone.trusted_ca.clone(), legacy);
        Some(serde_json::to_string(&replay).expect("a replay has text keys"))
    }

    fn record(&self) -> Option<&Record> {
        self.record.as_ref()
    }

    fn may_pause(&self) -> bool {
        self.latest().0.on_demand().enable
    }

    /// The ports of a developer's build are those of the app installed beside it.
    fn may_listen(&self) -> bool {
        self.starts_run() && !self.host.developer_build
    }

    /// A desktop's backup leaves it on in the settings of a phone.
    fn wants_tun(&self) -> bool {
        let is_on = self.latest().0.asks_for_tun();
        is_on && self.host.kind() == HostKind::Desktop && !self.host.developer_build
    }

    fn minds_tun(&self) -> bool {
        self.wants_tun() || self.host.kind() == HostKind::Android
    }

    fn closes_connections(&self) -> bool {
        self.latest().0.app()["closeConnections"] == true
    }

    fn records_usage(&self) -> bool {
        self.latest().0.records_usage()
    }

    async fn store_usage(&self, batch: UsageBatch) -> Result<(), ApiError> {
        let stored = self.usage.run(move |usage| Ok(usage.store(&[batch])?));
        stored.await
    }

    fn gathering(&self) -> &Gathering {
        self.records.gathering()
    }
}

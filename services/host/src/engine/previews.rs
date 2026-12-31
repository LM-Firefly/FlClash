//! What a config is or would be, for others than the Core that is to run it.

use std::collections::BTreeSet;
use std::sync::Arc;

use concord_config::ProfileOutbound;
use concord_proto::ApiError;
use serde::Serialize;
use serde_json::value::RawValue;
use serde_json::Value as Json;

use super::asked::of_config;
use super::control::Engine;
use super::sources::Sources;
use crate::api::commands;
use crate::fetch::Staged;
use crate::making::{self, on_parse_stack, Landing, LandingChoices};
use crate::queries::{Empty, Profile};
use crate::recipe::{self, is_reserved, Outbound, ProfilePreview, Setup};
use crate::rows;
use crate::run::status::NoticeKind;
use crate::run::Inputs;
use crate::schema::CUSTOM_PROXIES;
use crate::updates::Now;

type Answer<T> = Result<T, ApiError>;

commands! {
    "run.dial_targets": Profile => ProfilePreview = |engine, of| async move {
        dial_targets(&*engine.sources, of).await
    };
    "run.landing_choices": Profile => LandingChoices = |engine, of| async move {
        landing_choices(&*engine.sources, of).await
    };
    "run.landings": Profile => Vec<Landing> = |engine, of| async move {
        landings(&engine.sources, of).await
    };
    "run.outbounds": Profile => ProfilePreview = |engine, of| async move {
        outbounds(&*engine.sources, of).await
    };
    "run.preview": Profile => String = |engine, of| async move {
        document(&engine.sources, of).await
    };
}

/// For whoever starts the Core: the params of its `config.apply`, and the VPN
/// options after the last edit, which the topic may not show yet.
#[derive(Serialize)]
pub(super) struct Carried {
    number: u64,
    apply: Box<RawValue>,
    options: Json,
    /// Whether the network would pause a run started now.
    #[serde(rename = "pausesHere")]
    pauses_here: bool,
}

pub(super) async fn compose(engine: Arc<Engine>, _: Empty) -> Answer<Carried> {
    let (sources, run) = (&engine.sources, engine.core.run());
    let composed = sources.compose(sources.wants_tun(), run.sync()).await?;
    if let Some(why) = composed.download_failed {
        run.shown().failed(NoticeKind::DownloadFailed, &why);
    }
    // The extension could only say that it was given none.
    let made = composed.made?;
    let apply = RawValue::from_string(composed.apply_params.clone());
    let options = engine.options.make().await?;
    Ok(Carried {
        pauses_here: run.listening().is_paused(),
        number: run.carry(
            composed.profile,
            made,
            composed.stamps,
            composed.apply_params,
        ),
        apply: apply.map_err(|error| ApiError::internal(error.to_string()))?,
        options,
    })
}

async fn setup(now: &impl Now, profile: i64) -> Answer<Setup> {
    let read = now.state().run(move |state| {
        let settings = state.settings();
        Ok(Setup::read(&state.database.conn, settings, Some(profile))?)
    });
    read.await
}

/// The whole config, whose source is not in the place of the one that runs.
async fn document(sources: &Sources, Profile { profile }: Profile) -> Answer<String> {
    let host = sources.host().clone();
    let staged = Staged::new(&host.home)?;
    let setup = setup(sources, profile).await?;
    let source = setup.source(&host, Some(&staged.entry))?;
    let made = on_parse_stack(move || making::document(&host, &setup.recipe(&host, true, source)));
    let (said, text) = made.await?;
    said.iter().for_each(|line| (sources.log)(line));
    text
}

/// What becomes of each link in the config the profile makes now, whether or not it runs.
async fn landings(sources: &Sources, Profile { profile }: Profile) -> Answer<Vec<Landing>> {
    let setup = setup(sources, profile).await?;
    if setup.chain().is_none() {
        return Ok(vec![]);
    }
    let host = sources.host().clone();
    let source = setup.source(&host, None)?;
    let made = on_parse_stack(move || making::landings(&host, &setup.recipe(&host, true, source)));
    let (said, landings) = made.await?;
    said.iter().for_each(|line| (sources.log)(line));
    landings
}

async fn landing_choices(now: &impl Now, Profile { profile }: Profile) -> Answer<LandingChoices> {
    let setup = setup(now, profile).await?;
    let own = now.state().run(|state| {
        let own = rows::read(&state.database.conn, &CUSTOM_PROXIES, "", [])?;
        Ok(recipe::rows(own))
    });
    let own = own.await?;
    let host = now.host().clone();
    let compose = setup.stored_source(&host.home, profile)?;
    on_parse_stack(move || making::landing_choices(&host, compose.into(), &own)).await?
}

/// Whether the Core would run what is not stored yet, with the text at `entry` where given.
pub(crate) async fn check(sources: &Sources, setup: Setup, entry: Option<&str>) -> Answer<()> {
    let host = sources.host().clone();
    let staged = Staged::new(&host.home)?;
    let mut source = setup.source(&host, Some(&staged.entry))?;
    if let Some(entry) = entry {
        source = source.reading(&host.home, entry);
    }
    let made = on_parse_stack(move || making::check(&host, &setup.recipe(&host, true, source)));
    let (said, checked) = made.await?;
    said.iter().for_each(|line| (sources.log)(line));
    checked.map_err(of_config)
}

/// What the profile has before anything is patched into it.
async fn outbounds(now: &impl Now, Profile { profile }: Profile) -> Answer<ProfilePreview> {
    let setup = setup(now, profile).await?;
    if let Some(own) = setup.own_outbounds() {
        return Ok(own);
    }
    let host = now.host().clone();
    let compose = setup.stored_source(&host.home, profile)?;
    let found = on_parse_stack(move || making::outbounds(&host, compose.into()));
    let found = found.await??;
    let named = |outbounds: Vec<ProfileOutbound>| {
        let told = |ProfileOutbound { name, kind, .. }| Outbound { name, kind };
        outbounds.into_iter().map(told).collect()
    };
    Ok(ProfilePreview {
        proxies: named(found.proxies),
        proxy_groups: named(found.proxy_groups),
        match_rules: Some(found.match_rules),
    })
}

async fn dial_targets(now: &impl Now, of: Profile) -> Answer<ProfilePreview> {
    let mut found = outbounds(now, of).await?;
    found
        .proxy_groups
        .retain(|group| may_be_dialed(&group.name));
    // A profile's group may be called as the one the Core adds, and hides it.
    let is_added = |proxy: &Outbound| proxy.name == "GLOBAL";
    found
        .proxies
        .retain(|proxy| may_be_dialed(&proxy.name) && !is_added(proxy));
    found.match_rules = None;
    Ok(found)
}

/// Of the profile's own, as they come in its config.
pub(super) async fn groups(now: &impl Now, profile: i64) -> Answer<Vec<Outbound>> {
    Ok(outbounds(now, Profile { profile }).await?.proxy_groups)
}

pub(super) async fn dialers(now: &impl Now, profile: i64) -> Answer<BTreeSet<String>> {
    let found = dial_targets(now, Profile { profile }).await?;
    let all = found.proxy_groups.into_iter().chain(found.proxies);
    Ok(all.map(|outbound| outbound.name).collect())
}

fn may_be_dialed(name: &str) -> bool {
    !name.trim().is_empty() && !is_reserved(name)
}

use std::collections::BTreeMap;

use concord_proto::ApiError;
use serde::de::IgnoredAny;
use serde::Deserialize;

use super::control::{Begin, Engine, Observed, Start};
#[cfg(test)]
use super::default_network::NETWORK;
#[cfg(test)]
use crate::api::TopicSpec;
use crate::api::{commands, Topic};
use crate::on_demand::{Kind, Network, WifiSsidPermission};
use crate::queries::Empty;
use crate::settings::edits::Edits;
use crate::updates::no_core;
use crate::usage;
use crate::usage::calls::Calls;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Apply {
    #[serde(default)]
    force: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Pick {
    /// The one the client shows, which may not be the current one any more.
    profile: i64,
    group: String,
    /// Empty to forget the pick.
    proxy: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Autostart {
    enabled: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Below {
    /// None while there is no network.
    kind: Option<Kind>,
    ssid: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct WifiPermission {
    asks: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Found {
    /// None where the system does not trust the CA, or there is none.
    fingerprint: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Resume {
    on: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Pending {
    running: bool,
}

/// The Core decrypts only with the CA by this fingerprint.
pub(super) fn trusted(fingerprint: Option<String>) -> Edits {
    Edits::default().set("/patchClashConfig/mitm/trusted-fingerprint", fingerprint)
}

/// Whether the system starts the app at login, none until it was asked.
pub(crate) const AUTOSTART: Topic<Option<bool>> = Topic::new("autostart");
/// Why the system refuses the hotkey of an action, by the action's name.
pub(crate) const HOTKEYS: Topic<BTreeMap<String, String>> = Topic::new("hotkeys");

#[cfg(test)]
pub(crate) fn topics() -> Vec<TopicSpec> {
    vec![AUTOSTART.spec(), HOTKEYS.spec(), NETWORK.spec()]
}

commands! {
    "autostart.set": Autostart => () = |engine, Autostart { enabled }| engine.set_autostart(enabled);
    "run.apply": Apply => () = |engine, Apply { force }| engine.core.apply(force);
    "run.apply_later": Empty = |engine, _, _| {
        engine.while_open()?.run().apply_later(false);
        Ok(())
    };
    "run.apply_own": Empty => () = |engine, _| engine.apply_own();
    "run.begin": Begin = Engine::begin;
    "run.network": Below = |engine, _, Below { kind, ssid }| {
        let network = kind.map(|kind| Network { kind, ssid });
        engine.core.run().listening().network(network);
        Ok(())
    };
    "run.observed": Observed = Engine::observed;
    "run.pending": Pending = |engine, _, Pending { running }| {
        engine.core.run().listening().pending(running);
        Ok(())
    };
    "run.pick": Pick => () = |engine, pick| engine.pick(pick.profile, pick.group, pick.proxy);
    "run.read_ca": Empty => () = |engine, _| async move {
        let core = engine.sources.relay.caller().ok_or_else(no_core)?;
        let read = core.call("mitm.certificate", "{}").result::<IgnoredAny>();
        read.await.map(drop)
    };
    "run.renew": Empty = |engine, _, _| {
        engine.core.run().listening().renew();
        Ok(())
    };
    "run.restart": Empty => () = |engine, _| engine.core.restart();
    "run.resume": Resume = |engine, _, Resume { on }| {
        engine.while_open()?.run().listening().resume(on)
    };
    "run.retry_proxy": Empty = |engine, _, _| {
        engine.while_open()?.retry_proxy();
        Ok(())
    };
    "run.retry_tun": Empty = |engine, _, _| {
        engine.while_open()?.retry_tun();
        Ok(())
    };
    "run.start": Start = Engine::start_run;
    "run.stop": Empty = |engine, _, _| engine.while_open()?.stop();
    "run.toggle": Start = Engine::toggle_run;
    "run.wifi_permission": Empty = |engine, _, _| {
        engine.wifi_permission.notify_one();
        Ok(())
    };
    "trust.found": Found = |engine, state, Found { fingerprint }| {
        engine.edit(state, trusted(fingerprint))
    };
    "wifi.permission": WifiPermission => WifiSsidPermission = |engine, WifiPermission { asks }| async move {
        let permission = engine.core.wifi_permission(asks).await;
        permission.ok_or_else(|| ApiError::unavailable("wifi", "the app asks for it itself"))
    };
    "usage.collect": Empty = |engine, _, _| {
        engine.core.collect_usage();
        Ok(())
    };
    "mcp.calls": Empty => Calls = |engine, _| async move {
        #[cfg(any(test, extension))]
        engine.sources.take_calls().await;
        engine.sources.usage.run(|usage| Ok(usage.calls()?)).await
    };
    "usage.import": usage::Files => () = |engine, files| async move {
        let sources = &engine.sources;
        usage::import(&sources.usage, files, &*sources.log).await
    };
}

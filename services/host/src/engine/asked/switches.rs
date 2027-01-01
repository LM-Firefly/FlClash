//! The settings that can be switched: the mode, what is captured or logged, and what FlClash takes
//! over of the system.

#[cfg(desktop)]
use std::env;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::ApiError;
use query::offered::Needs;
#[cfg(desktop)]
use query::status::Failure;
use serde_json::{json, Value as Json};
use tokio::time::{sleep, timeout};

use super::given::{Mode, SetMode, Turn};
#[cfg(desktop)]
use super::no;
#[cfg(desktop)]
use super::writing::RUNS_WITHIN;
use super::{Answer, Asker, Permit};
use crate::engine::control::Engine;
use crate::run::status::CoreState;
#[cfg(desktop)]
use crate::run::status::{NoticeKind, Status, Takeover};
use crate::settings::edits::Edits;
use crate::settings::Settings;

const DECRYPTION_OFF: &str = "decryption_off";
const ASKED_EVERY: Duration = Duration::from_millis(250);
const TAKEN_WITHIN: Duration = Duration::from_secs(10);

/// A setting the Core is told of by itself, and where it says what it has.
struct Switch {
    path: &'static str,
    method: &'static str,
    params: &'static str,
    field: &'static str,
}

const MODE: Switch = Switch {
    path: "/patchClashConfig/mode",
    method: "config.general",
    params: "{}",
    field: "mode",
};
const CAPTURE: Switch = Switch {
    path: "/patchClashConfig/mitm/capture",
    method: "mitm.query",
    params: r#"{"limit":1}"#,
    field: "capturing",
};

const CORE_LOGS: &str = "/appSettingProps/openLogs";

#[cfg(desktop)]
const NOT_AUTHORIZED: &str = "not_authorized";
#[cfg(desktop)]
const NOT_SWITCHED: &str = "not_switched";
#[cfg(desktop)]
const STILL_WAITING: &str = "still_waiting";
#[cfg(desktop)]
const NOT_IN_IMAGE: &str =
    "An AppImage cannot use TUN, so nothing was changed. Install the deb or \
    the rpm instead.";
#[cfg(desktop)]
const NO_RIGHTS: &str =
    "FlClash has no permission for a TUN yet, so nothing was changed. Give it in \
    FlClash itself: turn on Tools > Network > TUN there and confirm.";

/// What the system itself has to be changed for.
#[cfg(desktop)]
struct System {
    path: &'static str,
    field: &'static str,
    name: &'static str,
    of: fn(&Status) -> &Takeover,
    /// Off, but not yet taken back from the system.
    is_left: fn(&Status) -> bool,
    retry: fn(&Engine),
}

#[cfg(desktop)]
const TUN: System = System {
    path: "/patchClashConfig/tun/enable",
    field: "tun",
    name: "TUN",
    of: |status| &status.tun,
    is_left: |_| false,
    retry: |engine| engine.core.retry_tun(),
};
#[cfg(desktop)]
const SYSTEM_PROXY: System = System {
    path: "/networkProps/systemProxy",
    field: "system_proxy",
    name: "The system proxy",
    of: |status| &status.proxy,
    is_left: |status| status.proxy_is_ours,
    retry: |engine| engine.core.retry_proxy(),
};

pub(super) async fn set_mode(engine: &Arc<Engine>, asker: Asker, of: SetMode) -> Answer<Json> {
    let permit = asker.permit(Needs::Nothing);
    let pause_hides = of.mode != Mode::Direct;
    let to = json!(of.mode);
    MODE.turn(engine, permit, to, pause_hides, |_| Ok(())).await
}

pub(super) async fn capture(
    engine: &Arc<Engine>,
    asker: Asker,
    Turn { enabled }: Turn,
) -> Answer<Json> {
    let may_be = move |settings: &Settings| match enabled && !settings.decrypts() {
        true => {
            let why = "HTTPS decryption is off. It can only be turned on in FlClash itself, under \
                       Tools > HTTPS decryption.";
            Err(ApiError::rejected_because(DECRYPTION_OFF, why))
        }
        false => Ok(()),
    };
    let permit = asker.permit(Needs::Trust);
    CAPTURE
        .turn(engine, permit, enabled.into(), false, may_be)
        .await
}

pub(super) async fn core_logs(
    engine: &Arc<Engine>,
    asker: Asker,
    Turn { enabled }: Turn,
) -> Answer<Json> {
    let permit = asker.permit(Needs::Trust);
    save(engine, permit, CORE_LOGS, enabled.into(), |_| Ok(())).await?;
    Ok(json!({"saved": true, "core_logs": enabled, "in_effect": true}))
}

#[cfg(desktop)]
pub(super) async fn tun(engine: &Arc<Engine>, asker: Asker, of: Turn) -> Answer<Json> {
    if of.enabled && engine.sources.host.developer_build {
        return Err(no("A developer build has no TUN"));
    }
    if of.enabled && !engine.core.may_have_tun().await {
        let why = match env::var_os("APPIMAGE") {
            Some(_) => NOT_IN_IMAGE,
            None => NO_RIGHTS,
        };
        return Err(ApiError::rejected_because(NOT_AUTHORIZED, why));
    }
    TUN.turn(engine, asker, of.enabled).await
}

#[cfg(desktop)]
pub(super) async fn system_proxy(engine: &Arc<Engine>, asker: Asker, of: Turn) -> Answer<Json> {
    SYSTEM_PROXY.turn(engine, asker, of.enabled).await
}

/// What the setting was.
async fn save(
    engine: &Arc<Engine>,
    permit: Permit,
    path: &'static str,
    to: Json,
    may_be: impl FnOnce(&Settings) -> Answer<()> + Send + 'static,
) -> Answer<Json> {
    let editor = engine.clone();
    let stored = engine.sources.state.change(move |state| {
        let settings = state.settings();
        may_be(&settings)?;
        permit.check(state)?;
        editor.edit(state, Edits::default().set(path, to))?;
        Ok(settings.json().pointer(path).cloned().unwrap_or_default())
    });
    stored.await
}

#[cfg(desktop)]
impl System {
    async fn turn(&self, engine: &Arc<Engine>, asker: Asker, enabled: bool) -> Answer<Json> {
        let permit = asker.permit(Needs::Trust);
        let state = if enabled { "on" } else { "off" };
        let shown = engine.core.run().shown();
        let (before, noticed) = (shown.status(), *shown.noticed().borrow());
        let was_left = matches!((self.of)(&before), Takeover::Off) && (self.is_left)(&before);
        let was = save(engine, permit, self.path, enabled.into(), |_| Ok(())).await?;
        if enabled || was_left {
            (self.retry)(engine);
        }
        let taken = timeout(RUNS_WITHIN, self.why_not(engine, enabled, noticed)).await;
        let why_not = match taken {
            Ok(Ok(why_not)) => why_not,
            Ok(Err(why)) => {
                let mut told = format!("{} could not be turned {state}: {why}", self.name);
                if !enabled {
                    told += "\nIt is saved as off, but the system still has it.";
                } else if was == false {
                    save(engine, permit, self.path, false.into(), |_| Ok(())).await?;
                    told += "\nIt is off again.";
                }
                return Err(ApiError::rejected_because(NOT_SWITCHED, told));
            }
            Err(_) => {
                let (name, within) = (self.name, RUNS_WITHIN.as_secs());
                let told = format!(
                    "{name} is saved as {state}, but the system has not taken that within \
                     {within} seconds. It may still do so."
                );
                return Err(ApiError::rejected_because(STILL_WAITING, told));
            }
        };
        let in_effect = why_not.is_none();
        Ok(json!({
            "saved": true, (self.field): state, "in_effect": in_effect, "why_not": why_not,
        }))
    }

    async fn why_not(
        &self,
        engine: &Engine,
        wanted: bool,
        noticed: u64,
    ) -> Result<Option<String>, String> {
        loop {
            sleep(ASKED_EVERY).await;
            let is_wanted =
                |settings: Settings| settings.json().pointer(self.path) == Some(&wanted.into());
            if !engine
                .sources
                .shown()
                .is_ok_and(|(settings, _)| is_wanted(settings))
            {
                return Ok(Some("It has been changed again since.".into()));
            }
            let run = engine.core.run();
            let status = run.shown().status();
            match (self.of)(&status) {
                Takeover::Failed { why } if wanted => return Err(Failure::from(why).message),
                Takeover::On if wanted && status.running => return Ok(None),
                Takeover::Off if !wanted && (self.is_left)(&status) => {
                    let mut notices = run.shown().notices_after(noticed).into_iter();
                    let failed =
                        notices.find(|notice| matches!(notice.kind, NoticeKind::ProxyFailed));
                    if let Some(failed) = failed {
                        return Err(failed.detail["message"].as_str().unwrap_or_default().into());
                    }
                }
                Takeover::Off if !wanted => return Ok(None),
                _ if status.running || !run.is_settled() => {}
                _ if wanted => {
                    return Ok(Some("FlClash is stopped. The next start takes it.".into()))
                }
                _ => return Ok(None),
            }
            if wanted && status.suspended {
                let why = "FlClash is paused on this network. It holds once that ends.";
                return Ok(Some(why.into()));
            }
        }
    }
}

impl Switch {
    async fn turn(
        &self,
        engine: &Arc<Engine>,
        permit: Permit,
        to: Json,
        pause_hides: bool,
        may_be: impl FnOnce(&Settings) -> Answer<()> + Send + 'static,
    ) -> Answer<Json> {
        save(engine, permit, self.path, to.clone(), may_be).await?;
        let why_not = self.why_not(engine, &to, pause_hides).await;
        let in_effect = why_not.is_none();
        Ok(json!({
            "saved": true, (self.field): to, "in_effect": in_effect, "why_not": why_not,
        }))
    }

    /// Asks the Core until it has `wanted`: applying the config for this would load it all again.
    async fn why_not(&self, engine: &Engine, wanted: &Json, pause_hides: bool) -> Option<String> {
        let mut has = None;
        let asking = async {
            loop {
                let (settings, _) = engine.sources.shown().ok()?;
                if settings.json().pointer(self.path) != Some(wanted) {
                    return Some("It has been changed again since.".into());
                }
                let status = engine.sources.status.get().map(|shown| shown.status());
                if pause_hides && status.as_ref().is_some_and(|status| status.direct) {
                    let why = "FlClash is paused on this network and sends everything direct. It \
                               holds once that ends.";
                    return Some(why.into());
                }
                let core = engine.sources.relay.caller();
                let is_coming = status.is_some_and(|status| status.core != CoreState::Disconnected);
                if core.is_none() && !is_coming {
                    return Some("FlClash is not running. The next start takes it.".into());
                }
                if let Some(core) = core {
                    let told = core.call(self.method, self.params).result::<Json>().await;
                    if let Ok(mut told) = told {
                        if told[self.field] == *wanted {
                            return None;
                        }
                        has = Some(told[self.field].take());
                    }
                }
                sleep(ASKED_EVERY).await;
            }
        };
        match timeout(TAKEN_WITHIN, asking).await {
            Ok(why_not) => why_not,
            Err(_) => Some(match has {
                Some(has) => format!("The Core has not taken it yet: {} is {has}.", self.field),
                None => "It is not known whether the Core took it: it did not answer.".into(),
            }),
        }
    }
}

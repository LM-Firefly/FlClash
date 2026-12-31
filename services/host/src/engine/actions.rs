//! What the hotkeys and the tray do, without the app's window.

use std::future::Future;
use std::sync::Arc;

use concord_proto::ApiError;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value as Json};

use super::app::Asked;
use super::control::{Engine, Start};
use super::tray::Command;
use crate::desktop::Platform;
use crate::queries::Empty;
use crate::run::status::NoticeKind;
use crate::settings::edits::Edits;
use crate::settings::Settings;
use crate::state::State;

type Answer<T> = Result<T, ApiError>;

const MODES: [&str; 3] = ["rule", "global", "direct"];

/// Named as in the settings.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum Action {
    Start,
    View,
    Mode,
    Proxy,
    Tun,
    RuleMode,
    GlobalMode,
    DirectMode,
    DelayTest,
    UpdateProfiles,
    CopyEnv,
    Exit,
}

impl Engine {
    pub(super) async fn choose(self: Arc<Self>, platform: Arc<impl Platform>, command: Command) {
        if self.is_leaving() {
            return;
        }
        let asked = match command {
            Command::Act(action) => return self.act(platform, action).await,
            Command::Toggle(path) => {
                if let Err(error) = self.toggle(path).await {
                    self.not_done(NoticeKind::ActionFailed, path, &error);
                }
                return;
            }
            Command::StartAtLogin(enabled) => {
                if let Err(error) = self.clone().set_autostart(enabled).await {
                    self.not_done(NoticeKind::ActionFailed, "the start at login", &error);
                }
                return;
            }
            Command::Pick { group, proxy } => {
                let settings = self.sources.settings.borrow().clone();
                let profile = settings.and_then(|(settings, _)| settings.current_profile());
                let Some(profile) = profile else {
                    return;
                };
                if let Err(error) = self.pick(profile, group, proxy).await {
                    return self.not_done(NoticeKind::PickFailed, "the pick", &error);
                }
                return self.tell_app(Asked::Picked);
            }
            Command::KeepRunning => {
                if let Err(error) = self.core.run().listening().resume(true) {
                    self.not_done(NoticeKind::ActionFailed, "the run to go on", &error);
                }
                return;
            }
            Command::Show => Asked::ShowWindow,
            Command::ShowProxies => Asked::ShowProxies,
        };
        platform.yield_foreground();
        self.tell_app(asked);
    }

    pub(super) async fn act(self: Arc<Self>, platform: Arc<impl Platform>, action: Action) {
        if self.is_leaving() {
            return;
        }
        let set = |path: &'static str, value: Json| {
            self.change_settings(move |_| Edits::default().set(path, value))
        };
        let mode = "/patchClashConfig/mode";
        let done = match action {
            Action::Start => {
                let engine = self.clone();
                let toggled =
                    move |state: &mut State| Ok(engine.toggle_run(state, Start::default())?);
                self.sources.state.change(toggled).await
            }
            Action::Mode => {
                let next = |settings: &Settings| {
                    let now = MODES
                        .iter()
                        .position(|mode| settings.patch()["mode"] == *mode);
                    MODES[(now.unwrap_or_default() + 1) % MODES.len()]
                };
                let edits = move |settings: &Settings| Edits::default().set(mode, next(settings));
                self.change_settings(edits).await
            }
            Action::RuleMode => set(mode, "rule".into()).await,
            Action::GlobalMode => set(mode, "global".into()).await,
            Action::DirectMode => set(mode, "direct".into()).await,
            Action::Proxy => self.toggle("/networkProps/systemProxy").await,
            Action::Tun => self.toggle("/patchClashConfig/tun/enable").await,
            Action::DelayTest => self.clone().test_shown_groups().await,
            Action::UpdateProfiles => {
                self.clone().update_profiles_and_tell().await;
                Ok(())
            }
            Action::CopyEnv => self.copy_env(&*platform).await,
            Action::View => {
                platform.yield_foreground();
                self.tell_app(Asked::ToggleWindow);
                Ok(())
            }
            Action::Exit => {
                platform.yield_foreground();
                self.end_with_app().await;
                Ok(())
            }
        };
        if let Err(error) = done {
            self.not_done(NoticeKind::ActionFailed, &format!("{action:?}"), &error);
        }
    }

    fn not_done(&self, kind: NoticeKind, what: &str, error: &ApiError) {
        self.log(&format!("{what} was not done: {error}"));
        if !self.is_leaving() {
            self.core.run().shown().failed(kind, error);
        }
    }

    pub(super) fn change_settings(
        self: &Arc<Self>,
        edits: impl FnOnce(&Settings) -> Edits + Send + 'static,
    ) -> impl Future<Output = Answer<()>> + Send {
        let engine = self.clone();
        self.sources.state.change(move |state| {
            let edits = edits(&state.settings());
            Ok(engine.edit(state, edits)?)
        })
    }

    fn toggle(self: &Arc<Self>, path: &'static str) -> impl Future<Output = Answer<()>> + Send {
        self.change_settings(move |settings| {
            let is_on = settings.json().pointer(path) == Some(&Json::Bool(true));
            Edits::default().set(path, !is_on)
        })
    }

    async fn test_shown_groups(self: Arc<Self>) -> Answer<()> {
        let Some(core) = self.sources.relay.caller() else {
            return Ok(());
        };
        let (settings, listing) = self.listing(&core).await?;
        let groups = listing.shown(settings.patch().text("mode")).into_iter();
        let groups = groups.map(|group| (group, listing.members(group).collect()));
        let groups: Vec<_> = groups.collect();
        self.clone().test(&settings, &listing, &groups).await
    }

    async fn update_profiles_and_tell(self: Arc<Self>) {
        const KIND: NoticeKind = NoticeKind::UpdateFailed;
        let shown = self.core.run().shown().clone();
        match self.update_profiles(Empty {}).await {
            Ok(failures) if failures.is_empty() => {}
            Ok(failures) => shown.notice(KIND, json!(failures)),
            Err(error) => shown.failed(KIND, &error),
        }
    }

    async fn copy_env(&self, platform: &impl Platform) -> Answer<()> {
        let settings = self.sources.settings.borrow().clone();
        let port = settings.map(|(settings, _)| settings.patch()["mixed-port"].clone());
        let port = port.unwrap_or_default();
        let set = if cfg!(windows) { "$env:" } else { "export " };
        let copied = platform.copy(format!("{set}all_proxy=\"http://127.0.0.1:{port}\""));
        copied.await.map_err(ApiError::internal)
    }
}

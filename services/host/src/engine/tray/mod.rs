//! The tray, which shows what the settings and the run say without the app.

mod groups;
mod menu;
mod speed;

use std::collections::BTreeMap;
use std::sync::Arc;

use futures_util::future::{join, FutureExt};
use tokio::sync::mpsc::unbounded_channel;
use tokio::sync::watch;

use self::groups::{Groups, Wanted};
use self::menu::{Look, Menu};
use super::actions::Action;
use super::control::Engine;
use super::feed::REOPEN_AFTER;
use super::hotkeys;
use crate::desktop::hotkey::label;
use crate::desktop::tray::{TrayContent, TrayImage, TraySignal, TraySignalKind, TrayStatus};
use crate::desktop::Platform;
use crate::relay::Caller;
use crate::settings::Settings;

pub(super) use self::menu::Command;

const NAME: &str = "FlClash";
const IS_MACOS: bool = cfg!(target_os = "macos");
/// The topic that changes with a pick.
const PROFILES: &str = "profiles";

struct Tray<P> {
    engine: Arc<Engine>,
    platform: Arc<P>,
    /// Names the item to the system, the same each time.
    id: String,
    refused: watch::Receiver<BTreeMap<Action, String>>,
    /// Whether the system starts the app at login, where the host sees to it.
    at_login: watch::Receiver<Option<bool>>,
    groups: Arc<Groups>,
    speeds: Arc<watch::Sender<String>>,
    menu: Menu,
    held: Option<TrayContent>,
    profile: Option<i64>,
}

/// Shows it until `Engine::end_tray`.
pub(super) fn start<P: Platform>(
    engine: &Arc<Engine>,
    platform: Arc<P>,
    id: String,
    refused: watch::Receiver<BTreeMap<Action, String>>,
    at_login: watch::Receiver<Option<bool>>,
) {
    let (ending, asked) = watch::channel(false);
    let (done, ended) = watch::channel(());
    let tray = Tray {
        engine: engine.clone(),
        platform: platform.clone(),
        id,
        refused,
        at_login,
        groups: Arc::default(),
        speeds: Arc::default(),
        menu: Menu::default(),
        held: None,
        profile: None,
    };
    if IS_MACOS {
        tray.follow_core();
    }
    let showing = async move {
        tray.follow(asked).await;
        // Removing a status item makes macOS forget where the user dragged it in
        // the menu bar; one that goes away with the process keeps its place.
        if !IS_MACOS {
            platform.hide_tray().await;
        }
        drop(done);
    };
    engine.show_tray(showing, move || {
        ending.send_replace(true);
        let mut ended = ended.clone();
        async move { while ended.changed().await.is_ok() {} }.boxed()
    });
}

impl<P: Platform> Tray<P> {
    fn follow_core(&self) {
        let (engine, groups) = (self.engine.clone(), self.groups.clone());
        self.engine.spawn(async move {
            let follow = |core: Caller| {
                let (engine, groups) = (&engine, &groups);
                async move {
                    let listed = groups.follow(core.clone(), engine);
                    let measured = groups.follow_delays(core.clone(), engine);
                    tokio::select! {
                        () = listed => {}
                        () = measured => {}
                    }
                }
            };
            let mut sessions = engine.sources.relay.sessions();
            loop {
                sessions.borrow_and_update();
                if let Some(core) = engine.sources.relay.caller() {
                    follow(core.clone()).await;
                    while core.may_reopen(REOPEN_AFTER).await {
                        follow(core.clone()).await;
                    }
                }
                if sessions.changed().await.is_err() {
                    return;
                }
            }
        });
        let (sees, seen) = watch::channel(true);
        let (platform, engine) = (self.platform.clone(), self.engine.clone());
        let speeds = self.speeds.clone();
        self.engine.spawn(async move {
            let watching = platform.watch_screens(move |seen| {
                sees.send_replace(seen);
            });
            join(watching, speed::follow(engine, speeds, seen)).await
        });
    }

    async fn follow(mut self, mut asked: watch::Receiver<bool>) {
        let (engine, platform) = (self.engine.clone(), self.platform.clone());
        let (clicked, mut clicks) = unbounded_channel();
        platform.listen_tray(move |signal| {
            let _ = clicked.send(signal);
        });
        let mut settings = engine.sources.settings.subscribe();
        let mut look = engine.core.run().shown().look();
        let mut language = engine.sources.language.subscribe();
        let mut refused = self.refused.clone();
        let mut at_login = self.at_login.clone();
        let mut rounds = engine.delays.rounds();
        let mut groups = self.groups.changed();
        let mut speeds = self.speeds.subscribe();
        let mut picks_at = 0;
        loop {
            self.draw().await;
            loop {
                tokio::select! {
                    biased;
                    _ = asked.changed() => return,
                    Some(signal) = clicks.recv() => {
                        self.clicked(signal).await;
                        continue;
                    }
                    Ok(()) = settings.changed() => {}
                    Ok(()) = look.changed() => {}
                    Ok(()) = language.changed() => {}
                    Ok(()) = refused.changed() => {}
                    Ok(()) = at_login.changed() => {}
                    Ok(()) = groups.changed() => {}
                    Ok(()) = rounds.changed() => self.groups.sort_again(),
                    () = engine.topics.changed(&[PROFILES], picks_at), if IS_MACOS => {
                        picks_at = engine.topics.rev();
                        self.read_picks().await;
                    }
                    Ok(()) = speeds.changed() => {
                        let title = speeds.borrow_and_update().clone();
                        if self.held.is_some() {
                            platform.set_tray_title(title).await;
                        }
                        continue;
                    }
                }
                break;
            }
        }
    }

    async fn read_picks(&self) {
        if let Ok((_, picks)) = self.engine.settings_and_picks().await {
            self.groups.picked(picks);
        }
    }

    async fn draw(&mut self) {
        let Some((settings, _)) = self.engine.sources.settings.borrow().clone() else {
            return;
        };
        let profile = settings.current_profile();
        if IS_MACOS && self.profile != profile {
            self.profile = profile;
            self.groups.forget_delays();
            self.read_picks().await;
        }
        let content = self.content(&settings);
        if self.held.as_ref() == Some(&content) {
            return;
        }
        let shown = self.platform.show_tray(TrayContent {
            title: self.speeds.borrow().clone(),
            ..content.clone()
        });
        self.held = match shown.await {
            Ok(()) => Some(content),
            Err(error) => {
                self.engine.log(&format!("the tray is not shown: {error}"));
                None
            }
        };
    }

    /// Without the title, which changes by itself.
    fn content(&mut self, settings: &Settings) -> TrayContent {
        let (app, patch) = (settings.app(), settings.patch());
        let host = &self.engine.sources.host;
        let run = self.engine.core.run().shown().look().borrow().clone();
        let is_running = run.started_at.is_some();
        let tun = settings.asks_for_tun();
        let texts = self.engine.sources.texts(settings);
        let is_monochrome = app["monochromeTrayIcon"] == true;
        let text = |value: &serde_json::Value| value.as_str().unwrap_or_default().to_owned();
        let sort = text(&settings.proxies_style()["sortType"]);
        let (mode, test_url) = (text(&patch["mode"]), text(&patch["test-url"]));
        let at_login = *self.at_login.borrow();
        let look = Look {
            texts,
            is_running,
            paused_in: (is_running && run.suspended).then_some(run.network.as_ref()),
            mode: &mode,
            shows_speed: app["showTrayTitle"] == true,
            is_monochrome,
            tun,
            system_proxy: settings.network()["systemProxy"] == true,
            auto_launch: self
                .platform
                .can_autostart()
                .then(|| at_login.unwrap_or(settings.starts_by_itself())),
            shortcuts: self.shortcuts(settings),
            groups: match IS_MACOS {
                true => self.groups.shown(Wanted {
                    mode: &mode,
                    sort: &sort,
                    test_url: &test_url,
                }),
                false => vec![],
            },
        };
        let status = match host.developer_build {
            true => TrayStatus::Developer,
            _ if !is_running || run.suspended => TrayStatus::Stopped,
            _ if tun && !run.tun_failed => TrayStatus::Tun,
            _ => TrayStatus::Running,
        };
        TrayContent {
            id: self.id.clone(),
            image: TrayImage {
                status,
                template: IS_MACOS && is_monochrome,
            },
            tool_tip: match host.developer_build {
                true => format!("{NAME} Developer\n{}", texts.developer_note),
                false => NAME.into(),
            },
            title: String::new(),
            menu: self.menu.items(look),
        }
    }

    fn shortcuts(&self, settings: &Settings) -> BTreeMap<Action, String> {
        let refused = self.refused.borrow();
        let bindings = hotkeys::bindings(settings).into_iter();
        bindings
            .filter(|binding| binding.is_global() && !refused.contains_key(&binding.action))
            .map(|binding| {
                let key = binding.key.unwrap_or_default();
                (binding.action, label(&binding.modifiers, key))
            })
            .collect()
    }

    async fn clicked(&self, signal: TraySignal) {
        let command = match signal.kind {
            TraySignalKind::IconActivated => Some(Command::Show),
            TraySignalKind::MenuRequested => return self.platform.open_tray_menu().await,
            TraySignalKind::ItemSelected => self.menu.command(signal.item_id),
        };
        if let Some(command) = command {
            let engine = self.engine.clone();
            let done = engine.clone().choose(self.platform.clone(), command);
            engine.spawn(done);
        }
    }
}

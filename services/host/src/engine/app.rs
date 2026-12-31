//! The app as the host sees it: one that goes on without it starts another when
//! something asks for the window.
#![cfg_attr(
    not(desktop),
    expect(dead_code, reason = "only a desktop has a window to ask for")
)]

use std::sync::Arc;
use std::time::Duration;

use concord_message::Encoded;
use concord_proto::ApiError;
use futures_util::stream::{BoxStream, StreamExt};
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use tokio::sync::watch;
use tokio::time::timeout;

use super::control::Engine;
use super::feed::Feed;
#[cfg(test)]
use crate::api::StreamSpec;
use crate::api::{commands, Stream};
use crate::queries::Empty;

const PAGE_AT_MOST: usize = 64 * 1024;
const GONE_WITHIN: Duration = Duration::from_secs(3);
const SAVED_WITHIN: Duration = Duration::from_secs(3);

/// What only the app can do.
#[derive(Clone, Copy, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "WindowRequest"))]
#[serde(tag = "do", rename_all = "snake_case")]
pub(super) enum Asked {
    ShowWindow,
    ToggleWindow,
    ShowProxies,
    /// The node of a group is another one now.
    Picked,
    Exit,
}

impl Asked {
    fn shows(self) -> bool {
        matches!(
            self,
            Asked::ShowWindow | Asked::ToggleWindow | Asked::ShowProxies
        )
    }
}

#[derive(Default)]
pub(crate) struct App {
    feed: Feed,
    pub open: usize,
    pub shown: bool,
    /// Its window is the one the user works in.
    pub focused: bool,
    /// Asked for since it told that it is hidden.
    wanted: bool,
    /// It gave its page and is about to end, so nothing is to be asked of it.
    leaving: bool,
    page: Option<Box<RawValue>>,
    waiting: Option<Asked>,
    /// The last notice nobody could be shown.
    pub untold: Option<u64>,
    taken: bool,
}

pub(crate) struct Resident {
    pub quits: watch::Sender<bool>,
    pub start: Box<dyn Fn() + Send + Sync>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Left {
    page: Option<Box<RawValue>>,
    asked: Option<Asked>,
    untold: Option<u64>,
    /// No other app has asked since the host started.
    first: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Shown {
    shown: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Focused {
    focused: bool,
}

/// The app's, for what is shown while the settings name none.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Language {
    language: String,
}

commands! {
    "ui.again": Empty = |engine, _, _| {
        engine.app.send_modify(|app| {
            app.leaving = true;
            app.waiting = Some(Asked::ShowWindow);
        });
        Ok(())
    };
    "ui.focused": Focused = |engine, _, Focused { focused }| {
        engine.app.send_modify(|app| app.focused = focused);
        Ok(())
    };
    "ui.keep": Box<RawValue> = |engine, _, page| engine.keep(page);
    "ui.language": Language = |engine, _, Language { language }| {
        engine.sources.language.send_replace(Some(language));
        Ok(())
    };
    "ui.open": Empty => () = |engine, _| engine.make_way();
    "ui.shown": Shown = |engine, _, Shown { shown }| {
        engine.app.send_modify(|app| {
            app.shown = shown;
            app.wanted = false;
            if shown {
                app.stay();
            }
        });
        Ok(())
    };
    "ui.stay": Empty = |engine, _, _| {
        engine.app.send_modify(App::stay);
        Ok(())
    };
    "ui.take": Empty => Left = |engine, _| async move { Ok(engine.take_left()) };
}

#[cfg(test)]
pub(crate) fn streams() -> Vec<StreamSpec> {
    vec![REQUESTS.spec()]
}

pub(super) const REQUESTS: Stream<(), Asked> = Stream::new("ui.watch");

impl App {
    fn stay(&mut self) {
        self.leaving = false;
        self.page = None;
        self.tell_waiting();
    }

    fn tell_waiting(&mut self) {
        if let Some(asked) = self.waiting.take() {
            self.feed.tell(&REQUESTS, &asked);
        }
    }
}

struct Listening(Arc<Engine>);

impl Drop for Listening {
    fn drop(&mut self) {
        let mut starts = false;
        self.0.app.send_modify(|app| {
            app.open -= 1;
            if app.open == 0 {
                (app.shown, app.focused) = (false, false);
                (app.wanted, app.leaving) = (false, false);
                starts = app.waiting.is_some();
            }
        });
        if starts {
            self.0.start_app();
        }
    }
}

impl Engine {
    pub(super) fn listen(self: &Arc<Self>) -> BoxStream<'static, Encoded> {
        let mut opened = None;
        self.app.send_modify(|app| {
            app.open += 1;
            opened = Some(app.feed.open());
            if !app.leaving {
                app.tell_waiting();
            }
        });
        let listening = Listening(self.clone());
        let events = opened.expect("it was modified").map(move |event| {
            let _ = &listening;
            event
        });
        events.boxed()
    }

    pub(super) fn tell_app(&self, asked: Asked) {
        let mut starts = false;
        self.app.send_modify(|app| {
            if self.resident.get().is_none() || (app.open > 0 && !app.leaving) {
                app.wanted |= asked.shows() && !app.shown;
                app.feed.tell(&REQUESTS, &asked);
            } else if asked.shows() {
                app.waiting = Some(asked);
                starts = !app.leaving;
            }
        });
        if starts {
            self.start_app();
        }
    }

    fn start_app(&self) {
        let resident = self.resident.get();
        if let Some(resident) = resident.filter(|resident| !*resident.quits.borrow()) {
            (resident.start)();
        }
    }

    /// The app has the host quit once its settings are on their way, or it is late.
    pub(super) async fn end_with_app(&self) {
        self.tell_app(Asked::Exit);
        let Some(resident) = self.resident.get() else {
            return;
        };
        if self.app.borrow().open > 0 {
            let mut quits = resident.quits.subscribe();
            let _ = timeout(SAVED_WITHIN, quits.wait_for(|quits| *quits)).await;
        }
        resident.quits.send_replace(true);
    }

    fn keep(&self, page: Box<RawValue>) -> Result<(), ApiError> {
        if page.get().len() > PAGE_AT_MOST {
            return Err(ApiError::rejected("the page is too long to keep", false));
        }
        let mut was_wanted = false;
        self.app.send_modify(|app| {
            was_wanted = std::mem::take(&mut app.wanted);
            if !was_wanted {
                app.leaving = true;
                app.page = Some(page);
            }
        });
        match was_wanted {
            true => Err(ApiError::conflict("wanted", "the window was asked for")),
            false => Ok(()),
        }
    }

    /// For an app just started: once it returns, the one there is stays, or
    /// there is none. The page it left is still there to take.
    async fn make_way(self: Arc<Self>) -> Result<(), ApiError> {
        let mut app = self.app.subscribe();
        let settled = async {
            loop {
                let mut leaving = false;
                self.app.send_if_modified(|app| {
                    leaving = app.leaving;
                    app.wanted |= app.open > 0 && !leaving && !app.shown;
                    false
                });
                if !leaving || app.changed().await.is_err() {
                    return;
                }
            }
        };
        let _ = timeout(GONE_WITHIN, settled).await;
        Ok(())
    }

    fn take_left(&self) -> Left {
        let mut left = None;
        self.app.send_modify(|app| {
            left = Some(Left {
                page: app.page.take(),
                asked: app.waiting.take(),
                untold: app.untold.take(),
                first: !std::mem::replace(&mut app.taken, true),
            });
        });
        left.expect("it was modified")
    }
}

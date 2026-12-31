//! The speeds beside the icon in the macOS menu bar.

use std::future::pending;
use std::sync::Arc;

use concord_proto::types::Traffic;
use serde_json::{json, Value as Json};
use tokio::sync::watch::error::RecvError;
use tokio::sync::watch::{Receiver, Sender};

use crate::engine::control::Engine;
use crate::engine::feed::REOPEN_AFTER;
use crate::relay::Caller;
use crate::run::status::Look;
use crate::settings::Settings;

const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];

struct Watched {
    settings: Receiver<Option<(Settings, String)>>,
    look: Receiver<Look>,
    seen: Receiver<bool>,
    sessions: Receiver<u64>,
}

#[derive(PartialEq)]
struct Wanted {
    is_shown: bool,
    only_proxy: Json,
    started_at: Option<u64>,
    is_seen: bool,
    session: u64,
}

impl Watched {
    fn wanted(&mut self) -> Wanted {
        let settings = self.settings.borrow_and_update();
        let app = settings.as_ref().map(|(settings, _)| settings.app());
        Wanted {
            is_shown: app.is_some_and(|app| app["showTrayTitle"] == true),
            only_proxy: app.map_or(Json::Null, |app| app["onlyStatisticsProxy"].clone()),
            started_at: self.look.borrow_and_update().started_at,
            is_seen: *self.seen.borrow_and_update(),
            session: *self.sessions.borrow_and_update(),
        }
    }

    async fn other_than(&mut self, held: &Wanted) -> Result<Wanted, RecvError> {
        loop {
            tokio::select! {
                changed = self.settings.changed() => changed,
                changed = self.look.changed() => changed,
                changed = self.seen.changed() => changed,
                changed = self.sessions.changed() => changed,
            }?;
            let wanted = self.wanted();
            if wanted != *held {
                return Ok(wanted);
            }
        }
    }
}

/// Reads none while nobody sees the screens.
pub(super) async fn follow(engine: Arc<Engine>, title: Arc<Sender<String>>, seen: Receiver<bool>) {
    let mut watched = Watched {
        settings: engine.sources.settings.subscribe(),
        look: engine.core.run().shown().look(),
        seen,
        sessions: engine.sources.relay.sessions(),
    };
    let mut wanted = watched.wanted();
    let mut started_at = None;
    loop {
        if !wanted.is_shown {
            title.send_replace(String::new());
        } else if title.borrow().is_empty() || started_at != wanted.started_at {
            title.send_replace(text(0, 0));
        }
        started_at = wanted.started_at;
        let reads = wanted.is_shown && wanted.is_seen && started_at.is_some();
        let core = engine.sources.relay.caller().filter(|_| reads);
        let reading = async {
            if let Some(core) = core {
                read(core, &wanted.only_proxy, &engine, &title).await;
            }
            pending::<()>().await
        };
        let next = tokio::select! {
            next = watched.other_than(&wanted) => next,
            () = reading => return,
        };
        match next {
            Ok(next) => wanted = next,
            Err(_) => return,
        }
    }
}

async fn read(core: Caller, only_proxy: &Json, engine: &Engine, title: &Sender<String>) {
    let params = json!({"intervalMs": 1000, "onlyProxy": only_proxy, "changesOnly": true});
    loop {
        let opened = core.call("traffic.watch", &params.to_string());
        match opened.opened::<Traffic>().await {
            Ok((now, mut later)) => {
                let mut samples = now.into_iter().collect::<Vec<_>>();
                loop {
                    if let Some(Traffic { up, down, .. }) = samples.last() {
                        title.send_replace(text(*up, *down));
                    }
                    match later.next().await {
                        Some(next) => samples = next,
                        None => break,
                    }
                }
            }
            Err(error) => engine.log(&format!("traffic.watch: {error}")),
        }
        if !core.may_reopen(REOPEN_AFTER).await {
            return;
        }
    }
}

fn text(up: i64, down: i64) -> String {
    format!("{}/s\n{}/s", size(up), size(down))
}

fn size(bytes: i64) -> String {
    let (mut size, mut unit) = (bytes as f64, 0);
    while size >= 1024.0 && unit < UNITS.len() - 1 {
        size /= 1024.0;
        unit += 1;
    }
    format!("{} {}", size.round(), UNITS[unit])
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_speed_is_rounded_to_its_unit() {
        let sizes = [0, 1023, 1024, 1535, 1536, 5 << 20, 3 << 50].map(super::size);
        assert_eq!(
            sizes,
            ["0 B", "1023 B", "1 KB", "1 KB", "2 KB", "5 MB", "3072 TB"]
        );
    }
}

//! Which way the Core sends traffic, followed while a page shows what depends on it.

use std::future::pending;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::types::RouteStamp;
#[cfg(queried)]
use concord_proto::ApiError;
use tokio::sync::mpsc::UnboundedSender;

use crate::engine::sources::Sources;
use crate::relay::Caller;
use crate::run::status::{CoreState, Requests, Shown};
#[cfg(queried)]
use crate::updates::no_core;

const REOPEN_AFTER: [Duration; 5] = [
    Duration::from_secs(1),
    Duration::from_secs(2),
    Duration::from_secs(5),
    Duration::from_secs(10),
    Duration::from_secs(30),
];

pub(super) enum Heard {
    /// A Core is on its way.
    Unknown,
    /// None is the session where no Core is.
    Said(Option<u64>, RouteStamp),
}

#[derive(PartialEq)]
struct At {
    core: CoreState,
    session: u64,
    /// Only of a developer build, whose Core never listens.
    is_proxied: Option<bool>,
}

impl At {
    fn of(shown: &Shown, is_developer_build: bool) -> Self {
        let status = shown.status();
        At {
            core: status.core,
            session: status.session,
            is_proxied: is_developer_build.then_some(status.requests != Requests::Direct),
        }
    }
}

pub(super) async fn follow(sources: Arc<Sources>, heard: UnboundedSender<Heard>) {
    let Some(shown) = sources.status.get() else {
        return;
    };
    let mut edits = shown.edits();
    loop {
        let at = At::of(shown, sources.host.developer_build);
        let tell = |session, stamp: RouteStamp| {
            let running = at.is_proxied.unwrap_or(stamp.running);
            let _ = heard.send(Heard::Said(session, RouteStamp { running, ..stamp }));
        };
        let reading = async {
            let core = sources.relay.caller();
            let core = core.filter(|core| core.session() == at.session);
            match (at.core, core) {
                (CoreState::Connected, Some(core)) => {
                    read(&core, &sources, |stamp| tell(Some(at.session), stamp)).await;
                }
                (CoreState::Disconnected, _) => {
                    let nowhere = RouteStamp {
                        epoch: 0,
                        version: 0,
                        running: false,
                    };
                    tell(None, nowhere);
                }
                _ => drop(heard.send(Heard::Unknown)),
            }
            pending::<()>().await;
        };
        let turning = async {
            while edits.changed().await.is_ok() {
                if At::of(shown, sources.host.developer_build) != at {
                    return;
                }
            }
            pending().await
        };
        tokio::select! {
            () = reading => {}
            () = turning => {}
        }
    }
}

/// With no session only where there is certainly no Core, which is not so while one connects.
#[cfg(queried)]
pub(super) async fn now(sources: &Sources) -> Result<(Option<u64>, bool), ApiError> {
    let shown = sources.status.get().ok_or_else(no_core)?;
    let at = At::of(shown, sources.host.developer_build);
    let core = sources.relay.caller();
    let core = core.filter(|core| core.session() == at.session);
    match (at.core, core) {
        (CoreState::Connected, Some(core)) => {
            let opened = core.call("route.watch", "{}").opened::<RouteStamp>();
            let running = opened.await?.0.is_some_and(|stamp| stamp.running);
            Ok((Some(at.session), at.is_proxied.unwrap_or(running)))
        }
        (CoreState::Disconnected, _) => Ok((None, false)),
        _ => Err(no_core()),
    }
}

async fn read(core: &Caller, sources: &Sources, tell: impl Fn(RouteStamp)) {
    let mut failures = 0;
    loop {
        let opened = core.call("route.watch", "{}").opened::<RouteStamp>();
        match opened.await {
            Ok((now, mut later)) => {
                let mut stamps = Vec::from_iter(now);
                loop {
                    if let Some(stamp) = stamps.pop() {
                        failures = 0;
                        tell(stamp);
                    }
                    match later.next().await {
                        Some(next) => stamps = next,
                        None => break,
                    }
                }
            }
            Err(error) => (sources.log)(&format!("route.watch: {error}")),
        }
        let after = REOPEN_AFTER[failures.min(REOPEN_AFTER.len() - 1)];
        failures += 1;
        if !core.may_reopen(after).await {
            return;
        }
    }
}

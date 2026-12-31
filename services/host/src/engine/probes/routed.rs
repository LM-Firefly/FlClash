//! What is only true of the route it was asked through. An answer is kept for each target,
//! and shown only while it still describes the route there is.

use std::collections::{BTreeMap, BTreeSet};
use std::future::pending;
use std::mem;
use std::time::Duration;

use concord_proto::types::ServiceItem;
use query::exits::Exit;
use serde::Serialize;
use tokio::sync::mpsc::{unbounded_channel, UnboundedReceiver};
use tokio::task::{AbortHandle, Id, JoinSet};
use tokio::time::Instant;

use super::route::Heard;
use super::Asks;

/// Covers a burst of changes: a switch of networks is told more than once, a start applies
/// the config and then listens, and groups pick again one after another.
const SETTLES_IN: Duration = Duration::from_millis(300);
/// Spans the load of a config, whose providers and URL tests each move the route.
const COOLS_IN: Duration = Duration::from_secs(5);
const CONFIRMED_AFTER: Duration = Duration::from_secs(1);
const RECHECKED_AFTER: [Duration; 3] = [
    Duration::from_secs(60),
    Duration::from_secs(2 * 60),
    Duration::from_secs(5 * 60),
];

/// The Core's name for a probe that ran out of time.
pub(super) const TIMEOUT: &str = "timeout";

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(super) enum Target {
    Service(String),
    /// A node, or empty for whatever the rules pick now.
    Outbound(String),
}

impl Target {
    /// Without a Core the host answers itself, for the current exit alone.
    fn can_be_asked(&self, route: &Route) -> bool {
        route.session.is_some() || matches!(self, Target::Outbound(node) if node.is_empty())
    }

    fn is_rechecked(&self) -> bool {
        matches!(self, Target::Service(_))
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(super) struct Route {
    pub session: Option<u64>,
    epoch: u64,
    version: u64,
    /// How often the network or the Core was another one.
    turns: u64,
    pub is_proxied: bool,
}

impl Route {
    /// The version alone leaves it to the Core whether an answer stands.
    fn has_moved(self, since: Route) -> bool {
        let version = self.version;
        self != Route { version, ..since }
    }
}

#[derive(Clone)]
pub(super) enum Found {
    Exit(Exit),
    Check(ServiceItem),
}

impl Found {
    pub fn exit(&self) -> Option<&Exit> {
        match self {
            Found::Exit(exit) => Some(exit),
            Found::Check(_) => None,
        }
    }

    pub fn check(&self) -> Option<&ServiceItem> {
        match self {
            Found::Check(item) => Some(item),
            Found::Exit(_) => None,
        }
    }

    fn is_failure(&self) -> bool {
        matches!(self, Found::Check(item) if [TIMEOUT, "failed"].contains(&item.status.as_str()))
    }
}

/// An answer the Core can be asked about again.
#[derive(Clone)]
pub(super) struct Kept {
    pub found: Found,
    pub route: String,
}

#[derive(Default)]
pub(super) struct Told {
    pub found: Option<Found>,
    /// The Core's `epoch` and `version` as it began; none where it gave no answer.
    pub under: Option<(u64, u64)>,
    pub route: Option<String>,
    /// The one it left by, which has the same address whatever it is asked for.
    pub node: Option<String>,
    pub timed_out: bool,
}

/// Why a target is asked, least first: one that waits gives way only to a greater one.
#[derive(Clone, Copy, PartialEq, PartialOrd)]
enum Ask {
    Watch,
    Resume,
    Recheck,
    Confirm,
    Move,
    Reset,
    Pick,
    Refresh,
}

impl Ask {
    fn waits_to_cool(self) -> bool {
        matches!(self, Ask::Watch | Ask::Resume | Ask::Recheck | Ask::Move)
    }

    fn waits_to_settle(self) -> bool {
        matches!(self, Ask::Move | Ask::Reset)
    }

    fn overtakes(self) -> bool {
        matches!(self, Ask::Reset | Ask::Pick)
    }

    fn keeps_found(self) -> bool {
        matches!(self, Ask::Resume | Ask::Pick | Ask::Refresh)
    }

    fn keeps_entry(self) -> bool {
        matches!(self, Ask::Recheck | Ask::Confirm)
    }
}

#[derive(Clone, Copy, Default, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "ProbeState"))]
#[serde(rename_all = "snake_case")]
pub(super) enum Progress {
    #[default]
    Asking,
    Found,
    Failed,
}

#[derive(Default)]
struct Entry {
    state: Progress,
    found: Option<Found>,
    under: Option<Route>,
    kept: Option<Kept>,
}

struct Asking {
    task: AbortHandle,
    route: Route,
}

impl Drop for Asking {
    fn drop(&mut self) {
        self.task.abort();
    }
}

#[derive(Clone, Copy)]
struct Failure {
    version: u64,
    /// Zero until it is confirmed and shown, then which check is next.
    step: usize,
}

#[derive(Default)]
struct Held {
    is_watched: bool,
    entry: Option<Entry>,
    due: Option<Ask>,
    asking: Option<Asking>,
    cools_at: Option<Instant>,
    failure: Option<Failure>,
    retry: Option<(Instant, Ask)>,
    /// The route that an answer was already too old for.
    stale_under: Option<Route>,
}

impl Held {
    fn queue(&mut self, ask: Ask) {
        if self.due.is_none_or(|due| due < ask) {
            self.due = Some(ask);
        }
    }

    fn is(&self, stage: Progress) -> bool {
        self.entry
            .as_ref()
            .is_some_and(|entry| entry.state == stage)
    }

    fn forget_failure(&mut self) {
        self.failure = None;
        self.retry = None;
    }

    fn watch(&mut self) {
        let was_watched = mem::replace(&mut self.is_watched, true);
        if !was_watched && self.asking.is_none() && !self.is(Progress::Found) {
            self.queue(Ask::Watch);
        }
    }

    fn unwatch(&mut self) {
        self.is_watched = false;
        self.forget_failure();
        self.cools_at = None;
        self.due = self.due.filter(|due| *due == Ask::Refresh);
        if self.due.is_none() && self.asking.is_none() && self.is(Progress::Asking) {
            self.entry = None;
        }
    }

    /// Nothing from before a move stands. Whether it is to be asked again.
    fn reset(&mut self, can_be_asked: bool) -> bool {
        self.forget_failure();
        self.entry = None;
        if !self.is_watched {
            self.asking = None;
            return false;
        }
        self.entry = can_be_asked.then(Entry::default);
        self.queue(Ask::Reset);
        true
    }

    /// As `reset`, where the Core may yet say that the answer stands.
    fn ask_again(&mut self) -> bool {
        self.forget_failure();
        let kept = self.entry.take().and_then(|entry| entry.kept);
        if self.is_watched {
            self.entry = Some(Entry {
                kept,
                ..Entry::default()
            });
            self.queue(Ask::Move);
        }
        self.is_watched
    }

    /// A failure back before its deadline may be the route settling or a connection that
    /// something else closed, so it shows once a second one through the same version agrees.
    fn fail(&mut self, entry: Entry, version: u64, timed_out: bool) {
        self.retry = None;
        if !self.is_watched {
            self.entry = Some(entry);
            return;
        }
        let last = self.failure.filter(|last| last.version == version);
        let step = match last {
            Some(last) => (last.step + 1).min(RECHECKED_AFTER.len()),
            None => usize::from(timed_out),
        };
        if step > 0 {
            self.entry = Some(entry);
        }
        self.failure = Some(Failure { version, step });
    }

    fn arm(&mut self, target: &Target, is_shown: bool) {
        let Some(Failure { step, .. }) = self.failure else {
            return;
        };
        let (after, ask) = match step {
            0 => (CONFIRMED_AFTER, Ask::Confirm),
            step => (RECHECKED_AFTER[step - 1], Ask::Recheck),
        };
        if is_shown && target.is_rechecked() || step == 0 && !target.is_rechecked() {
            self.retry = Some((Instant::now() + after, ask));
        }
    }

    fn is_empty(&self) -> bool {
        !self.is_watched
            && self.entry.is_none()
            && self.due.is_none()
            && self.asking.is_none()
            && self.cools_at.is_none()
    }
}

struct Following {
    heard: UnboundedReceiver<Heard>,
    /// Ends when it is dropped.
    _work: JoinSet<()>,
}

#[derive(Default)]
pub(super) struct Routed {
    held: BTreeMap<Target, Held>,
    route: Route,
    /// Until the Core has told its route, no answer describes it.
    is_known: bool,
    is_live: bool,
    is_shown: bool,
    settles_at: Option<Instant>,
    asking: JoinSet<Told>,
    following: Option<Following>,
}

pub(super) enum Event {
    Heard(Heard),
    Told(Id, Told),
}

impl Routed {
    /// Loses nothing when it is dropped.
    pub async fn next(&mut self) -> Event {
        let following = &mut self.following;
        let heard = async {
            match following {
                Some(following) => following.heard.recv().await,
                None => None,
            }
        };
        tokio::select! {
            Some(heard) = heard => Event::Heard(heard),
            Some(done) = self.asking.join_next_with_id() => match done {
                Ok((id, told)) => Event::Told(id, told),
                Err(error) => Event::Told(error.id(), Told::default()),
            },
            else => pending().await,
        }
    }

    pub fn take(&mut self, event: Event) {
        match event {
            Event::Heard(Heard::Unknown) => {
                self.is_known = false;
                self.is_live = false;
            }
            Event::Heard(Heard::Said(session, stamp)) => {
                let is_same = self.is_known && self.route.session == session;
                self.is_known = true;
                self.is_live = true;
                self.turn(Route {
                    session,
                    epoch: stamp.epoch,
                    version: stamp.version,
                    turns: self.route.turns + u64::from(!is_same),
                    is_proxied: stamp.running,
                });
            }
            Event::Told(id, told) => self.settle(id, told),
        }
    }

    pub fn network_changed(&mut self) {
        let turns = self.route.turns + 1;
        self.turn(Route {
            turns,
            ..self.route
        });
    }

    fn turn(&mut self, next: Route) {
        let has_moved = next.has_moved(mem::replace(&mut self.route, next));
        for (target, held) in &mut self.held {
            let under = held.entry.as_ref().and_then(|entry| entry.under);
            let is_old = under.is_some_and(|under| under.version != next.version);
            let waits = match has_moved {
                true => held.reset(target.can_be_asked(&next)),
                false => is_old && held.asking.is_none() && held.ask_again(),
            };
            if waits {
                self.settles_at
                    .get_or_insert_with(|| Instant::now() + SETTLES_IN);
            }
        }
    }

    /// The user's own switch is no churn: what failed or is not answered yet is asked now.
    pub fn picked(&mut self) {
        self.settles_at = None;
        for held in self.held.values_mut() {
            held.cools_at = None;
            let is_open =
                held.retry.is_some() || held.asking.is_some() || held.is(Progress::Failed);
            if held.is_watched && is_open {
                held.forget_failure();
                held.queue(Ask::Pick);
            }
        }
    }

    pub fn resumed(&mut self) {
        let has_core = self.route.session.is_some();
        for held in self.held.values_mut() {
            if !held.is_watched || held.asking.is_some() {
                continue;
            }
            if held.is(Progress::Failed) {
                held.queue(Ask::Watch);
            } else if !has_core && held.is(Progress::Found) {
                held.queue(Ask::Resume);
            }
        }
    }

    /// For the user, so also what nobody watches, and at once.
    pub fn refresh(&mut self, targets: impl Iterator<Item = Target>) {
        for target in targets {
            let held = self.held.entry(target).or_default();
            if held.asking.is_none() {
                held.queue(Ask::Refresh);
            }
        }
    }

    /// One that was overtaken or let go of is none of these.
    fn settle(&mut self, id: Id, told: Told) {
        let is_asked = |held: &Held| {
            let asking = held.asking.as_ref();
            asking.is_some_and(|asking| asking.task.id() == id)
        };
        let Some((target, held)) = self.held.iter_mut().find(|(_, held)| is_asked(held)) else {
            return;
        };
        let Some(asked) = held.asking.take().map(|asking| asking.route) else {
            return;
        };
        let (epoch, version) = told.under.unwrap_or((asked.epoch, asked.version));
        let under = Route {
            epoch,
            version,
            ..asked
        };
        let now = self.route;
        let found = told.found.filter(|_| self.is_known);
        let is_success = found.as_ref().is_some_and(|found| !found.is_failure());
        let node = told.node.map(Target::Outbound);
        let node = node.filter(|node| is_success && under == now && node != target);
        let also = node.zip(found.clone());
        let failed = |found| Entry {
            state: Progress::Failed,
            found,
            under: Some(under),
            kept: None,
        };
        let mut waits = false;
        if !self.is_known || under.has_moved(now) {
            // Too old twice under one route: the Core and the host disagree.
            if held.stale_under.replace(now) != Some(now) {
                waits = held.reset(target.can_be_asked(&now));
            } else if held.is_watched {
                held.fail(failed(None), version, true);
                held.arm(target, self.is_shown);
            } else {
                held.entry = None;
            }
        } else if version != now.version {
            waits = held.ask_again();
        } else {
            held.stale_under = None;
            if is_success {
                held.forget_failure();
                let kept = told.route.zip(found.clone());
                held.entry = Some(Entry {
                    state: Progress::Found,
                    found,
                    under: Some(under),
                    kept: kept.map(|(route, found)| Kept { found, route }),
                });
            } else {
                held.fail(failed(found), version, told.timed_out);
                held.arm(target, self.is_shown);
            }
        }
        if waits {
            self.settles_at
                .get_or_insert_with(|| Instant::now() + SETTLES_IN);
        }
        if let Some((node, found)) = also {
            let held = self.held.entry(node).or_default();
            held.forget_failure();
            held.asking = None;
            held.due = None;
            held.entry = Some(Entry {
                state: Progress::Found,
                found: Some(found),
                under: Some(under),
                kept: None,
            });
        }
        if epoch > now.epoch || version > now.version {
            // It missed a move, and tells the route again when it is opened again.
            self.following = None;
        }
    }

    pub fn due(&self) -> Option<Instant> {
        let held = self.held.values().flat_map(|held| {
            let cools_at = held.cools_at.filter(|_| held.due.is_some());
            [held.retry.map(|(at, _)| at), cools_at]
        });
        held.chain([self.settles_at]).flatten().min()
    }

    /// Asks for what is due of what the clients show now.
    pub fn follow(&mut self, asks: &impl Asks, is_shown: bool, watched: &BTreeSet<Target>) {
        for target in watched {
            self.held.entry(target.clone()).or_default().watch();
        }
        let turns = mem::replace(&mut self.is_shown, is_shown) != is_shown;
        let now = Instant::now();
        self.settles_at = self.settles_at.filter(|at| *at > now);
        for (target, held) in &mut self.held {
            if held.is_watched && !watched.contains(target) {
                held.unwatch();
            }
            if turns && target.is_rechecked() && held.failure.is_some() {
                if !is_shown {
                    held.retry = None;
                    held.due = held.due.filter(|due| !due.keeps_entry());
                } else if held.asking.is_none() && held.due.is_none() {
                    held.arm(target, is_shown);
                }
            }
            held.cools_at = held.cools_at.filter(|at| *at > now);
            if let Some((_, ask)) = held.retry.take_if(|(at, _)| *at <= now) {
                held.queue(ask);
            }
        }
        if !is_shown || watched.is_empty() {
            self.following = None;
            self.is_live = false;
        } else if self.following.is_none() {
            let (told, heard) = unbounded_channel();
            let mut work = JoinSet::new();
            work.spawn(asks.route(told));
            self.following = Some(Following { heard, _work: work });
        }
        if self.is_live {
            self.launch(asks);
        }
        self.held.retain(|_, held| !held.is_empty());
    }

    fn launch(&mut self, asks: &impl Asks) {
        let now = Instant::now();
        let route = self.route;
        for (target, held) in &mut self.held {
            let Some(due) = held.due else {
                continue;
            };
            let is_wanted = held.is_watched || due == Ask::Refresh;
            if !is_wanted || held.asking.is_some() && !due.overtakes() {
                held.due = None;
                continue;
            }
            if !target.can_be_asked(&route)
                || due.waits_to_settle() && self.settles_at.is_some()
                || due.waits_to_cool() && held.cools_at.is_some()
            {
                continue;
            }
            held.due = None;
            held.retry = None;
            if due != Ask::Confirm {
                held.cools_at = Some(now + COOLS_IN);
            }
            let last = held.entry.take().unwrap_or_default();
            let kept = last.kept.filter(|_| due == Ask::Move);
            held.entry = Some(match due.keeps_entry() {
                true => Entry { kept: None, ..last },
                false => Entry {
                    found: last.found.filter(|_| due.keeps_found()),
                    kept: kept.clone(),
                    ..Entry::default()
                },
            });
            let task = self.asking.spawn(asks.routed(target.clone(), route, kept));
            held.asking = Some(Asking { task, route });
        }
    }

    pub fn shown(&self) -> impl Iterator<Item = (&Target, Progress, Option<&Found>)> {
        let shown = self.held.iter();
        shown.filter_map(|(target, held)| {
            let entry = held.entry.as_ref()?;
            Some((target, entry.state, entry.found.as_ref()))
        })
    }
}

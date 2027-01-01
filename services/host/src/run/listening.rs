use std::future::Future;
use std::mem;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use serde::de::IgnoredAny;
use serde_json::json;
use tokio::sync::watch;
use tokio::time::{sleep_until, Instant};

use super::status::{now, NoticeKind, RunFailure, Shown, Status};
use super::{Ground, Inputs, Loss};
use crate::on_demand::{ordered, Network, OnDemand, Pausing};
use crate::relay::Caller;
use crate::updates::no_core;
use crate::worker::Work;

/// A device that passes between networks is not paused for each.
const PAUSE_AFTER: Duration = Duration::from_millis(600);

#[derive(Clone)]
struct Wanted {
    running: bool,
    /// Counts the starts and stops.
    asked: u64,
    /// Counts how often what the system set up was to be set up anew.
    renewed: u64,
    /// Until `opened`, for the config the Core is replaying may turn out empty.
    awaits_config: bool,
    rules: OnDemand,
    pausing: Pausing,
    stays_up: bool,
    starts_run: bool,
    held: Option<bool>,
    /// What nobody asked for waits until then.
    settles_at: Instant,
    core: Option<Caller>,
    /// What the status shows the outcome of.
    followed: Option<Mark>,
}

#[derive(Clone, Copy, PartialEq)]
enum Stand {
    Down,
    Stuck,
    Paused,
    Up,
}

#[derive(Clone, Copy, PartialEq)]
struct Mark {
    session: u64,
    asked: u64,
    renewed: u64,
    stand: Stand,
}

impl Wanted {
    fn mark(&self) -> Option<Mark> {
        let core = self.core.as_ref()?;
        Some(Mark {
            session: core.session(),
            asked: self.asked,
            renewed: self.renewed,
            stand: self.stand(true),
        })
    }

    fn goes_direct(&self) -> bool {
        self.running && self.stays_up && self.pausing.is_paused()
    }

    fn stand(&self, may_listen: bool) -> Stand {
        let runs = self.running && !self.awaits_config && may_listen;
        if !runs {
            Stand::Down
        } else if self.pausing.is_paused() && !self.stays_up {
            Stand::Paused
        } else {
            Stand::Up
        }
    }

    fn show(&self, shown: &Shown) {
        self.show_rules(shown);
        // Elsewhere what judges the network says what came of it.
        if self.starts_run || self.held.is_some() {
            shown.edit(|status| self.judged(status));
        }
    }

    fn show_rules(&self, shown: &Shown) {
        let rules = ordered(&self.rules, self.pausing.resumed.as_ref());
        shown.on_demand(rules.as_deref(), self.pausing.is_paused());
    }

    fn judged(&self, status: &mut Status) {
        status.to_pause = self.pausing.is_paused();
        // The system may know the network by a name that cannot be read here.
        let is_down = self.held == Some(true) && status.tunnel_up == Some(false);
        status.suspended = is_down || status.to_pause;
        status.network.clone_from(&self.pausing.network);
        status.resumed = self.pausing.resumed.is_some();
        status.stays_up = self.stays_up;
    }

    fn end_resume(&mut self, shown: &Shown) {
        if self.pausing.resumed.take().is_some() {
            self.show(shown);
        }
    }
}

pub(crate) struct Seen {
    /// None while it is stopped, and where the system took it down for a pause.
    pub since: Option<u64>,
    pub paused: bool,
    pub network: Option<Network>,
    pub resumed: bool,
    pub tunnel_up: bool,
    pub stays_up: bool,
    pub held: Option<bool>,
}

/// Has the Core listen when the user wants it to and the network does not
/// pause it, whatever became of the Core meanwhile. A start and a stop do not
/// wait for an apply.
pub(crate) struct Listening {
    wanted: Arc<watch::Sender<Wanted>>,
    shown: Arc<Shown>,
    /// The Core does not listen, and is not being told to.
    rests: Arc<AtomicBool>,
    work: Work,
}

struct Worker<G> {
    ground: G,
    stands: Stand,
    direct: bool,
    /// None where what is up is of no use any more.
    renewed: Option<u64>,
    wanted: Arc<watch::Sender<Wanted>>,
    seen: watch::Receiver<Wanted>,
    shown: Arc<Shown>,
    may_listen: bool,
    rests: Arc<AtomicBool>,
    session: Option<u64>,
    known_to_listen: Option<bool>,
    since: Option<u64>,
    /// The last start or stop this Core was brought in line with.
    heard: Option<u64>,
}

type SetUp<T> = Option<Result<T, Option<ApiError>>>;

async fn tell(core: &Caller, method: &str, params: &str) -> Result<(), ApiError> {
    core.call(method, params)
        .result::<IgnoredAny>()
        .await
        .map(drop)
}

impl Listening {
    pub fn start_worker(shown: Arc<Shown>, inputs: &impl Inputs, ground: impl Ground) -> Self {
        let (wanted, seen) = watch::channel(Wanted {
            running: false,
            asked: 0,
            renewed: 0,
            awaits_config: false,
            rules: OnDemand::default(),
            pausing: Pausing::default(),
            stays_up: false,
            starts_run: inputs.starts_run(),
            held: None,
            settles_at: Instant::now(),
            core: None,
            followed: None,
        });
        let wanted = Arc::new(wanted);
        let rests = Arc::new(AtomicBool::new(true));
        let worker = Worker {
            ground,
            stands: Stand::Down,
            direct: false,
            renewed: Some(0),
            wanted: wanted.clone(),
            seen,
            shown: shown.clone(),
            may_listen: inputs.may_listen(),
            rests: rests.clone(),
            session: None,
            known_to_listen: Some(false),
            since: None,
            heard: None,
        };
        Listening {
            wanted,
            shown,
            rests,
            work: Work::start(worker.work()),
        }
    }

    pub fn end(&self) -> impl Future<Output = ()> + Send + 'static {
        self.work.end()
    }

    pub fn set(&self, running: bool) {
        self.ask(running, false);
    }

    pub fn start(&self, replays: bool) {
        self.ask(true, replays);
    }

    fn ask(&self, running: bool, replays: bool) {
        self.wanted.send_modify(|wanted| {
            wanted.awaits_config = replays && (wanted.awaits_config || !wanted.running);
            if !(running && wanted.running) {
                wanted.end_resume(&self.shown);
            }
            wanted.running = running;
            wanted.asked += 1;
            self.shown.edit(|status| {
                status.running = running;
                let since = status.started_at.unwrap_or_else(now);
                status.started_at = running.then_some(since);
            });
        });
    }

    pub fn renew(&self) {
        self.wanted.send_modify(|wanted| wanted.renewed += 1);
    }

    /// Where the system starts and stops the run, which is to be `running`.
    pub fn pending(&self, running: bool) {
        self.shown.edit(|status| status.pending_run = Some(running));
    }

    pub fn observed(&self, seen: Seen) {
        self.wanted.send_modify(|wanted| {
            wanted.held = seen.held;
            let held = seen.held == Some(true);
            wanted.running = seen.since.is_some() || seen.paused || held;
            if !wanted.running && seen.held.is_some() {
                wanted.pausing.resumed = None;
            }
            self.shown.edit(|status| {
                status.pending_run = None;
                status.running = wanted.running;
                status.started_at = seen.since;
                status.suspended = seen.paused;
                status.to_pause = seen.paused;
                status.network = seen.network;
                status.resumed = seen.resumed;
                status.tunnel_up = Some(seen.tunnel_up);
                status.stays_up = seen.stays_up;
                status.direct = seen.stays_up && seen.paused;
                if wanted.held.is_some() {
                    wanted.judged(status);
                }
            });
            wanted.show_rules(&self.shown);
        });
    }

    pub fn is_paused(&self) -> bool {
        self.wanted.borrow().pausing.is_paused()
    }

    pub fn awaits_config(&self) -> bool {
        self.wanted.borrow().awaits_config
    }

    pub fn is_idle(&self) -> bool {
        let wanted = self.wanted.borrow();
        let has_core = wanted.core.as_ref().is_some_and(Caller::is_attached);
        !wanted.running && (!has_core || self.rests.load(Ordering::Relaxed))
    }

    #[cfg_attr(not(queried), expect(dead_code, reason = "nothing here is queried"))]
    pub fn is_settled(&self) -> bool {
        let wanted = self.wanted.borrow();
        match wanted.core.as_ref().is_some_and(Caller::is_attached) {
            true => wanted.followed == wanted.mark(),
            false => !self.shown.status().running,
        }
    }

    pub fn mark(&self) -> (u64, Option<u64>) {
        let wanted = self.wanted.borrow();
        (wanted.asked, self.shown.status().started_at)
    }

    /// None while there is none, which changes nothing.
    pub fn network(&self, network: Option<Network>) {
        self.judge(|wanted| wanted.pausing.moved(network));
    }

    pub fn on_demand(&self, rules: OnDemand) {
        self.judge(|wanted| {
            wanted.pausing.ruled(ordered(&rules, None));
            wanted.rules = rules;
        });
    }

    pub fn stays_up(&self, on: bool) {
        self.judge(|wanted| wanted.stays_up = on);
    }

    pub fn resume(&self, on: bool) -> Result<(), ApiError> {
        let mut resumed = Ok(());
        self.wanted.send_modify(|wanted| {
            if !on {
                wanted.pausing.resumed = None;
            } else if wanted.running && !wanted.pausing.resume() {
                let why = "the network cannot be told from another";
                resumed = Err(ApiError::rejected(why, false));
            }
            wanted.settles_at = Instant::now();
            wanted.show(&self.shown);
        });
        resumed
    }

    fn judge(&self, change: impl FnOnce(&mut Wanted)) {
        self.wanted.send_modify(|wanted| {
            let before = wanted.pausing.is_paused();
            change(wanted);
            if wanted.pausing.is_paused() != before {
                wanted.settles_at = Instant::now() + PAUSE_AFTER;
            }
            wanted.show(&self.shown);
        });
    }

    /// The Core has been sent its first config, so it may listen after that.
    pub fn opened(&self, core: Caller) {
        self.wanted.send_if_modified(|wanted| {
            if !core.is_attached() {
                return false;
            }
            let awaited = mem::take(&mut wanted.awaits_config);
            let last = wanted.core.as_ref().map(Caller::session);
            if last == Some(core.session()) {
                return awaited;
            }
            wanted.core = Some(core);
            if wanted.starts_run {
                self.shown.edit(|status| {
                    status.running = wanted.running;
                    status.started_at = wanted.running.then(now);
                });
            }
            true
        });
    }

    /// The next Core listens again if this one was to.
    pub fn closed(&self) {
        self.wanted.send_modify(|wanted| self.close(wanted));
    }

    fn close(&self, wanted: &mut Wanted) {
        wanted.core = None;
        self.shown.edit(|status| {
            status.running = false;
            status.started_at = None;
        });
    }

    /// Ends a start under way. The next Core listens if this one was to.
    pub fn lost(&self) {
        self.wanted.send_if_modified(|wanted| {
            let status = self.shown.status();
            let has_core = wanted.core.as_ref().is_some_and(Caller::is_attached);
            let is_paused = wanted.stand(true) == Stand::Paused;
            let is_starting = wanted.running && status.running && !status.ready;
            if has_core || is_paused || !is_starting {
                return false;
            }
            self.close(wanted);
            self.shown.failed(NoticeKind::StartFailed, &no_core());
            true
        });
    }
}

impl<G: Ground> Worker<G> {
    async fn work(mut self) {
        loop {
            let wanted = {
                let seen = self.seen.borrow_and_update();
                self.rests.store(false, Ordering::Relaxed);
                seen.clone()
            };
            let followed = wanted.mark();
            let again = self.follow(wanted).await;
            let rests = self.known_to_listen == Some(false);
            self.rests.store(rests, Ordering::Relaxed);
            self.shown
                .edit(|status| status.ready = self.known_to_listen == Some(true));
            if again {
                continue;
            }
            self.wanted.send_if_modified(|latest| {
                latest.followed = followed;
                false
            });
            tokio::select! {
                changed = self.seen.changed() => if changed.is_err() {
                    return;
                },
                why = self.ground.ended(), if self.stands != Stand::Down => self.give_up(why),
            }
        }
    }

    /// Whether to look again at once.
    async fn follow(&mut self, wanted: Wanted) -> bool {
        let direct = self.may_listen && wanted.goes_direct();
        let Some(core) = &wanted.core else {
            self.known_to_listen = Some(false);
            self.turn(direct, false);
            if let Err(error) = self.lower().await {
                self.still_up(&wanted, &error);
            }
            return false;
        };
        if self.session != Some(core.session()) {
            self.clear().await;
            self.session = Some(core.session());
            self.known_to_listen = Some(false);
            self.heard = None;
        }
        let last = self.renewed.replace(wanted.renewed);
        let stand = wanted.stand(self.may_listen);
        let is_up = self.stands == Stand::Up;
        let is_stuck = self.stands == Stand::Stuck && stand != Stand::Down;
        let is_stale = is_stuck || last.is_none_or(|last| is_up && last != wanted.renewed);
        if is_stale && self.stands != Stand::Down {
            if let Err(error) = self.lower().await {
                if stand == Stand::Down {
                    self.still_up(&wanted, &error);
                    return false;
                }
                self.shown.log(&format!("taking down: {error}"));
            }
            if let Err(error) = tell(core, "engine.stop", "{}").await {
                self.shown.log(&format!("engine.stop: {error}"));
            }
            self.known_to_listen = Some(false);
        }
        let listen = stand == Stand::Up;
        if self.known_to_listen != Some(true) {
            self.turn(direct, false);
        }
        let is_due = is_stale || self.stands == Stand::Stuck;
        let unasked = !is_due && self.heard == Some(wanted.asked);
        // One that refused to stop still listens without it.
        let stands = self.stands == stand || (listen && self.stands == Stand::Down);
        let is_there = self.known_to_listen == Some(listen) && stands;
        if is_there && self.direct == direct {
            let heard = self.heard.replace(wanted.asked);
            if !wanted.running && heard.is_some_and(|heard| heard != wanted.asked) {
                self.reset_traffic(core);
            }
            return false;
        }
        if unasked {
            tokio::select! {
                () = sleep_until(wanted.settles_at) => {}
                _ = self.seen.changed() => return true,
            }
        }
        self.turn(direct, is_there && listen);
        if is_there {
            return true;
        }
        self.heard = Some(wanted.asked);
        let mut system_proxy = None;
        let told = if listen {
            let Some(raised) = self.raise(core).await else {
                self.clear().await;
                return true;
            };
            match raised {
                Ok(address) => {
                    system_proxy = address;
                    let params = address.map_or(json!({}), |at| json!({"systemProxy": at}));
                    tell(core, "engine.start", &params.to_string()).await
                }
                Err(Some(error)) => Err(error),
                Err(None) => {
                    self.clear().await;
                    self.give_up(None);
                    return true;
                }
            }
        } else {
            if stand == Stand::Paused {
                let Some(paused) = self.pause(core).await else {
                    self.renewed = None;
                    return true;
                };
                if let Err(why) = paused {
                    self.clear().await;
                    self.give_up(why.map(Loss::Refused));
                    return true;
                }
            } else if let Err(error) = self.lower().await {
                self.still_up(&wanted, &error);
                return false;
            }
            match self.known_to_listen {
                Some(false) => Ok(()),
                _ => tell(core, "engine.stop", "{}").await,
            }
        };
        if let Err(error) = told {
            if listen {
                self.clear().await;
            }
            return self.fail(&wanted, core, listen, unasked, error);
        }
        self.known_to_listen = Some(listen);
        if listen {
            self.since = Some(now());
            self.shown.edit(|status| {
                status.system_proxy = system_proxy;
                status.not_started = None;
                if status.running {
                    status.started_at = self.since;
                }
            });
        } else if !wanted.running {
            self.reset_traffic(core);
        }
        true
    }

    async fn raise(&mut self, core: &Caller) -> SetUp<Option<SocketAddr>> {
        self.stands = Stand::Up;
        self.shown.edit(|status| status.ready = false);
        self.unless_over(core, self.ground.raise()).await
    }

    async fn pause(&mut self, core: &Caller) -> SetUp<()> {
        self.stands = Stand::Paused;
        self.shown.edit(|status| status.system_proxy = None);
        self.unless_over(core, self.ground.pause()).await
    }

    /// None once the run is to stand another way, or `core` is gone.
    async fn unless_over<T>(&self, core: &Caller, set_up: impl Future<Output = T>) -> Option<T> {
        let mut latest = self.wanted.subscribe();
        let session = Some(core.session());
        let is_over = |latest: &Wanted| {
            let has_core = latest.core.as_ref().map(Caller::session) == session;
            let is_stale = Some(latest.renewed) != self.renewed;
            latest.stand(self.may_listen) != self.stands || is_stale || !has_core
        };
        tokio::select! {
            biased;
            done = set_up => Some(done),
            _ = latest.wait_for(is_over) => None,
        }
    }

    /// Ends the run, but not one asked for since.
    fn give_up(&mut self, why: Option<Loss>) {
        self.renewed = None;
        self.wanted.send_if_modified(|latest| {
            if self.heard != Some(latest.asked) {
                return false;
            }
            latest.running = false;
            latest.asked += 1;
            latest.end_resume(&self.shown);
            self.shown.edit(|status| {
                status.running = false;
                status.started_at = None;
            });
            true
        });
        match why {
            Some(Loss::Refused(error)) => self.shown.failed(NoticeKind::StartFailed, &error),
            Some(Loss::Broke(fault)) => {
                let why = RunFailure::fault(fault);
                self.shown.notice(NoticeKind::TunFailed, why);
            }
            None => {}
        }
    }

    fn turn(&mut self, direct: bool, ends: bool) {
        if std::mem::replace(&mut self.direct, direct) != direct {
            self.shown.edit(|status| {
                status.direct = direct;
                status.direct_turns += u64::from(ends);
            });
        }
    }

    async fn lower(&mut self) -> Result<(), ApiError> {
        if self.stands == Stand::Down {
            return Ok(());
        }
        let system_proxy = self.shown.status().system_proxy;
        self.shown.edit(|status| status.system_proxy = None);
        let lowered = self.ground.lower().await;
        if lowered.is_ok() && self.stands == Stand::Stuck {
            self.down_after_all();
        }
        self.stands = match lowered {
            Ok(()) => Stand::Down,
            Err(_) => {
                self.shown.edit(|status| status.system_proxy = system_proxy);
                Stand::Stuck
            }
        };
        lowered
    }

    async fn clear(&mut self) {
        if let Err(error) = self.lower().await {
            self.shown.log(&format!("taking down: {error}"));
        }
    }

    /// The wish stays, so whatever changes next has it taken down again.
    fn still_up(&mut self, wanted: &Wanted, error: &ApiError) {
        self.wanted.send_if_modified(|latest| {
            if latest.asked != wanted.asked {
                return false;
            }
            if self.shown.status().running {
                self.shown.log(&format!("taking down: {error}"));
                return false;
            }
            self.heard = Some(latest.asked);
            let since = self.since.filter(|_| self.known_to_listen == Some(true));
            self.shown.edit(|status| {
                status.running = true;
                status.started_at = Some(since.unwrap_or_else(now));
            });
            self.shown.failed(NoticeKind::StopFailed, error);
            false
        });
    }

    /// Takes back what `still_up` showed, but not a start asked for since.
    fn down_after_all(&self) {
        self.wanted.send_if_modified(|latest| {
            let is_to_run = latest.running && latest.core.is_some();
            if self.heard == Some(latest.asked) && !is_to_run {
                self.shown.edit(|status| {
                    status.running = false;
                    status.started_at = None;
                });
            }
            false
        });
    }

    /// The next start does not wait for the answer.
    fn reset_traffic(&self, core: &Caller) {
        let reset = core.call("traffic.reset", "{}");
        let shown = self.shown.clone();
        tokio::spawn(async move {
            if let Err(error) = reset.result::<IgnoredAny>().await {
                shown.log(&format!("traffic.reset: {error}"));
            }
        });
    }

    fn fail(
        &mut self,
        wanted: &Wanted,
        core: &Caller,
        listen: bool,
        unasked: bool,
        error: ApiError,
    ) -> bool {
        // The next Core is told anew.
        if !core.is_attached() {
            if !wanted.running {
                self.known_to_listen = Some(false);
            }
            return false;
        }
        let unanswered = matches!(error.data, ErrorData::Timeout { .. });
        if unanswered {
            // One that does not answer proxies nothing it could be trusted with.
            self.known_to_listen = None;
        }
        if unasked && !listen {
            let log = format!("a stop the user did not ask for: {error}");
            self.shown.log(&log);
            return false;
        }
        let running = self.known_to_listen == Some(true);
        if !running {
            self.reset_traffic(core);
        }
        self.wanted.send_if_modified(|latest| {
            if latest.asked != wanted.asked {
                return false;
            }
            latest.running = running;
            if !running {
                latest.end_resume(&self.shown);
            }
            self.shown.edit(|status| {
                status.running = running;
                status.started_at = self.since.filter(|_| running);
            });
            let kind = if listen {
                NoticeKind::StartFailed
            } else {
                NoticeKind::StopFailed
            };
            self.shown.failed(kind, &error);
            true
        });
        true
    }
}

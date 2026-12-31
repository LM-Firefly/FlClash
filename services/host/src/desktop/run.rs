use std::future::{pending, Future};
use std::sync::Arc;

use concord_proto::types::ServiceFault;
use concord_proto::ApiError;
use futures_util::future::{join, BoxFuture, FutureExt};
use tokio::sync::mpsc;
use tokio::task::JoinSet;

use super::authorization::{Demand, Grant, Tun};
use super::helper::Helper;
use super::launch::Launch;
use super::lifecycle::{Cause, Config, Failure, Lifecycle, Session, Settled, Timeouts};
use super::platform::{Means, Places, Platform};
use super::privilege::{authorize, is_authorized, Authorized};
use crate::relay::{CorePort, Relay};
use crate::run::applying::Run;
use crate::run::collector::{Collector, Pace};
use crate::run::status::{CoreState, NoticeKind, RunFailure, Status, Takeover};
use crate::run::{answer, is_session_ended, session_ended, Inputs, Reply, Rights};
use crate::topics::Topics;
use crate::worker::Work;

pub(crate) struct Parts<I, P, L> {
    pub inputs: Arc<I>,
    pub topics: Arc<Topics>,
    pub platform: Arc<P>,
    pub places: Places,
    pub helper: Arc<Helper<P>>,
    pub launch: L,
    pub relay: Relay,
    pub port: CorePort,
    pub address: String,
    pub hello: String,
    pub check_pid: bool,
    pub timeouts: Timeouts,
}

/// Runs the desktop's Core: its process, what it runs, whether it listens, and
/// the user's leave for a TUN.
pub(crate) struct Desktop<I, P> {
    inner: Arc<Inner<I, P>>,
    work: Work,
    collector: Collector,
    _collecting: Work,
}

struct Inner<I, P> {
    run: Run<I>,
    leave: Arc<Leave<P>>,
    lifecycle: Arc<Lifecycle>,
    events: mpsc::UnboundedSender<Event>,
}

struct Arrival {
    done: BoxFuture<'static, Result<(), ApiError>>,
    is_restart: bool,
}

enum Event {
    Connect,
    /// `fresh` is for a grant, which only a Core launched after it has.
    Restart {
        fresh: bool,
        reply: Reply,
    },
    Ask,
    Granted(Grant),
    Refused(RunFailure),
}

impl<I: Inputs, P: Platform> Desktop<I, P> {
    pub fn start_worker<L: Launch>(parts: Parts<I, P, L>) -> Self {
        let Parts {
            inputs, platform, ..
        } = parts;
        let tun = Arc::new(Tun::default());
        let (lost, losses) = mpsc::unbounded_channel();
        let demand = {
            let (inputs, platform, tun) = (inputs.clone(), platform.clone(), tun.clone());
            move || demand(&*inputs, &*platform, &tun)
        };
        let (collector, asked) = Collector::open(Pace::default());
        let leaving = {
            let (inputs, collector) = (inputs.clone(), collector.clone());
            move || {
                let last = join(collector.last(), inputs.gathering().ask_and_wait());
                last.map(drop).boxed()
            }
        };
        let config = Config {
            platform: platform.clone(),
            launch: parts.launch,
            port: parts.port,
            address: parts.address,
            hello: parts.hello,
            check_pid: parts.check_pid,
            timeouts: parts.timeouts,
            demand: Box::new(demand),
            leaving: Box::new(leaving),
        };
        let lifecycle = Arc::new(Lifecycle::start_worker(config, lost));
        let (events, given) = mpsc::unbounded_channel();
        let leave = Arc::new(Leave {
            platform: platform.clone(),
            places: parts.places,
            helper: parts.helper,
            tun,
            lifecycle: lifecycle.clone(),
            events: events.clone(),
        });
        let log = Box::new(move |line: &str| platform.log(line));
        let relay = parts.relay.clone();
        let run = Run::start_worker(
            inputs.clone(),
            leave.clone(),
            (),
            parts.relay,
            parts.topics,
            log,
        );
        let collecting = asked.work(inputs, relay, run.shown().clone());
        let inner = Arc::new(Inner {
            run,
            leave,
            lifecycle,
            events,
        });
        let work = Work::start(inner.clone().work(losses, given));
        Desktop {
            inner,
            work,
            collector,
            _collecting: Work::start(collecting),
        }
    }

    pub fn collector(&self) -> &Collector {
        &self.collector
    }

    pub fn run(&self) -> &Run<I> {
        &self.inner.run
    }

    /// Starts the Core without having it listen.
    pub fn connect(&self) {
        self.inner.tell(Event::Connect);
    }

    /// Whether it worked is in the topic `run`, and a failure in `notices`.
    pub fn start(&self) {
        drop(self.inner.run.listen());
        if !self.inner.is_up() {
            self.connect();
        }
    }

    pub fn stop(&self) {
        self.inner.run.listening().set(false);
    }

    /// Restarts that overlap are one, and answer how the last of them ended.
    pub fn restart(&self) -> impl Future<Output = Result<(), ApiError>> {
        self.inner.restart(false)
    }

    /// The Core is given nothing after this, and goes on.
    pub fn end_run(&self) -> impl Future<Output = ()> + Send + 'static {
        let (starting, run) = (self.work.end(), self.inner.run.end());
        async move {
            starting.await;
            run.await;
        }
    }

    pub fn close(&self) -> impl Future<Output = bool> + Send + 'static {
        self.inner.lifecycle.close()
    }

    /// A TUN refused in this run is asked about again.
    pub fn tun_turned_on(&self) {
        let run = &self.inner.run;
        self.inner.leave.turned_on();
        run.shown().edit(|status| status.tun = Takeover::Pending);
        run.edited();
    }

    pub fn is_authorized(&self) -> impl Future<Output = bool> + Send + 'static {
        let leave = self.inner.leave.clone();
        async move { is_authorized(&*leave.platform, &leave.places, &leave.helper).await }
    }

    pub fn retry_tun(&self) {
        if self.inner.run.shown().status().tun.is_failed() {
            self.tun_turned_on();
        }
    }
}

impl<I: Inputs, P: Platform> Inner<I, P> {
    fn is_up(&self) -> bool {
        let is_set_up = self.run.shown().status().core == CoreState::Connected;
        is_set_up && self.lifecycle.session().is_some()
    }

    async fn work(
        self: Arc<Self>,
        mut lost: mpsc::UnboundedReceiver<Failure>,
        mut events: mpsc::UnboundedReceiver<Event>,
    ) {
        let mut tasks = JoinSet::new();
        let mut arrival: Option<Arrival> = None;
        let mut waiting: Vec<Reply> = vec![];
        loop {
            tokio::select! {
                // A loss is told before the next Core is opened.
                biased;
                Some(failure) = lost.recv() => self.went_down(&failure, NoticeKind::CoreLost),
                Some(event) = events.recv() => match event {
                    Event::Connect => {
                        if arrival.is_none() && !self.is_up() {
                            let done = match self.lifecycle.session() {
                                None => self.connect(self.lifecycle.start()),
                                // It could not be set up.
                                Some(_) => self.connect(self.lifecycle.restart()),
                            };
                            arrival = Some(Arrival { done, is_restart: false });
                        }
                    }
                    Event::Restart { fresh, reply } => {
                        waiting.push(reply);
                        if fresh || !arrival.as_ref().is_some_and(|core| core.is_restart) {
                            let done = self.connect(self.lifecycle.restart());
                            arrival = Some(Arrival { done, is_restart: true });
                        }
                    }
                    Event::Ask => {
                        tasks.spawn(self.clone().ask());
                    }
                    Event::Granted(grant) => {
                        let inner = self.clone();
                        tasks.spawn(async move { inner.use_grant(grant).await });
                    }
                    Event::Refused(why) => self.refused(why),
                },
                done = arrived(&mut arrival) => {
                    arrival = None;
                    for reply in waiting.drain(..) {
                        let _ = reply.send(done.clone());
                    }
                }
                Some(_) = tasks.join_next() => {}
            }
        }
    }

    fn tell(&self, event: Event) {
        let _ = self.events.send(event);
    }

    fn restart(&self, fresh: bool) -> impl Future<Output = Result<(), ApiError>> {
        let (reply, answered) = answer();
        self.run.release();
        self.tell(Event::Restart { fresh, reply });
        answered
    }

    fn connect(
        self: &Arc<Self>,
        settled: impl Future<Output = Settled> + Send + 'static,
    ) -> BoxFuture<'static, Result<(), ApiError>> {
        let shown = self.run.shown();
        shown.edit(Status::core_connects);
        let inner = self.clone();
        let connected = async move {
            let settled = settled.await.map_err(|failure| {
                inner.went_down(&failure, NoticeKind::CoreFailed);
                inner.run.listening().set(false);
                ApiError::unavailable("core", failure.to_string())
            })?;
            let session = settled.ok_or_else(session_ended)?;
            inner.check(&session);
            let core = inner.run.caller().ok_or_else(session_ended)?;
            let applied = inner.run.open_or_tell(core).await;
            let refused = applied.as_ref().err();
            if refused.is_some_and(|error| !is_session_ended(error)) {
                inner.run.listening().set(false);
            }
            applied
        };
        connected.boxed()
    }

    fn went_down(&self, failure: &Failure, kind: NoticeKind) {
        let shown = self.run.shown();
        self.run.listening().closed();
        let policy_error = match failure.cause.as_deref() {
            Some(Cause::Launch(error)) => error.policy_error(),
            _ => None,
        };
        let why = RunFailure {
            message: Some(failure.to_string()),
            policy_error,
            ..RunFailure::of(failure.code)
        };
        shown.edit(|status| status.core_stopped(why.clone()));
        shown.notice(kind, why);
    }

    /// A launch that needed the Helper and went without it cannot have a TUN.
    fn check(&self, session: &Session) {
        let leave = &self.leave;
        let demand = demand(self.run.inputs(), &*leave.platform, &leave.tun);
        if Tun::is_unprivileged(session, demand) && leave.tun.disable() {
            self.denied(match leave.helper.has_manifest() {
                true => Authorized::Refused,
                false => Authorized::NoManifest,
            });
        }
    }

    fn denied(&self, answer: Authorized) {
        let code = match answer {
            Authorized::Already | Authorized::Now => return,
            Authorized::Refused => "not_authorized",
            Authorized::NotOwnData => "not_own_data",
            Authorized::NoManifest => "damaged_install",
        };
        self.refused(RunFailure::of(code));
    }

    fn refused(&self, why: RunFailure) {
        self.tun_failed(why);
        self.run.edited();
    }

    fn tun_failed(&self, why: RunFailure) {
        let failed = Takeover::Failed { why: why.clone() };
        self.run.shown().edit(|status| status.tun = failed);
        self.run.shown().notice(NoticeKind::TunFailed, why);
    }

    async fn ask(self: Arc<Self>) {
        let leave = &self.leave;
        let asking = async {
            let shown = self.run.shown();
            shown.edit(|status| status.tun = Takeover::Pending);
            authorize(&*leave.platform, &leave.places, &leave.helper).await
        };
        let revision = || self.lifecycle.revision();
        match leave.tun.ask(asking, revision).await {
            Ok(Some((_, Some(grant)))) => self.use_grant(grant).await,
            Ok(Some((answer, None))) => self.denied(answer),
            Ok(None) => {}
            Err(error) => {
                // Not an edit, which would have the user asked again at once.
                self.tun_failed(RunFailure {
                    message: Some(error.to_string()),
                    ..RunFailure::of("not_authorized")
                });
            }
        }
    }

    async fn use_grant(self: &Arc<Self>, grant: Grant) {
        let leave = &self.leave;
        if leave.admits() {
            self.run.edited();
        } else if self.restart(true).await.is_err() {
            leave.tun.revoke(grant);
        }
    }
}

async fn arrived(arrival: &mut Option<Arrival>) -> Result<(), ApiError> {
    match arrival {
        Some(arrival) => (&mut arrival.done).await,
        None => pending().await,
    }
}

fn demand<I: Inputs, P: Platform>(inputs: &I, platform: &P, tun: &Tun) -> Option<Demand> {
    let helps = platform.means() == Means::Helper && inputs.wants_tun();
    helps.then(|| tun.demand(platform.helper_installed()))?
}

pub(crate) struct Leave<P> {
    platform: Arc<P>,
    places: Places,
    helper: Arc<Helper<P>>,
    tun: Arc<Tun>,
    lifecycle: Arc<Lifecycle>,
    events: mpsc::UnboundedSender<Event>,
}

impl<P: Platform> Leave<P> {
    fn needs_helper(&self) -> bool {
        self.platform.means() == Means::Helper
    }

    fn turned_on(&self) {
        let session = self.lifecycle.session();
        self.tun.turned_on(session.as_ref(), self.needs_helper());
    }

    fn admits(&self) -> bool {
        let session = self.lifecycle.session();
        self.tun.admits(session.as_ref(), self.needs_helper())
    }
}

impl<P: Platform> Rights for Leave<P> {
    async fn may_have_tun(&self, wanted: bool) -> bool {
        if wanted && self.tun.is_open() {
            if !is_authorized(&*self.platform, &self.places, &self.helper).await {
                let _ = self.events.send(Event::Ask);
                return false;
            }
            if let (Some(grant), false) = (self.tun.allow(), self.admits()) {
                let _ = self.events.send(Event::Granted(grant));
            }
        }
        self.admits()
    }

    fn tun_failed(&self, fault: &ServiceFault) {
        if self.tun.disable() {
            let _ = self
                .events
                .send(Event::Refused(RunFailure::fault(fault.clone())));
        }
    }
}

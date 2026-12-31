use std::collections::VecDeque;
use std::future::{pending, Future};
use std::mem;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{
    ChangeSeq, ConfigApplyResult, EngineState, EngineStatus, ProxySelectResult,
};
use concord_proto::{ApiError, ErrorData};
use query::asked::after_pick;
use serde::de::IgnoredAny;
use serde_json::{json, Value as Json};
use tokio::sync::{mpsc, oneshot, Notify};
use tokio::task::JoinSet;
use tokio::time::Instant;

use super::events::{self, due};
use super::listening::Listening;
use super::status::{
    Applied, CoreState, Log, NoticeKind, RunFailure, Shown, Status, Takeover, Way,
};
use super::sync::{Ended, Write};
use super::{answer, is_session_ended, session_ended};
use super::{Composed, Ground, Inputs, Made, Reply, Rights, Syncing};
use crate::making::LeftOut;
use crate::relay::{Caller, Relay};
use crate::topics::Topics;
use crate::worker::{closed, Work};

const PATCH_AFTER: Duration = Duration::from_millis(600);

/// Picks that follow one another in a group cut the connections once.
const PICK_AFTER: Duration = Duration::from_millis(600);

/// An apply put off waits as long as the last one took. The upper bound is for
/// one that waited for a download, which says little of the next.
const APPLY_AFTER: (Duration, Duration) = (Duration::from_secs(2), Duration::from_secs(10));

/// Everything that changes what the Core runs, in the order it was asked for.
/// What waited for a Core that is gone fails, but for a pick, which is saved.
/// The next Core is first given the whole config.
pub(crate) struct Run<I> {
    shared: Arc<Shared<I>>,
    relay: Relay,
    listening: Arc<Listening>,
    work: Work,
}

pub(super) struct Shared<I> {
    pub inputs: Arc<I>,
    pub shown: Arc<Shown>,
    pub sync: Syncing,
    pub reread: Notify,
    carried: Mutex<Carried>,
    jobs: mpsc::UnboundedSender<Job>,
    unfinished_jobs: AtomicUsize,
}

pub(super) struct Known {
    profile: Option<i64>,
    made: Made,
    /// As the files were for the Core that was given it, which `is` does not compare.
    stamps: String,
    /// With the picks. None once a Core runs it, which is told of each.
    params: Option<String>,
}

impl Known {
    fn is(&self, composed: &Composed) -> bool {
        self.profile == composed.profile
            && composed.made.as_ref() == Ok(&self.made)
            && (self.params.as_ref()).is_none_or(|params| *params == composed.apply_params)
    }
}

pub(super) enum Config {
    Replayed,
    Given(Known),
}

#[derive(Default)]
struct Carried {
    number: u64,
    config: Option<Known>,
    started_with: Option<u64>,
}

impl Carried {
    /// Once, for the Core may have been given another since.
    fn take(&mut self) -> Option<Known> {
        let is_there = self.started_with == Some(self.number);
        self.config.take_if(|_| is_there)
    }
}

enum Job {
    Hold(bool),
    Open(Caller, Reply),
    Start(Reply),
    /// An app is there to make the config again.
    Claim,
    Apply {
        force: bool,
        reply: Option<Reply>,
    },
    Switched,
    ApplyLater {
        force: bool,
        reply: Option<Reply>,
    },
    Edited,
    Pick {
        profile: i64,
        group: String,
        proxy: String,
        saved: oneshot::Receiver<(String, Reply)>,
    },
    /// The system's default interface; None while there is none.
    Uplink(Option<String>),
    Turn(oneshot::Sender<Turn>),
}

/// Holds the queue until it is dropped, but for the applies it asks for.
pub(crate) struct Turn {
    core: Option<Caller>,
    applies: mpsc::UnboundedSender<Reply>,
}

impl Turn {
    pub fn core(&self) -> Option<&Caller> {
        self.core.as_ref().filter(|core| core.is_attached())
    }

    pub fn apply(&self) -> impl Future<Output = Result<(), ApiError>> {
        let (reply, answered) = answer();
        let _ = self.applies.send(reply);
        answered
    }
}

/// Saved, and not given to the Core yet.
struct Picked {
    profile: i64,
    group: String,
    proxy: String,
    before: String,
    at: Instant,
    replies: Vec<Reply>,
}

pub(super) struct Queue<I, R> {
    pub(super) shared: Arc<Shared<I>>,
    rights: Arc<R>,
    pub(super) listening: Arc<Listening>,
    jobs: mpsc::UnboundedReceiver<Job>,
    core: Option<Caller>,
    events: JoinSet<()>,
    holds: bool,
    /// None while it is not known, as once a change did not reach the Core.
    pub(super) runs: Option<Config>,
    started_at: Option<u64>,
    took: Duration,
    apply_at: Option<Instant>,
    apply_forced: bool,
    await_apply: Vec<Reply>,
    patch_at: Option<Instant>,
    picks: VecDeque<Picked>,
    uplink: Option<Option<String>>,
}

impl<I: Inputs> Run<I> {
    pub fn start_worker(
        inputs: Arc<I>,
        rights: Arc<impl Rights>,
        ground: impl Ground,
        relay: Relay,
        topics: Arc<Topics>,
        log: Log,
    ) -> Self {
        // The inputs may hold it.
        let told = Arc::downgrade(&inputs);
        let words = Box::new(move |kind, detail: &Json| {
            let inputs = told.upgrade();
            inputs.map_or_else(String::new, |inputs| inputs.words(kind, detail))
        });
        let shown = Arc::new(Shown::new(topics, log, words));
        let listening = Listening::start_worker(shown.clone(), &*inputs, ground);
        let listening = Arc::new(listening);
        let (jobs, given) = mpsc::unbounded_channel();
        let shared = Arc::new(Shared {
            inputs,
            shown,
            sync: Arc::default(),
            reread: Notify::new(),
            carried: Mutex::default(),
            jobs,
            unfinished_jobs: AtomicUsize::new(0),
        });
        let queue = Queue {
            shared: shared.clone(),
            rights,
            listening: listening.clone(),
            jobs: given,
            core: None,
            events: JoinSet::new(),
            holds: false,
            runs: None,
            started_at: None,
            took: Duration::ZERO,
            apply_at: None,
            apply_forced: false,
            await_apply: vec![],
            patch_at: None,
            picks: VecDeque::new(),
            uplink: None,
        };
        Run {
            shared,
            relay,
            listening,
            work: Work::start(queue.work()),
        }
    }

    pub fn end(&self) -> impl Future<Output = ()> + Send + 'static {
        let (queue, listening) = (self.work.end(), self.listening.end());
        async move {
            queue.await;
            listening.await;
        }
    }

    pub fn caller(&self) -> Option<Caller> {
        self.relay.caller()
    }

    pub fn listening(&self) -> &Listening {
        &self.listening
    }

    /// Whether nothing asked for is on its way, but for an apply put off after an edit.
    #[cfg_attr(not(queried), expect(dead_code, reason = "nothing here is queried"))]
    pub fn is_settled(&self) -> bool {
        let is_done = self.shared.unfinished_jobs.load(Ordering::Acquire) == 0;
        let status = self.shown().status();
        // A stop does not take the question back.
        let is_asking = status.running && status.tun == Takeover::Pending;
        let is_moving = status.applying || status.core == CoreState::Connecting;
        is_done && !is_moving && !is_asking && self.listening.is_settled()
    }

    pub fn shown(&self) -> &Arc<Shown> {
        &self.shared.shown
    }

    pub fn sync(&self) -> Syncing {
        self.shared.sync.clone()
    }

    pub fn inputs(&self) -> &I {
        &self.shared.inputs
    }

    /// Answers how the first apply of `core` ended.
    pub fn open(&self, core: Caller) -> impl Future<Output = Result<(), ApiError>> {
        self.shared.ask(|reply| Job::Open(core, reply))
    }

    /// As `open`, and tells the user why it failed.
    pub async fn open_or_tell(&self, core: Caller) -> Result<(), ApiError> {
        let applied = self.open(core).await;
        let refused = applied.as_ref().err();
        if let Some(error) = refused.filter(|error| !is_session_ended(error)) {
            let shown = self.shown();
            match shown.status().stopped_by {
                Some(why) => shown.notice(NoticeKind::CoreFailed, why),
                None => shown.failed(NoticeKind::ApplyFailed, error),
            }
        }
        applied
    }

    /// A Core left without the user's config is given it once more, which is answered.
    pub fn listen(&self) -> impl Future<Output = Result<(), ApiError>> {
        self.listening.start(self.shared.inputs.replay().is_some());
        self.shared.ask(Job::Start)
    }

    pub fn claim(&self) {
        self.shared.tell(Job::Claim);
    }

    /// The next Core is given no config until one is asked for.
    pub fn hold(&self) {
        self.shared.tell(Job::Hold(true));
    }

    pub fn release(&self) {
        self.shared.tell(Job::Hold(false));
    }

    /// For whoever starts the next Core with it, which asks for a config too.
    pub fn carry(&self, profile: Option<i64>, made: Made, stamps: String, params: String) -> u64 {
        self.release();
        self.shared.inputs.record().inspect(|record| record.clear());
        let mut carried = lock(&self.shared.carried);
        carried.number += 1;
        carried.config = Some(Known {
            profile,
            made,
            stamps,
            params: Some(params),
        });
        carried.number
    }

    pub fn started_with(&self, number: Option<u64>) {
        lock(&self.shared.carried).started_with = number;
    }

    /// Unless forced, a config the Core already runs is not sent again.
    pub fn apply(&self, force: bool) -> impl Future<Output = Result<(), ApiError>> {
        self.shared.ask(move |reply| Job::Apply {
            force,
            reply: Some(reply),
        })
    }

    /// As `apply_later`, for what cannot wait: the app may be suspended soon.
    pub fn apply_at_once(&self) {
        let (force, reply) = (false, None);
        self.shared.tell(Job::Apply { force, reply });
    }

    /// Those asked for before it begins are one.
    pub fn apply_later(&self, force: bool) {
        let reply = None;
        self.shared.tell(Job::ApplyLater { force, reply });
    }

    /// As `apply_later`, and answers once the Core runs what is stored now.
    pub fn applied_later(&self, force: bool) -> impl Future<Output = Result<(), ApiError>> {
        self.shared.ask(move |reply| Job::ApplyLater {
            force,
            reply: Some(reply),
        })
    }

    pub fn switched(&self) {
        self.shared.tell(Job::Switched);
    }

    /// A setting changed that `config.patch` carries.
    pub fn edited(&self) {
        self.shared.edited();
    }

    pub fn restoring(&self) {
        lock(&self.shared.sync).restore_started();
    }

    pub fn restored(&self, stored: bool) {
        lock(&self.shared.sync).restore_ended(stored);
        if !stored {
            self.shared.reread.notify_one();
        }
    }

    /// An empty `proxy` clears the pick. `profile` need not be the current one.
    pub fn pick(
        &self,
        profile: i64,
        group: String,
        proxy: String,
    ) -> impl Future<Output = Result<(), ApiError>> {
        let (reply, answered) = answer();
        let (done, saved) = oneshot::channel();
        let shared = &self.shared;
        // One hold of the lock keeps picks saved, sent and set against the Core's in one order.
        let mut sync = lock(&shared.sync);
        sync.pick_started(profile, &group);
        let told = move |before| match before {
            Ok(before) => drop(done.send((before, reply))),
            Err(error) => drop(reply.send(Err(error))),
        };
        shared.inputs.pick(profile, &group, &proxy, Box::new(told));
        shared.tell(Job::Pick {
            profile,
            group,
            proxy,
            saved,
        });
        answered
    }

    #[cfg_attr(
        not(desktop),
        expect(dead_code, reason = "only a desktop follows the network itself")
    )]
    pub fn uplink(&self, uplink: Option<String>) {
        self.shared.tell(Job::Uplink(uplink));
    }

    pub fn turn(&self) -> impl Future<Output = Result<Turn, ApiError>> {
        let (given, turn) = oneshot::channel();
        self.shared.tell(Job::Turn(given));
        async { turn.await.map_err(|_| closed()) }
    }
}

impl<I> Shared<I> {
    pub fn edited(&self) {
        lock(&self.sync).patch_wanted();
        self.tell(Job::Edited);
    }

    fn tell(&self, job: Job) {
        self.unfinished_jobs.fetch_add(1, Ordering::Relaxed);
        let _ = self.jobs.send(job);
    }

    fn ask(&self, job: impl FnOnce(Reply) -> Job) -> impl Future<Output = Result<(), ApiError>> {
        let (reply, answered) = answer();
        self.tell(job(reply));
        answered
    }

    pub(super) fn log(&self, what: &str, result: Result<IgnoredAny, ApiError>) {
        if let Err(error) = result {
            self.shown.log(&format!("{what}: {error}"));
        }
    }
}

impl<I: Inputs, R: Rights> Queue<I, R> {
    /// Whether the Core may have one, and what shows it as the Core is given the
    /// config: before that, for a fault of it is shown after.
    async fn tun(&self) -> (bool, impl FnOnce(&mut Status)) {
        let shared = &self.shared;
        let wanted = shared.inputs.wants_tun();
        let may_have = self.rights.may_have_tun(wanted).await;
        let had_failed = shared.shown.status().tun.is_failed();
        let show = move |status: &mut Status| {
            let fails_since = status.tun.is_failed() && !had_failed;
            match (wanted, may_have) {
                (false, _) => status.tun = Takeover::Off,
                (true, true) if !fails_since => status.tun = Takeover::On,
                _ => {}
            }
        };
        (may_have, show)
    }

    async fn work(mut self) {
        loop {
            tokio::select! {
                job = self.jobs.recv() => match job {
                    Some(job) => {
                        self.run(job).await;
                        self.shared.unfinished_jobs.fetch_sub(1, Ordering::Release);
                    }
                    None => return,
                },
                () = due(self.patch_at) => self.patch().await,
                () = due(self.picks.front().map(|next| next.at)) => self.send_pick().await,
                () = due(self.apply_at) => drop(self.apply_unasked(false).await),
                () = gone(self.core.as_ref()) => {
                    self.core = None;
                    drop(self.shared.inputs.collect(self.shared.sync.clone(), false));
                    self.shared.shown.edit(Status::core_gone);
                }
            }
        }
    }

    async fn run(&mut self, job: Job) {
        match job {
            Job::Hold(holds) => self.holds = holds,
            Job::Open(core, reply) => {
                let _ = reply.send(self.open(core).await);
            }
            Job::Start(reply) => {
                self.holds = false;
                let _ = reply.send(self.start().await);
            }
            Job::Claim => {
                if lock(&self.shared.sync).replays() && self.core().is_ok() {
                    let _ = self.apply_unasked(false).await;
                }
            }
            Job::Apply { force, reply } => match reply {
                Some(reply) => drop(reply.send(self.apply_asked(force).await)),
                None => drop(self.apply_unasked(force).await),
            },
            Job::Pick {
                profile,
                group,
                proxy,
                saved,
            } => match saved.await {
                Ok(saved) => self.pick(profile, group, proxy, saved),
                Err(_) => lock(&self.shared.sync).picks_ended(profile, &group, 1),
            },
            Job::Switched => {
                // One carried is about to be read by whoever starts the Core.
                let is_carried = lock(&self.shared.carried).config.is_some();
                if self.core().is_err() && !is_carried {
                    self.shared.inputs.discard().await;
                }
                drop(self.apply_unasked(true).await);
            }
            Job::ApplyLater { force, reply } => {
                self.holds = false;
                let (least, most) = APPLY_AFTER;
                self.apply_at = Some(Instant::now() + self.took.clamp(least, most));
                self.apply_forced |= force;
                self.await_apply.extend(reply);
            }
            Job::Edited => self.patch_at = Some(Instant::now() + PATCH_AFTER),
            Job::Uplink(uplink) => self.move_to(uplink).await,
            Job::Turn(given) => self.give(given).await,
        }
    }

    async fn start(&mut self) -> Result<(), ApiError> {
        let Ok(core) = self.core() else {
            return Ok(());
        };
        let has_config = self.runs.is_some();
        match self.shared.inputs.replay() {
            Some(replay) if !has_config || self.listening.awaits_config() => {
                let replayed = self.replay(&core, &replay).await;
                self.tell_why(self.settle(replayed))
            }
            None if !has_config => self.apply_unasked(true).await,
            _ => {
                self.listening.opened(core);
                Ok(())
            }
        }
    }

    async fn give(&mut self, given: oneshot::Sender<Turn>) {
        let (applies, mut asked) = mpsc::unbounded_channel();
        let core = self.core().ok();
        if given.send(Turn { core, applies }).is_err() {
            return;
        }
        while let Some(reply) = asked.recv().await {
            let _ = reply.send(self.apply_asked(false).await);
        }
    }

    async fn apply_unasked(&mut self, force: bool) -> Result<(), ApiError> {
        let applied = self.apply_asked(force).await;
        self.tell_why(applied)
    }

    fn tell_why(&self, applied: Result<(), ApiError>) -> Result<(), ApiError> {
        if let (Err(error), Ok(_)) = (&applied, self.core()) {
            self.shared.shown.failed(NoticeKind::ApplyFailed, error);
        }
        applied
    }

    async fn apply_asked(&mut self, force: bool) -> Result<(), ApiError> {
        self.holds = false;
        let applied = self.apply(force, None).await;
        if self.core().is_err() {
            self.runs = None;
        }
        self.settle(applied)
    }

    /// Whatever failed while the Core went failed because of that.
    fn settle(&self, done: Result<(), ApiError>) -> Result<(), ApiError> {
        done.map_err(|error| self.core().err().unwrap_or(error))
    }

    fn core(&self) -> Result<Caller, ApiError> {
        let core = self.core.as_ref().filter(|core| core.is_attached());
        core.cloned().ok_or_else(session_ended)
    }

    /// A Core that cannot be set up is none: nothing else is given to it.
    async fn open(&mut self, core: Caller) -> Result<(), ApiError> {
        let is_first = self.events.is_empty();
        self.events.shutdown().await;
        if !is_first {
            // What waits to be saved is judged by what `reset` forgets.
            self.shared.inputs.adopted().await;
        }
        let had = self.config_of_opened();
        self.runs = None;
        self.core = None;
        lock(&self.shared.sync).reset();
        let shown = &self.shared.shown;
        shown.edit(|status| status.core_opens(core.session()));
        let ready = self.set_up(&core).await;
        // One that is gone was shown so already.
        if !core.is_attached() {
            return Err(session_ended());
        }
        self.shared.shown.edit(|status| match &ready {
            Ok(has_config) => status.core_opened(*has_config, !self.holds),
            Err(error) => {
                status.core_stopped(RunFailure {
                    message: Some(error.message.clone()),
                    ..RunFailure::of("not_set_up")
                });
            }
        });
        let has_config = ready?;
        let events = events::follow(core.clone(), self.shared.clone(), self.rights.clone());
        self.events.spawn(events);
        self.core = Some(core.clone());
        if !has_config {
            // Its first one replaces what the last Core saved.
            let sync = self.shared.sync.clone();
            self.shared.inputs.collect(sync, false).await;
        }
        if mem::take(&mut self.holds) {
            return Ok(());
        }
        if let Some(replay) = self.shared.inputs.replay() {
            let replayed = self.replay(&core, &replay).await;
            self.shared.shown.edit(|status| status.applying = false);
            return self.settle(replayed);
        }
        let had = had.filter(|_| has_config);
        // An extension's Core was given it by an earlier app, or ran what it had saved.
        let outlasts = has_config && !self.shared.inputs.starts_run();
        self.runs = outlasts.then_some(Config::Replayed);
        let applied = self.apply(!outlasts, had).await;
        self.settle(applied)
    }

    /// One the system started outlasts its connection to the app.
    fn config_of_opened(&mut self) -> Option<Known> {
        let started_at = self.shared.shown.status().started_at;
        let started_at = started_at.filter(|_| !self.shared.inputs.starts_run());
        let last = mem::replace(&mut self.started_at, started_at);
        if started_at.is_none() || started_at != last {
            return lock(&self.shared.carried).take();
        }
        let nothing_waits = self.apply_at.is_none() && self.patch_at.is_none();
        match self.runs.take_if(|_| nothing_waits) {
            Some(Config::Given(known)) => Some(known),
            _ => None,
        }
    }

    /// Whether it has a config already, as one the system started does.
    async fn set_up(&self, core: &Caller) -> Result<bool, ApiError> {
        let state = core.call("engine.state", "{}").opened::<EngineStatus>();
        let (state, _) = state.await?;
        let state = state.map_or(EngineState::Created, |status| status.state);
        if state == EngineState::Created {
            let init = core.call("core.init", &self.shared.inputs.init_params());
            init.result::<IgnoredAny>().await?;
        }
        Ok(!matches!(
            state,
            EngineState::Created | EngineState::Initialized
        ))
    }

    /// `had` is what a Core just opened was started with, or ran before.
    async fn apply(&mut self, force: bool, had: Option<Known>) -> Result<(), ApiError> {
        self.apply_at = None;
        let awaiting = mem::take(&mut self.await_apply);
        let applied = self.apply_now(force, had).await;
        for reply in awaiting {
            let _ = reply.send(applied.clone());
        }
        applied
    }

    async fn apply_now(&mut self, force: bool, had: Option<Known>) -> Result<(), ApiError> {
        let force = mem::take(&mut self.apply_forced) || force;
        let core = self.core().inspect_err(|_| self.shared.inputs.changed())?;
        self.shared.shown.edit(|status| {
            status.applying = true;
            status.not_started = None;
        });
        let applying = async {
            match self.apply_to(&core, force, had).await {
                Err(error) if is_another_file(&error) => self.apply_to(&core, true, None).await,
                applied => applied,
            }
        };
        let applied = tokio::select! {
            applied = applying => applied,
            () = core.gone() => Err(session_ended()),
        };
        let failed = applied.as_ref().err().cloned();
        self.shared.shown.edit(|status| {
            status.applying = false;
            if failed.is_some() {
                status.not_started = None;
            }
            status.not_applied = failed;
        });
        applied
    }

    async fn apply_to(
        &mut self,
        core: &Caller,
        force: bool,
        had: Option<Known>,
    ) -> Result<(), ApiError> {
        let shared = self.shared.clone();
        let started = Instant::now();
        if !core.takes_files() {
            self.runs = None;
            return Err(ApiError::conflict(
                "core_outdated",
                "The Core is not the one this app came with. Restart the Core.",
            ));
        }
        lock(&shared.sync).compose_started();
        let (tun, show_tun) = self.tun().await;
        let way = shared.shown.status().way();
        let composed = shared.inputs.compose(tun, shared.sync.clone()).await;
        let mut composed = composed.inspect_err(|_| self.runs = None)?;
        shared.shown.edit(|status| {
            show_tun(status);
            if composed.own.is_some() {
                status.tried.clone_from(&composed.own);
            }
        });
        if let Some(why) = composed.download_failed.take() {
            shared.shown.failed(NoticeKind::DownloadFailed, &why);
        }
        let running = Applied::Profile {
            id: composed.profile,
            summary: composed.summary.take(),
            tailnet: composed.tailnet.clone(),
            own: composed.own.clone(),
        };
        // After a restore the Core is to be given its picks, which `is` does not compare.
        let runs = |known: &Known| known.is(&composed) && !lock(&shared.sync).is_outdated();
        if !force && matches!(&self.runs, Some(Config::Given(known)) if runs(known)) {
            events::warnings(core, &shared).await;
            let beside = core.call("config.patch", &composed.patch_when_unchanged);
            shared.log("config.patch", beside.result().await);
            shared.shown.edit(|status| {
                status.applied = running;
                status.left_out = composed.left_out;
            });
            return Ok(());
        }

        let before = self.runs.take();
        let replayed = matches!(before, Some(Config::Replayed)) && !force;
        let had = had.filter(runs);
        let has = had.is_some() || replayed && self.is_replayed(core, &composed).await;
        if let Some(had) = had {
            composed.stamps = had.stamps;
        }
        let sent = (!has).then(|| self.change(core, "config.apply", &composed.apply_params));
        self.listening.opened(core.clone());
        let answer = match sent {
            Some(sent) => sent
                .result::<ConfigApplyResult>()
                .await
                .map(|it| it.replaced),
            None => Ok(None),
        };
        let ended = match (&answer, &composed.made) {
            (Ok(_), Ok(_)) => Ended::Applied,
            (Ok(_), Err(_)) => Ended::FellBack,
            (Err(error), _) => match error.data {
                ErrorData::Rejected {
                    fell_back: Some(true),
                    ..
                } => Ended::FellBack,
                ErrorData::Rejected { .. } => Ended::Refused,
                _ => Ended::Unknown,
            },
        };
        lock(&shared.sync).apply_ended(composed.profile, ended);
        if let Ok(Some(replaced)) = &answer {
            let runs = composed.profile.filter(|_| ended == Ended::Applied);
            let write = match replaced.label == runs.map(|profile| profile.to_string()) {
                true => Write::Picks,
                false => Write::LastPicks,
            };
            events::save(&shared, |_| vec![write(replaced.clone())]).await;
        }
        shared.reread.notify_one();
        self.took = started.elapsed();

        if matches!(ended, Ended::Refused | Ended::Unknown) {
            match ended {
                Ended::Refused => self.runs = before,
                _ => shared
                    .shown
                    .edit(|status| (status.applied, status.loaded) = (Applied::Unknown, true)),
            }
            return Err(answer.expect_err("a config taken did not fail"));
        }
        // One sent direct for a pause is not what a start without the app is to run.
        let is_direct = way.direct || shared.shown.status().direct;
        if ended == Ended::Applied && !is_direct {
            shared
                .inputs
                .record()
                .inspect(|record| record.keep(&composed));
        }
        if ended == Ended::Applied && !has {
            self.goes(core, way).await;
        }
        events::warnings(core, &shared).await;
        let (applied, left_out, result) = match (answer, composed.made) {
            (Ok(_), Ok(made)) => {
                self.runs = Some(Config::Given(Known {
                    profile: composed.profile,
                    made,
                    stamps: composed.stamps,
                    params: None,
                }));
                (running, composed.left_out, Ok(()))
            }
            (Ok(_), Err(why)) => (Applied::Fallback, LeftOut::default(), Err(fallen_back(why))),
            (Err(error), _) => (Applied::Fallback, LeftOut::default(), Err(error)),
        };
        shared.shown.edit(|status| {
            if applied == Applied::Fallback {
                status.tun.end();
            }
            status.applied = applied;
            status.loaded = true;
            status.left_out = left_out;
            status.applies += 1;
        });
        result
    }

    async fn leave_last_way(&self, core: &Caller) {
        let (method, params) = after_pick(self.shared.inputs.closes_connections());
        let left = core.call(method, &params.to_string()).result().await;
        self.shared.log(method, left);
    }

    /// Connections keep the way they were made on, and a pause elsewhere ends them.
    async fn goes(&self, core: &Caller, way: Way) {
        let last = self.shared.shown.status().went;
        self.shared.shown.edit(|status| status.went = way);
        if last.direct != way.direct && last.turns != way.turns {
            let closed = core.call("connection.close", r#"{"all":true}"#).result();
            self.shared.log("connection.close", closed.await);
        }
    }

    /// The first apply of a Core carries what waited for one.
    pub(super) async fn patch(&mut self) {
        self.patch_at = None;
        let Ok(core) = self.core() else {
            self.runs = None;
            self.shared.inputs.changed();
            return;
        };
        let shared = &self.shared;
        let covered = lock(&shared.sync).patch_started();
        let (tun, show_tun) = self.tun().await;
        let way = shared.shown.status().way();
        let patch = shared.inputs.patch_params(tun).await;
        shared.shown.edit(show_tun);
        match self.change(&core, "config.patch", &patch).result().await {
            Ok(ChangeSeq { seq }) => {
                lock(&shared.sync).patch_ended(covered, seq);
                self.goes(&core, way).await;
            }
            Err(_) if !core.is_attached() => self.runs = None,
            Err(error) => shared.shown.failed(NoticeKind::SettingsFailed, &error),
        }
    }

    fn pick(
        &mut self,
        profile: i64,
        group: String,
        proxy: String,
        (before, reply): (String, Reply),
    ) {
        let same = |picked: &Picked| picked.profile == profile && picked.group == group;
        let last = self.picks.iter().position(same);
        let last = last.and_then(|last| self.picks.remove(last));
        let last = last.map(|last| (last.before, last.replies));
        let (before, mut replies) = last.unwrap_or((before, vec![]));
        replies.push(reply);
        self.picks.push_back(Picked {
            profile,
            group,
            proxy,
            before,
            at: Instant::now() + PICK_AFTER,
            replies,
        });
    }

    async fn send_pick(&mut self) {
        let Some(picked) = self.picks.pop_front() else {
            return;
        };
        let Picked {
            profile,
            group,
            proxy,
            before,
            replies,
            ..
        } = picked;
        let selected = self.select(profile, &group, &proxy).await;
        let shared = &self.shared;
        if selected.is_err() {
            let undone = shared.inputs.undo_pick(profile, &group, &proxy, &before);
            if let Err(error) = undone.await {
                shared
                    .shown
                    .log(&format!("a pick is not put back: {error}"));
            }
        }
        let known = selected.as_ref().ok().and_then(Option::as_ref);
        if self.core().is_err() {
            shared.inputs.collect(shared.sync.clone(), false).await;
        }
        lock(&shared.sync).picks_ended(profile, &group, replies.len());
        // What was picked beside the app meanwhile was left out.
        drop(shared.inputs.collect(shared.sync.clone(), true));
        if let (true, Ok(core)) = (known.is_some_and(|known| known.changed), self.core()) {
            self.leave_last_way(&core).await;
        }
        let done = selected.map(drop);
        for reply in replies {
            let _ = reply.send(done.clone());
        }
    }

    /// None when it is only saved: the next Core has it from its first config.
    async fn select(
        &mut self,
        profile: i64,
        group: &str,
        proxy: &str,
    ) -> Result<Option<ProxySelectResult>, ApiError> {
        let Ok(core) = self.core() else {
            self.runs = None;
            self.shared.inputs.changed();
            return Ok(None);
        };
        if !lock(&self.shared.sync).may_run(profile) {
            return Ok(None);
        }
        let select = json!({"group": group, "proxy": proxy}).to_string();
        match core.call("proxy.select", &select).result().await {
            Ok(selected) => Ok(Some(selected)),
            Err(_) if !core.is_attached() => {
                self.runs = None;
                Ok(None)
            }
            Err(error) => Err(error),
        }
    }

    /// Only another uplink strands the open connections. Losing it does not.
    async fn move_to(&mut self, uplink: Option<String>) {
        let last = self.uplink.replace(uplink.clone());
        let changed = match (last, uplink) {
            (Some(last), Some(uplink)) => last.as_ref() != Some(&uplink),
            _ => false,
        };
        if let Ok(core) = self.core() {
            let params = json!({"interfaceChanged": changed}).to_string();
            let told = core.call("network.update", &params);
            self.shared.log("network.update", told.result().await);
        }
    }
}

/// The Core then runs what it did.
fn is_another_file(error: &ApiError) -> bool {
    match &error.data {
        ErrorData::Conflict { state } => state.as_deref() == Some("profile_changed"),
        ErrorData::NotFound { entity, .. } => entity == "file",
        _ => false,
    }
}

fn fallen_back(mut why: ApiError) -> ApiError {
    if let ErrorData::Rejected { fell_back, .. } = &mut why.data {
        *fell_back = Some(true);
    }
    why
}

pub(crate) async fn gone(core: Option<&Caller>) {
    match core {
        Some(core) => core.gone().await,
        None => pending().await,
    }
}

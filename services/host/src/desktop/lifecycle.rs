use std::collections::VecDeque;
use std::fmt;
use std::future::{pending, Future};
use std::io;
use std::mem;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_ipc::Token;
use futures_util::future::BoxFuture;
use tokio::sync::{mpsc, oneshot, watch};
use tokio::task::{JoinHandle, JoinSet};
use tokio::time::timeout;

use super::authorization::Demand;
use super::launch::{Launch, LaunchError, Lease, NotStarted, Owner};
use super::platform::Platform;
use super::session::{self, Peer};
use crate::relay::{self, CorePort};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Goal {
    /// Before the first start.
    Nothing,
    Running,
    Closed,
}

#[derive(Clone, Copy, Debug)]
struct Intent {
    revision: u64,
    goal: Goal,
    /// The last restart asked for: only a Core started after it will do.
    since: u64,
}

impl Intent {
    fn keeps(self, session: &Session) -> bool {
        self.goal == Goal::Running && session.epoch >= self.since
    }
}

struct Command {
    intent: Intent,
    reply: oneshot::Sender<Settled>,
}

/// The Core there is once nothing later is asked for, which may be none.
pub(crate) type Settled = Result<Option<Session>, Failure>;

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Session {
    pub owner: Owner,
    pub pid: Option<u32>,
    /// The newest revision when its launcher was chosen.
    pub epoch: u64,
    pub demand: Option<Demand>,
}

#[derive(Clone, Debug)]
pub(crate) struct Failure {
    pub code: &'static str,
    pub revision: u64,
    pub owner: Option<Owner>,
    pub pid: Option<u32>,
    pub cause: Option<Arc<Cause>>,
}

#[derive(Debug)]
pub(crate) enum Cause {
    Launch(LaunchError),
    Io(io::Error),
}

impl fmt::Display for Failure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} at revision {}", self.code, self.revision)?;
        if let (Some(owner), Some(pid)) = (self.owner, self.pid) {
            write!(f, ", Core {pid} of {owner:?}")?;
        }
        match self.cause.as_deref() {
            Some(Cause::Launch(error)) => write!(f, ": {error}"),
            Some(Cause::Io(error)) => write!(f, ": {error}"),
            None => Ok(()),
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct Timeouts {
    pub listening: Duration,
    pub connection: Duration,
    pub greeting: Duration,
    pub stop: Duration,
    /// The app ends itself 3 s after it starts to exit, whatever is left.
    pub closing: Duration,
    pub kill: Duration,
}

impl Default for Timeouts {
    fn default() -> Self {
        Timeouts {
            listening: Duration::from_secs(10),
            connection: Duration::from_secs(10),
            greeting: Duration::from_secs(10),
            stop: Duration::from_secs(10),
            closing: Duration::from_millis(1500),
            kill: Duration::from_secs(1),
        }
    }
}

pub(crate) struct Config<P, L> {
    pub platform: Arc<P>,
    pub launch: L,
    pub port: CorePort,
    pub address: String,
    /// The parameters of `core.hello`.
    pub hello: String,
    /// Where the system tells the peer's process id, it must be the Core's.
    pub check_pid: bool,
    pub timeouts: Timeouts,
    /// Asked before each launch.
    pub demand: Box<dyn Fn() -> Option<Demand> + Send + Sync>,
    /// Waited for before a Core that is connected is stopped.
    pub leaving: Box<dyn Fn() -> BoxFuture<'static, ()> + Send + Sync>,
}

/// Brings the one Core to what was last asked for.
pub(crate) struct Lifecycle {
    wanted: watch::Sender<Intent>,
    commands: mpsc::UnboundedSender<Command>,
    session: Arc<Mutex<Option<Session>>>,
    left: Arc<AtomicBool>,
}

impl Lifecycle {
    /// `lost` is sent each running Core that ends without being asked to.
    pub fn start_worker<P: Platform, L: Launch>(
        config: Config<P, L>,
        lost: mpsc::UnboundedSender<Failure>,
    ) -> Self {
        let (wanted, intents) = watch::channel(Intent {
            revision: 0,
            goal: Goal::Nothing,
            since: 0,
        });
        let (commands, given) = mpsc::unbounded_channel();
        let (session, left) = (Arc::default(), Arc::default());
        let worker = Worker {
            config,
            wanted: intents,
            commands: given,
            waiting: VecDeque::new(),
            session: Arc::clone(&session),
            left: Arc::clone(&left),
            lost,
            core: Core::Absent,
        };
        tokio::spawn(worker.work());
        Lifecycle {
            wanted,
            commands,
            session,
            left,
        }
    }

    pub fn revision(&self) -> u64 {
        self.wanted.borrow().revision
    }

    pub fn session(&self) -> Option<Session> {
        lock(&self.session).clone()
    }

    pub fn start(&self) -> impl Future<Output = Settled> + Send + 'static {
        self.submit(Goal::Running, false)
    }

    pub fn restart(&self) -> impl Future<Output = Settled> + Send + 'static {
        self.submit(Goal::Running, true)
    }

    /// Nothing starts after this, and closing again only waits for it. False
    /// where a Core may be left.
    pub fn close(&self) -> impl Future<Output = bool> + Send + 'static {
        let (closed, left) = (self.submit(Goal::Closed, false), self.left.clone());
        async move {
            drop(closed.await);
            !left.load(Ordering::Relaxed)
        }
    }

    /// Takes its place at once, not when the answer is first polled.
    fn submit(&self, goal: Goal, fresh: bool) -> impl Future<Output = Settled> + Send + 'static {
        let (reply, settled) = oneshot::channel();
        let mut code = "lifecycle_closed";
        self.wanted.send_if_modified(|wanted| {
            if wanted.goal == Goal::Closed && goal != Goal::Closed {
                return false;
            }
            code = "lifecycle_broken";
            let revision = wanted.revision + 1;
            *wanted = Intent {
                revision,
                goal,
                since: if fresh { revision } else { wanted.since },
            };
            let intent = *wanted;
            self.commands.send(Command { intent, reply }).is_ok()
        });
        let revision = self.revision();
        async move {
            settled.await.unwrap_or(Err(Failure {
                code,
                revision,
                owner: None,
                pid: None,
                cause: None,
            }))
        }
    }
}

enum Core {
    Absent,
    Live(Live),
    /// Still to be stopped, as its end could not be confirmed. Nothing starts
    /// while it remains.
    Leftover(Box<dyn Lease>),
}

struct Live {
    session: Session,
    lease: Box<dyn Lease>,
    serving: JoinHandle<io::Result<()>>,
}

struct Worker<P, L> {
    config: Config<P, L>,
    wanted: watch::Receiver<Intent>,
    /// Only here, so that every command fails once this ended, however it did.
    commands: mpsc::UnboundedReceiver<Command>,
    waiting: VecDeque<Command>,
    session: Arc<Mutex<Option<Session>>>,
    /// Whether one goes on after a close.
    left: Arc<AtomicBool>,
    lost: mpsc::UnboundedSender<Failure>,
    core: Core,
}

impl<P: Platform, L: Launch> Worker<P, L> {
    async fn work(mut self) {
        loop {
            tokio::select! {
                // A Core that is gone must not answer a start queued behind it.
                biased;
                outcome = ended(&mut self.core) => self.lose(outcome).await,
                given = next(&mut self.commands, &mut self.waiting) => {
                    let intent = *self.wanted.borrow();
                    if given {
                        self.pursue(intent).await;
                    }
                    if !given || intent.goal == Goal::Closed {
                        return;
                    }
                }
            }
        }
    }

    async fn pursue(&mut self, intent: Intent) {
        let done = self.reconcile(intent).await;
        let latest = *self.wanted.borrow();
        match done {
            Ok(()) => {
                if self.satisfies(latest) {
                    self.settle(latest);
                }
            }
            // What a close overtook is settled along with it.
            Err(_) if latest.goal == Goal::Closed && latest.revision != intent.revision => {}
            Err(failure) => {
                for command in self.take(intent.revision) {
                    let _ = command.reply.send(Err(failure.clone()));
                }
            }
        }
    }

    async fn reconcile(&mut self, intent: Intent) -> Result<(), Failure> {
        if matches!(&self.core, Core::Live(live) if intent.keeps(&live.session)) {
            return Ok(());
        }
        self.release(intent.revision).await?;
        if intent.goal != Goal::Running || self.is_closing() {
            return Ok(());
        }
        self.start(intent.revision).await
    }

    fn satisfies(&self, intent: Intent) -> bool {
        match (intent.goal, &self.core) {
            (Goal::Running, Core::Live(live)) => intent.keeps(&live.session),
            (Goal::Running, _) => false,
            (Goal::Nothing | Goal::Closed, core) => matches!(core, Core::Absent),
        }
    }

    fn settle(&mut self, latest: Intent) {
        let session = lock(&self.session).clone();
        for command in self.take(latest.revision) {
            let _ = command.reply.send(Ok(session.clone()));
        }
    }

    fn take(&mut self, revision: u64) -> Vec<Command> {
        while let Ok(command) = self.commands.try_recv() {
            self.waiting.push_back(command);
        }
        let given = |command: &Command| command.intent.revision <= revision;
        let later = self.waiting.partition_point(given);
        self.waiting.drain(..later).collect()
    }

    fn is_closing(&self) -> bool {
        self.wanted.borrow().goal == Goal::Closed
    }

    async fn start(&mut self, revision: u64) -> Result<(), Failure> {
        let epoch = self.wanted.borrow().revision;
        let demand = (self.config.demand)();
        let choosing = self.config.launch.choose(demand);
        let Some(owner) = unless_closing(&mut self.wanted, choosing).await else {
            return Ok(());
        };
        let failed = |cause| Failure {
            code: "start_failed",
            revision,
            owner: None,
            pid: None,
            cause: Some(Arc::new(cause)),
        };
        let io = |error: io::Error| failed(Cause::Io(error));
        let token = session::token();
        let expected = Token::parse(&token).map_err(|error| io(io::Error::other(error)))?;
        let platform = self.config.platform.clone();
        let listening = platform.listen(&self.config.address);
        let listening = timeout(self.config.timeouts.listening, listening);
        let Some(listener) = unless_closing(&mut self.wanted, listening).await else {
            return Ok(());
        };
        let listener = listener.unwrap_or_else(|_| Err(io::ErrorKind::TimedOut.into()));
        let listener = listener.map_err(io)?;
        // The Core dials while the Helper is still answering.
        let mut connecting = JoinSet::new();
        connecting.spawn(session::accept(platform, listener, expected));
        let starting = self.config.launch.start(owner, token.clone());
        let started = unless_closing(&mut self.wanted, starting).await;
        let connected = match &started {
            Some(Ok(lease)) => {
                let connected = connect(&self.config, &mut connecting, lease.pid());
                unless_closing(&mut self.wanted, connected).await
            }
            _ => None,
        };
        // The next Core's listener takes the address this one still holds.
        connecting.shutdown().await;
        let lease = match started {
            Some(Ok(lease)) => lease,
            Some(Err(NotStarted { error, left })) => {
                self.end_leftover(left, revision).await;
                return Err(failed(Cause::Launch(error)));
            }
            None => {
                let left = self.config.launch.undo(owner, token);
                self.end_leftover(left, revision).await;
                return Ok(());
            }
        };
        let (owner, pid) = (lease.owner(), lease.pid());
        let mut live = None;
        let outcome = match connected {
            Some(Ok(greeted)) => {
                let session = Session {
                    owner,
                    pid,
                    epoch,
                    demand,
                };
                if self.wanted.borrow().keeps(&session) {
                    live = Some((session, tokio::spawn(self.config.port.attach(greeted))));
                }
                Ok(())
            }
            Some(Err((code, error))) => Err(Failure {
                code,
                owner: Some(owner),
                pid,
                ..io(error)
            }),
            None => Ok(()),
        };
        if let Some((session, serving)) = live {
            *lock(&self.session) = Some(session.clone());
            self.core = Core::Live(Live {
                session,
                lease,
                serving,
            });
            return Ok(());
        }
        self.core = Core::Leftover(lease);
        self.release(revision).await?;
        outcome
    }

    /// Gives the Core up once its end is confirmed. Until then it stays the
    /// one to be stopped first, unless the app is exiting anyway.
    async fn release(&mut self, revision: u64) -> Result<(), Failure> {
        let (mut lease, serving) = match mem::replace(&mut self.core, Core::Absent) {
            Core::Absent => return Ok(()),
            Core::Leftover(lease) => (lease, None),
            Core::Live(live) => {
                (self.config.leaving)().await;
                (live.lease, Some(live.serving))
            }
        };
        lock(&self.session).take();
        let stopped = self.stop(lease.as_mut()).await;
        // Without its connection the Core ends by itself.
        if let Some(serving) = serving {
            serving.abort();
            let _ = serving.await;
        }
        let (code, cause) = match stopped {
            Ok(true) => return Ok(()),
            Ok(false) => ("process_exit_unconfirmed", None),
            Err(error) => ("stop_failed", Some(Arc::new(Cause::Launch(error)))),
        };
        let failure = Failure {
            code,
            revision,
            owner: Some(lease.owner()),
            pid: lease.pid(),
            cause,
        };
        if self.is_closing() {
            let message = format!("a Core is left running at exit: {failure}");
            self.config.platform.log(&message);
            self.left.store(true, Ordering::Relaxed);
            return Ok(());
        }
        self.core = Core::Leftover(lease);
        Err(failure)
    }

    async fn stop(&mut self, lease: &mut dyn Lease) -> Result<bool, LaunchError> {
        let Timeouts {
            stop,
            closing,
            kill,
            ..
        } = self.config.timeouts;
        let stopping = lease.stop(stop, false);
        if let Some(stopped) = unless_closing(&mut self.wanted, stopping).await {
            return stopped;
        }
        match lease.stop(closing, false).await {
            Ok(true) => Ok(true),
            _ => lease.stop(kill, true).await,
        }
    }

    async fn lose(&mut self, outcome: io::Result<()>) {
        let Core::Live(live) = mem::replace(&mut self.core, Core::Absent) else {
            return;
        };
        lock(&self.session).take();
        let revision = self.wanted.borrow().revision;
        let _ = self.lost.send(Failure {
            code: "unexpected_disconnect",
            revision,
            owner: Some(live.session.owner),
            pid: live.session.pid,
            cause: outcome.err().map(|error| Arc::new(Cause::Io(error))),
        });
        self.end_leftover(Some(live.lease), revision).await;
    }

    /// One whose end is not confirmed is what the next command stops first.
    async fn end_leftover(&mut self, left: Option<Box<dyn Lease>>, revision: u64) {
        let Some(lease) = left else {
            return;
        };
        self.core = Core::Leftover(lease);
        if let Err(failure) = self.release(revision).await {
            self.config
                .platform
                .log(&format!("a Core remains: {failure}"));
        }
    }
}

async fn ended(core: &mut Core) -> io::Result<()> {
    match core {
        Core::Live(live) => match (&mut live.serving).await {
            Ok(outcome) => outcome,
            Err(error) => Err(io::Error::other(error)),
        },
        Core::Absent | Core::Leftover(_) => pending().await,
    }
}

async fn next(
    commands: &mut mpsc::UnboundedReceiver<Command>,
    waiting: &mut VecDeque<Command>,
) -> bool {
    if waiting.is_empty() {
        waiting.extend(commands.recv().await);
    }
    !waiting.is_empty()
}

/// None, with `work` broken off, once the Core is to be closed.
async fn unless_closing<T>(
    wanted: &mut watch::Receiver<Intent>,
    work: impl Future<Output = T>,
) -> Option<T> {
    let closed = async {
        let closed = wanted.wait_for(|intent| intent.goal == Goal::Closed);
        if closed.await.is_err() {
            pending::<()>().await;
        }
    };
    tokio::select! {
        biased;
        () = closed => None,
        done = work => Some(done),
    }
}

type Greeted<P> = relay::Greeted<concord_ipc::FramedChannel<<P as Platform>::Stream>>;

async fn connect<P: Platform, L>(
    config: &Config<P, L>,
    connecting: &mut JoinSet<io::Result<Peer<P>>>,
    pid: Option<u32>,
) -> Result<Greeted<P>, (&'static str, io::Error)> {
    let failed = |error| ("start_failed", error);
    let peer = match timeout(config.timeouts.connection, connecting.join_next()).await {
        Ok(Some(Ok(peer))) => peer.map_err(failed)?,
        Ok(Some(Err(error))) => return Err(failed(io::Error::other(error))),
        Ok(None) | Err(_) => {
            let error = io::Error::new(io::ErrorKind::TimedOut, "no Core connected in time");
            return Err(failed(error));
        }
    };
    if config.check_pid && (pid.is_none() || peer.pid != pid) {
        let error = format!("started Core {pid:?}, connected {:?}", peer.pid);
        return Err(("peer_pid_mismatch", io::Error::other(error)));
    }
    let greeted = relay::greet(peer.channel, &config.hello);
    match timeout(config.timeouts.greeting, greeted).await {
        Ok(greeted) => greeted.map_err(failed),
        Err(_) => {
            let error = io::Error::new(io::ErrorKind::TimedOut, "the Core did not greet in time");
            Err(failed(error))
        }
    }
}

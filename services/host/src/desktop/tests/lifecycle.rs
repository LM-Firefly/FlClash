use std::fs;
use std::io;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_ipc::{initiate, FramedChannel, Token};
use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter};
use futures_util::future::{ready, FutureExt};
use tokio::sync::{mpsc, watch, Notify};
use tokio::task::AbortHandle;
use tokio::time::{timeout, Instant};

use super::{quiet, shared, Fake};
use crate::desktop::authorization::{Demand, Tun};
use crate::desktop::launch::Owner;
use crate::desktop::launch::{Boxed, Launch, LaunchError, Lease, NotStarted};
use crate::desktop::lifecycle::{Config, Failure, Lifecycle, Timeouts};
use crate::relay::Relay;
use crate::run::tests::core::Script;

/// How the Cores of a test behave.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(super) enum Manner {
    #[default]
    Proper,
    /// Its launcher is never chosen.
    Unchosen,
    /// Choosing its launcher panics.
    Buggy,
    /// Never dials.
    Silent,
    /// Dials with another token first.
    Impostor,
    /// Proves itself and never answers `core.hello`.
    Mute,
    /// Connects as another process.
    Stranger,
    /// Cannot be started.
    Missing,
    /// Runs, but its start fails.
    Unanswered,
    Single,
    /// Cannot be started the first time.
    Late,
    /// Does not end when asked, only when forced.
    Stubborn,
    /// Does not end at all.
    Immortal,
}

pub(super) struct Cores {
    pub platform: Arc<Fake>,
    pub script: Script,
    pub manner: Mutex<Manner>,
    pub started: AtomicUsize,
    pub running: AtomicUsize,
    demands: Mutex<Vec<Option<Demand>>>,
    stops: Mutex<Vec<(u32, bool)>>,
    pub crash: Notify,
    /// What a Core that is told to end writes last.
    pub leaves: Mutex<Option<PathBuf>>,
    /// A launch waits while this is held.
    pub held: watch::Sender<bool>,
}

pub(super) struct Launcher(pub Arc<Cores>);

struct Running {
    cores: Arc<Cores>,
    owner: Owner,
    pid: u32,
    manner: Manner,
    serving: Option<AbortHandle>,
}

impl Launch for Launcher {
    fn choose(&mut self, demand: Option<Demand>) -> Boxed<'_, Owner> {
        lock(&self.0.demands).push(demand);
        let manner = *lock(&self.0.manner);
        let owner = match demand {
            Some(Demand::Granted(_)) => Owner::Helper,
            Some(Demand::Unasked) | None => Owner::Direct,
        };
        Box::pin(async move {
            match manner {
                Manner::Unchosen => std::future::pending().await,
                Manner::Buggy => panic!("a bug"),
                _ => owner,
            }
        })
    }

    fn start(
        &mut self,
        owner: Owner,
        token: String,
    ) -> Boxed<'_, Result<Box<dyn Lease>, NotStarted>> {
        let cores = self.0.clone();
        Box::pin(async move {
            let _ = cores.held.subscribe().wait_for(|held| !held).await;
            let manner = *lock(&cores.manner);
            let pid = cores.started.fetch_add(1, Ordering::Relaxed) as u32 + 1;
            let missing = match manner {
                Manner::Missing => true,
                Manner::Single => pid > 1,
                Manner::Late => pid == 1,
                _ => false,
            };
            let failed = |left| {
                let error = LaunchError::Spawn {
                    message: "no such file".into(),
                    os_error: Some(2),
                };
                NotStarted { error, left }
            };
            if missing {
                return Err(failed(None));
            }
            cores.running.fetch_add(1, Ordering::Relaxed);
            let serving = tokio::spawn(be_core(cores.clone(), pid, manner, token));
            let running = Box::new(Running {
                cores,
                owner,
                pid,
                manner,
                serving: Some(serving.abort_handle()),
            });
            match manner {
                Manner::Unanswered => Err(failed(Some(running))),
                _ => Ok(running as Box<dyn Lease>),
            }
        })
    }

    fn undo(&self, owner: Owner, _: String) -> Option<Box<dyn Lease>> {
        (owner == Owner::Helper).then(|| {
            Box::new(Running {
                cores: self.0.clone(),
                owner,
                pid: 0,
                manner: Manner::Proper,
                serving: None,
            }) as Box<dyn Lease>
        })
    }
}

async fn be_core(cores: Arc<Cores>, pid: u32, manner: Manner, token: String) -> io::Result<()> {
    if manner == Manner::Silent {
        return std::future::pending().await;
    }
    if manner == Manner::Impostor {
        let mut stream = cores.platform.dial(pid).expect("something listens");
        let token = Token::parse(&"0".repeat(32)).unwrap();
        assert!(initiate(&mut stream, &token).await.is_err());
    }
    let shown = if manner == Manner::Stranger {
        pid + 100
    } else {
        pid
    };
    let mut stream = cores.platform.dial(shown).expect("something listens");
    initiate(&mut stream, &Token::parse(&token).unwrap())
        .await
        .unwrap();
    let (mut reader, mut writer) = FramedChannel::new(stream).split();
    let (outbox, mut answers) = mpsc::unbounded_channel();
    cores.script.attach(outbox);
    loop {
        tokio::select! {
            incoming = reader.recv() => match incoming? {
                Some(Incoming::Message(_)) if manner == Manner::Mute => {}
                Some(Incoming::Message(call)) => cores.script.take(&call),
                _ => return Ok(()),
            },
            Some(answer) = answers.recv() => drop(writer.send(answer).await),
            () = cores.crash.notified() => return Ok(()),
        }
    }
}

impl Lease for Running {
    fn owner(&self) -> Owner {
        self.owner
    }

    fn pid(&self) -> Option<u32> {
        Some(self.pid)
    }

    fn stop(&mut self, within: Duration, force: bool) -> Boxed<'_, Result<bool, LaunchError>> {
        Box::pin(async move {
            lock(&self.cores.stops).push((self.pid, force));
            if let Some(path) = &*lock(&self.cores.leaves) {
                fs::write(path, "").unwrap();
            }
            let ends = match *lock(&self.cores.manner) {
                Manner::Stubborn => force,
                Manner::Immortal => false,
                _ => self.manner != Manner::Immortal || force,
            };
            if !ends {
                tokio::time::sleep(within).await;
                return Ok(false);
            }
            if let Some(serving) = self.serving.take() {
                serving.abort();
                self.cores.running.fetch_sub(1, Ordering::Relaxed);
            }
            Ok(true)
        })
    }
}

struct Bench {
    cores: Arc<Cores>,
    lifecycle: Lifecycle,
    lost: mpsc::UnboundedReceiver<Failure>,
}

pub(super) fn cores(platform: Arc<Fake>, manner: Manner) -> Arc<Cores> {
    shared(Cores {
        platform,
        script: Script::default(),
        manner: Mutex::new(manner),
        started: AtomicUsize::new(0),
        running: AtomicUsize::new(0),
        demands: Mutex::default(),
        stops: Mutex::default(),
        crash: Notify::new(),
        leaves: Mutex::default(),
        held: watch::Sender::new(false),
    })
}

fn bench(manner: Manner) -> Bench {
    bench_wanting(manner, Demand::Unasked)
}

fn bench_wanting(manner: Manner, demand: Demand) -> Bench {
    let platform = shared(Fake::default());
    let cores = cores(platform.clone(), manner);
    let (losses, lost) = mpsc::unbounded_channel();
    let config = Config {
        platform,
        launch: Launcher(cores.clone()),
        port: Relay::open().1,
        address: "core".into(),
        hello: "{}".into(),
        check_pid: true,
        timeouts: Timeouts::default(),
        demand: Box::new(move || Some(demand)),
        leaving: Box::new(|| ready(()).boxed()),
    };
    Bench {
        cores,
        lifecycle: Lifecycle::start_worker(config, losses),
        lost,
    }
}

impl Cores {
    pub fn behave(&self, manner: Manner) {
        *lock(&self.manner) = manner;
    }
}

impl Bench {
    fn behave(&self, manner: Manner) {
        self.cores.behave(manner);
    }

    fn started(&self) -> usize {
        self.cores.started.load(Ordering::Relaxed)
    }

    fn running(&self) -> usize {
        self.cores.running.load(Ordering::Relaxed)
    }

    fn stops(&self) -> Vec<(u32, bool)> {
        lock(&self.cores.stops).clone()
    }

    fn pid(&self) -> Option<u32> {
        self.lifecycle.session()?.pid
    }
}

#[tokio::test(start_paused = true)]
async fn a_start_keeps_the_core_that_runs() {
    let bench = bench(Manner::Proper);
    let first = bench.lifecycle.start().await.unwrap();
    assert_eq!(first, bench.lifecycle.session());
    let again = bench.lifecycle.start().await.unwrap();
    assert_eq!(again, first);
    assert_eq!((bench.started(), bench.running()), (1, 1));
    assert_eq!(first.unwrap().demand, Some(Demand::Unasked));
}

#[tokio::test(start_paused = true)]
async fn restarts_at_once_share_one_new_core() {
    let bench = bench(Manner::Proper);
    bench.lifecycle.start().await.unwrap();
    let (one, two) = (bench.lifecycle.restart(), bench.lifecycle.restart());
    let (one, two) = (one.await.unwrap(), two.await.unwrap());
    assert_eq!(one, two);
    assert_eq!(
        (bench.pid(), bench.started(), bench.running()),
        (Some(2), 2, 1)
    );
}

#[tokio::test(start_paused = true)]
async fn a_restart_during_a_launch_waits_for_a_core_launched_after_it() {
    for started_after in [false, true] {
        let bench = bench(Manner::Proper);
        bench.cores.held.send_replace(true);
        let start = bench.lifecycle.start();
        quiet().await;
        let restart = bench.lifecycle.restart();
        let again = started_after.then(|| bench.lifecycle.start());
        bench.cores.held.send_replace(false);
        let session = restart.await.unwrap().unwrap();
        assert_eq!(start.await.unwrap(), Some(session.clone()));
        let epoch = 2 + u64::from(started_after);
        assert_eq!((session.pid, session.epoch), (Some(2), epoch));
        if let Some(again) = again {
            assert_eq!(again.await.unwrap(), Some(session));
        }
        assert_eq!((bench.stops(), bench.running()), (vec![(1, false)], 1));
    }
}

#[tokio::test(start_paused = true)]
async fn a_lifecycle_that_broke_fails_every_command() {
    let bench = bench(Manner::Buggy);
    let (start, restart) = (bench.lifecycle.start(), bench.lifecycle.restart());
    let commands = async { [start.await, restart.await, bench.lifecycle.start().await] };
    let failed = timeout(Duration::from_secs(1), commands).await.unwrap();
    for command in failed {
        assert_eq!(command.unwrap_err().code, "lifecycle_broken");
    }
    timeout(Duration::from_secs(1), bench.lifecycle.close())
        .await
        .unwrap();
}

#[tokio::test(start_paused = true)]
async fn a_core_that_does_not_come_up_fails_the_start_and_is_ended() {
    for (manner, code, within) in [
        (Manner::Silent, "start_failed", 10),
        (Manner::Mute, "start_failed", 10),
        (Manner::Stranger, "peer_pid_mismatch", 0),
        (Manner::Missing, "start_failed", 0),
        (Manner::Unanswered, "start_failed", 0),
    ] {
        let bench = bench(manner);
        let began = Instant::now();
        let failure = bench.lifecycle.start().await.unwrap_err();
        assert_eq!(failure.code, code, "{manner:?}: {failure}");
        assert_eq!(began.elapsed().as_secs(), within, "{manner:?}");
        assert_eq!((bench.running(), bench.pid()), (0, None), "{manner:?}");
        bench.behave(Manner::Proper);
        bench.lifecycle.start().await.unwrap();
        assert_eq!((bench.started(), bench.running()), (2, 1), "{manner:?}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_peer_without_the_token_does_not_take_the_cores_place() {
    let bench = bench(Manner::Impostor);
    bench.lifecycle.start().await.unwrap();
    assert_eq!(bench.pid(), Some(1));
    assert_eq!(lock(&bench.cores.platform.logged).len(), 1);
}

#[tokio::test(start_paused = true)]
async fn a_launch_slower_than_the_connection_may_be_still_connects() {
    let bench = bench(Manner::Proper);
    bench.cores.held.send_replace(true);
    let start = bench.lifecycle.start();
    tokio::time::sleep(Duration::from_secs(30)).await;
    bench.cores.held.send_replace(false);
    assert!(start.await.is_ok());
}

#[tokio::test(start_paused = true)]
async fn nothing_starts_before_the_last_core_is_known_to_have_ended() {
    let bench = bench(Manner::Proper);
    bench.lifecycle.start().await.unwrap();
    bench.behave(Manner::Immortal);
    for _ in 0..2 {
        let failure = bench.lifecycle.restart().await.unwrap_err();
        assert_eq!(
            (failure.code, failure.pid),
            ("process_exit_unconfirmed", Some(1))
        );
        assert_eq!((bench.started(), bench.pid()), (1, None));
    }
    bench.behave(Manner::Proper);
    bench.lifecycle.start().await.unwrap();
    assert_eq!((bench.pid(), bench.running()), (Some(2), 1));
}

#[tokio::test(start_paused = true)]
async fn a_core_left_by_a_failed_start_is_ended_before_the_next() {
    let bench = bench(Manner::Unanswered);
    bench.cores.held.send_replace(true);
    let start = bench.lifecycle.start();
    quiet().await;
    bench.cores.held.send_replace(false);
    quiet().await;
    assert_eq!(start.await.unwrap_err().code, "start_failed");
    assert_eq!((bench.stops(), bench.running()), (vec![(1, false)], 0));

    let start = bench.lifecycle.start();
    bench.cores.held.send_replace(true);
    quiet().await;
    bench.cores.held.send_replace(false);
    start.await.unwrap_err();
    bench.behave(Manner::Proper);
    bench.lifecycle.start().await.unwrap();
    assert_eq!((bench.started(), bench.running()), (3, 1));
}

#[tokio::test(start_paused = true)]
async fn a_core_that_is_lost_is_told_once_and_ended_before_the_next_start() {
    let mut bench = bench(Manner::Proper);
    bench.lifecycle.start().await.unwrap();
    bench.cores.crash.notify_waiters();
    let failure = bench.lost.recv().await.unwrap();
    let start = bench.lifecycle.start();
    assert!(start.await.unwrap().is_some());
    assert_eq!(
        (failure.code, failure.pid),
        ("unexpected_disconnect", Some(1))
    );
    quiet().await;
    assert!(bench.lost.try_recv().is_err());
    assert_eq!((bench.pid(), bench.running()), (Some(2), 1));

    bench.lifecycle.restart().await.unwrap();
    bench.lifecycle.close().await;
    assert!(
        bench.lost.recv().await.is_none(),
        "an end that was asked for is no loss"
    );
}

#[tokio::test(start_paused = true)]
async fn a_close_overtakes_a_start_wherever_it_is() {
    for (manner, listens) in [
        (Manner::Proper, true),
        (Manner::Silent, true),
        (Manner::Mute, true),
        (Manner::Unchosen, true),
        (Manner::Silent, false),
    ] {
        let bench = bench(manner);
        if !listens {
            lock(&bench.cores.platform.deaf).push_back(io::ErrorKind::WouldBlock);
        }
        let start = bench.lifecycle.start();
        quiet().await;
        let closed = timeout(Duration::from_secs(1), bench.lifecycle.close()).await;
        assert!(closed.is_ok(), "{manner:?}");
        let started = start.await.unwrap().is_some();
        assert_eq!(started, manner == Manner::Proper, "{manner:?}");
        assert_eq!((bench.running(), bench.pid()), (0, None), "{manner:?}");
        assert_eq!(
            bench.lifecycle.start().await.unwrap_err().code,
            "lifecycle_closed"
        );
        timeout(Duration::from_secs(1), bench.lifecycle.close())
            .await
            .unwrap();
    }
    let bench = bench(Manner::Proper);
    let (start, close) = (bench.lifecycle.start(), bench.lifecycle.close());
    close.await;
    assert_eq!(start.await.unwrap(), None);
    assert_eq!(bench.started(), 0);
}

#[tokio::test(start_paused = true)]
async fn a_close_forces_a_core_that_does_not_end_and_leaves_one_that_cannot() {
    for (manner, left) in [(Manner::Stubborn, 0), (Manner::Immortal, 1)] {
        let bench = bench(Manner::Proper);
        bench.lifecycle.start().await.unwrap();
        bench.behave(manner);
        let began = Instant::now();
        bench.lifecycle.close().await;
        assert!(began.elapsed() <= Duration::from_millis(2500), "{manner:?}");
        assert_eq!(bench.stops(), [(1, false), (1, true)]);
        assert_eq!(bench.running(), left, "{manner:?}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_close_cuts_short_what_had_begun_before_it() {
    let grant = Tun::default().allow().unwrap();
    let launching = bench_wanting(Manner::Proper, Demand::Granted(grant));
    launching.cores.held.send_replace(true);
    let stopping = bench(Manner::Proper);
    stopping.lifecycle.start().await.unwrap();
    stopping.behave(Manner::Immortal);
    for (bench, stops) in [
        (launching, vec![(0, false)]),
        (stopping, vec![(1, false), (1, false), (1, true)]),
    ] {
        let restart = bench.lifecycle.restart();
        quiet().await;
        let began = Instant::now();
        let closed = timeout(Duration::from_secs(5), bench.lifecycle.close()).await;
        assert!(closed.is_ok(), "{stops:?}");
        assert!(began.elapsed() <= Duration::from_millis(2500), "{stops:?}");
        assert_eq!(bench.stops(), stops);
        drop(restart);
    }
}

#[tokio::test(start_paused = true)]
async fn the_next_core_is_listened_for_once_the_last_ones_listener_is_gone() {
    for manner in [Manner::Missing, Manner::Unanswered, Manner::Silent] {
        let bench = bench(manner);
        bench.cores.held.send_replace(true);
        let start = bench.lifecycle.start();
        quiet().await;
        let restart = bench.lifecycle.restart();
        bench.cores.held.send_replace(false);
        assert!(start.await.is_err() && restart.await.is_err(), "{manner:?}");
        let crowded = lock(&bench.cores.platform.crowded).clone();
        assert_eq!(crowded, [false, false], "{manner:?}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_listener_that_fails_once_does_not_stay_failed() {
    for error in [io::ErrorKind::AddrInUse, io::ErrorKind::WouldBlock] {
        let bench = bench(Manner::Proper);
        lock(&bench.cores.platform.deaf).push_back(error);
        let failure = bench.lifecycle.start().await.unwrap_err();
        assert_eq!(failure.code, "start_failed");
        assert_eq!(bench.started(), 0);
        bench.lifecycle.start().await.unwrap();
    }
}

#[tokio::test(start_paused = true)]
async fn commands_that_cannot_be_done_fail_each_at_its_own_revision() {
    let bench = bench(Manner::Proper);
    bench.cores.held.send_replace(true);
    let start = bench.lifecycle.start();
    quiet().await;
    let restart = bench.lifecycle.restart();
    bench.behave(Manner::Immortal);
    bench.cores.held.send_replace(false);
    for (command, revision) in [(start.await, 1), (restart.await, 2)] {
        let failure = command.unwrap_err();
        assert_eq!(failure.code, "process_exit_unconfirmed");
        assert_eq!(failure.revision, revision);
    }
    assert_eq!((bench.stops().len(), bench.started()), (2, 1));
}

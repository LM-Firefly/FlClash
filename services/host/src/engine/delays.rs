//! The delay tests that wait or run, one of a node and address at a time.

use std::collections::BTreeMap;
use std::mem;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_message::Encoded;
use concord_proto::ApiError;
use futures_util::future::{join_all, BoxFuture, FutureExt, Shared};
use futures_util::stream::BoxStream;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value as Json};
use tokio::sync::{watch, Semaphore};
use tokio::time::timeout;

use super::control::Engine;
use super::feed::Feed;
#[cfg(test)]
use crate::api::StreamSpec;
use crate::api::{commands, Stream};
use crate::relay::Caller;
use crate::settings::Settings;

/// Each holds one of the 200 requests the Core admits at once.
const AT_ONCE: usize = 32;
/// The Core keeps the timeout it is given, so this one is for a Core that hangs.
const ANSWERED_WITHIN: Duration = Duration::from_secs(30);

type Delay = Option<i32>;

type Answer<T> = Result<T, ApiError>;

type Done = Shared<BoxFuture<'static, ()>>;

type Open = watch::Receiver<()>;

type Shown = Option<(Settings, String)>;

commands! {
    "delays.test": Tests => () = Engine::test_delays;
}

#[cfg(test)]
pub(crate) fn streams() -> Vec<StreamSpec> {
    vec![CHANGES.spec()]
}

pub(super) const CHANGES: Stream<Vec<Change>, Change> = Stream::new("delays.watch");

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(super) struct Tests {
    pub batches: Vec<Batch>,
    /// False for a node the user taps, which waits for no other.
    pub queued: bool,
}

#[derive(Deserialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "DelayTestBatch")
)]
pub(super) struct Batch {
    pub url: String,
    pub proxies: Vec<String>,
}

#[derive(Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Target {
    url: String,
    proxy: String,
}

struct Test {
    is_running: bool,
    done: Done,
}

pub(crate) struct Delays {
    window: Mutex<Window>,
    free: Semaphore,
    /// Changes when all that were asked for together have ended.
    rounds: watch::Sender<()>,
}

/// Those asked of one Core for one profile.
#[derive(Default)]
struct Window {
    session: Option<u64>,
    tests: BTreeMap<Target, Test>,
    /// Replaced to stop them.
    open: watch::Sender<()>,
    changes: Feed,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "DelayTestChange")
)]
#[serde(tag = "state", rename_all = "lowercase")]
pub(super) enum Change<'a> {
    Queued {
        url: &'a str,
        proxies: Vec<&'a str>,
    },
    Running {
        url: &'a str,
        proxy: &'a str,
    },
    /// Without a delay the last one still holds.
    Done {
        url: &'a str,
        proxy: &'a str,
        delay: Delay,
    },
    Cleared,
    /// All that were asked for together have ended.
    Settled,
}

impl Default for Delays {
    fn default() -> Self {
        Delays {
            window: Mutex::default(),
            free: Semaphore::new(AT_ONCE),
            rounds: watch::Sender::default(),
        }
    }
}

impl Delays {
    pub fn watch(&self) -> Answer<(Vec<u8>, BoxStream<'static, Encoded>)> {
        let mut window = lock(&self.window);
        let tests = window.tests.iter().map(|(target, test)| {
            let Target { url, proxy } = target;
            match test.is_running {
                true => Change::Running { url, proxy },
                false => Change::Queued {
                    url,
                    proxies: vec![proxy],
                },
            }
        });
        let snapshot = CHANGES.snapshot(&tests.collect());
        Ok((snapshot, window.changes.open()))
    }

    #[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
    pub fn rounds(&self) -> watch::Receiver<()> {
        self.rounds.subscribe()
    }

    fn running(&self, open: &Open, target: &Target) {
        let window = &mut *lock(&self.window);
        let test = window.tests.get_mut(target);
        if let Some(test) = test.filter(|_| is_open(open)) {
            test.is_running = true;
            let Target { url, proxy } = target;
            window
                .changes
                .tell(&CHANGES, &Change::Running { url, proxy });
        }
    }

    fn done(&self, open: &Open, target: &Target, delay: Delay) {
        let window = &mut *lock(&self.window);
        if is_open(open) {
            window.tests.remove(target);
            let Target { url, proxy } = target;
            window
                .changes
                .tell(&CHANGES, &Change::Done { url, proxy, delay });
        }
    }

    fn lost(&self, open: &Open) {
        let window = &mut *lock(&self.window);
        if is_open(open) {
            window.clear();
        }
    }
}

/// Under the lock of the window, which another may have replaced.
fn is_open(open: &Open) -> bool {
    open.has_changed().is_ok()
}

impl Window {
    fn clear(&mut self) {
        self.open = watch::Sender::default();
        if !self.tests.is_empty() {
            self.tests.clear();
            self.changes.tell(&CHANGES, &Change::Cleared);
        }
    }
}

struct Asked {
    core: Caller,
    open: Open,
    queued: bool,
    timeout: Json,
}

#[derive(Deserialize)]
struct Measured {
    value: i32,
}

impl Engine {
    pub(super) async fn test_delays(self: Arc<Self>, tests: Tests) -> Answer<()> {
        let queued = tests.queued;
        if let Some(core) = self.sources.relay.caller() {
            join_all(self.enlist(&core, tests)).await;
        }
        if queued {
            lock(&self.delays.window)
                .changes
                .tell(&CHANGES, &Change::Settled);
            self.delays.rounds.send_replace(());
        }
        Ok(())
    }

    fn enlist(self: &Arc<Self>, core: &Caller, tests: Tests) -> Vec<Done> {
        let settings = self.sources.settings.borrow().clone();
        let timeout = settings.map(|(settings, _)| settings.app()["delayTestTimeout"].clone());
        let window = &mut *lock(&self.delays.window);
        if window.session != Some(core.session()) {
            window.clear();
            window.session = Some(core.session());
        }
        let asked = |window: &Window| Asked {
            core: core.clone(),
            open: window.open.subscribe(),
            queued: tests.queued,
            timeout: timeout.clone().unwrap_or_default(),
        };
        let enlist = |Batch { url, proxies }: Batch| {
            let mut added = vec![];
            let mut found = vec![];
            for proxy in proxies {
                let target = Target {
                    url: url.clone(),
                    proxy,
                };
                if let Some(test) = window.tests.get(&target) {
                    found.push(test.done.clone());
                    continue;
                }
                let test = self.spawn(self.clone().measure(target.clone(), asked(window)));
                let done = test.map(drop).boxed().shared();
                found.push(done.clone());
                added.push(target.proxy.clone());
                let is_running = false;
                window.tests.insert(target, Test { is_running, done });
            }
            if !added.is_empty() {
                let proxies = added.iter().map(String::as_str).collect();
                window
                    .changes
                    .tell(&CHANGES, &Change::Queued { url: &url, proxies });
            }
            found
        };
        tests.batches.into_iter().flat_map(enlist).collect()
    }

    async fn measure(self: Arc<Self>, target: Target, asked: Asked) {
        let mut open = asked.open.clone();
        let measuring = async {
            let _turn = match asked.queued {
                true => Some(self.delays.free.acquire().await),
                false => None,
            };
            self.delays.running(&asked.open, &target);
            let Target { url, proxy } = &target;
            let params = json!({"proxy": proxy, "url": url, "timeout": asked.timeout});
            let answer = asked.core.call("delay.test", &params.to_string());
            let why = match timeout(ANSWERED_WITHIN, answer.result::<Measured>()).await {
                Ok(Ok(measured)) => return Some(measured.value),
                Ok(Err(error)) => error.to_string(),
                Err(late) => late.to_string(),
            };
            (self.sources.log)(&format!("the delay test of {proxy} failed: {why}"));
            None
        };
        let delay = tokio::select! {
            biased;
            _ = open.changed() => return,
            () = asked.core.gone() => return self.delays.lost(&asked.open),
            delay = measuring => delay,
        };
        self.delays.done(&asked.open, &target, delay);
    }

    pub(super) async fn forget_other_profiles(self: Arc<Self>) {
        let mut settings = self.sources.settings.subscribe();
        let current = |shown: &Shown| shown.as_ref()?.0.current_profile();
        let Ok(mut last) = settings
            .wait_for(Option::is_some)
            .await
            .map(|shown| current(&shown))
        else {
            return;
        };
        while settings.changed().await.is_ok() {
            let now = current(&settings.borrow_and_update());
            if mem::replace(&mut last, now) != now {
                lock(&self.delays.window).clear();
                self.seen.gathering().ask_and_wait().await;
                self.records().clear();
                if self.has_own_records() {
                    self.seen.clear();
                }
            }
        }
    }
}

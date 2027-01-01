use std::sync::{Condvar, Mutex, PoisonError};
use std::time::{Duration, Instant};

use concord_common::sync::lock;

const WITHIN: Duration = Duration::from_secs(3);
/// sing-box's `FatalStopTimeout`, which bounds its reset of the proxy too.
pub(crate) const PROXY_WITHIN: Duration = Duration::from_secs(10);

#[derive(Default)]
pub(crate) struct Exit {
    progress: Mutex<Progress>,
    changed: Condvar,
}

#[derive(Default)]
struct Progress {
    since: Option<Instant>,
    proxy_cleared: bool,
    closed: bool,
}

impl Exit {
    /// True for the first, and for each where there may be `others`.
    pub fn begins(&self, others: bool) -> bool {
        let mut progress = lock(&self.progress);
        let begins = others || progress.since.is_none();
        if begins {
            *progress = Progress {
                since: Some(Instant::now()),
                ..Progress::default()
            };
        }
        begins
    }

    pub fn spent(&self) -> Option<Duration> {
        lock(&self.progress).since.map(|since| since.elapsed())
    }

    pub fn proxy_cleared(&self) {
        lock(&self.progress).proxy_cleared = true;
        self.changed.notify_all();
    }

    pub fn closed(&self) {
        lock(&self.progress).closed = true;
        self.changed.notify_all();
    }

    /// False when the proxy was not cleared in time.
    pub fn wait(&self) -> bool {
        let mut progress = lock(&self.progress);
        loop {
            let within = match (progress.proxy_cleared, progress.closed) {
                (true, true) => return true,
                (true, false) => WITHIN,
                (false, _) => PROXY_WITHIN,
            };
            let spent = progress.since.map_or(within, |since| since.elapsed());
            if spent >= within {
                return progress.proxy_cleared;
            }
            let woken = self.changed.wait_timeout(progress, within - spent);
            progress = woken.unwrap_or_else(PoisonError::into_inner).0;
        }
    }
}

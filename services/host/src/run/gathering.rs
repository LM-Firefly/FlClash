use std::future::Future;
use std::sync::Arc;

use tokio::sync::watch;
use tokio::time::{sleep, Duration, Instant};

use super::events::due;

pub(crate) const SEEN_MS: u32 = 1000;
/// The Core sends sooner than this once its queue of connections is half full.
pub(crate) const UNSEEN_MS: u32 = 60_000;
/// The Core does not say when it holds nothing.
const ARRIVES_WITHIN: Duration = Duration::from_millis(100);

#[derive(Default)]
pub(crate) struct Gathering(watch::Sender<Asks>);

#[derive(Clone, Copy, Default)]
struct Asks {
    viewers: usize,
    count: u64,
}

impl Asks {
    fn is_seen(&self) -> bool {
        self.viewers > 0
    }
}

pub(crate) struct Viewing(Arc<Gathering>);

impl Drop for Viewing {
    fn drop(&mut self) {
        self.0 .0.send_modify(|asks| asks.viewers -= 1);
    }
}

impl Gathering {
    pub fn view(self: &Arc<Self>) -> Viewing {
        self.0.send_modify(|asks| {
            asks.viewers += 1;
            asks.count += 1;
        });
        Viewing(self.clone())
    }

    pub fn ask(&self) {
        self.0.send_modify(|asks| asks.count += 1);
    }

    /// To be waited for before the Core is stopped or the records are cleared. Whoever looks is
    /// a second behind at most, and is not kept waiting for it.
    pub fn ask_and_wait(&self) -> impl Future<Output = ()> + Send + 'static {
        let is_seen = self.0.borrow().is_seen();
        let waits = !is_seen && self.0.receiver_count() > 0;
        self.ask();
        async move {
            if waits {
                sleep(ARRIVES_WITHIN).await;
            }
        }
    }

    pub fn follow(&self) -> Turns {
        let mut asks = self.0.subscribe();
        let now = *asks.borrow_and_update();
        Turns {
            asks,
            count: now.count,
            due: now.is_seen().then(Instant::now),
        }
    }
}

pub(crate) struct Turns {
    asks: watch::Receiver<Asks>,
    count: u64,
    due: Option<Instant>,
}

impl Turns {
    pub fn took(&mut self) {
        let is_seen = self.asks.borrow().is_seen();
        let next = Duration::from_millis(SEEN_MS.into());
        self.due = is_seen.then(|| Instant::now() + next);
    }

    pub async fn next(&mut self) {
        loop {
            tokio::select! {
                () = due(self.due) => break,
                Ok(()) = self.asks.changed() => {
                    let now = *self.asks.borrow_and_update();
                    if !now.is_seen() {
                        self.due = None;
                    }
                    if now.count != self.count {
                        self.count = now.count;
                        break;
                    }
                }
            }
        }
        self.due = None;
    }
}

use std::future::Future;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::types::UsageBatch;
use concord_proto::ApiError;
use serde::de::IgnoredAny;
use serde_json::json;
use tokio::sync::{mpsc, oneshot, watch};
use tokio::time::{timeout, Instant};

use super::events::due;
use super::status::{now, Shown};
use super::Inputs;
use crate::relay::{Caller, Relay};

const EVERY: Duration = Duration::from_secs(60);
const SLOT_MILLIS: u64 = 15 * 60_000;
const AFTER_SLOT_MILLIS: u64 = 1_000;
const LAST_WITHIN: Duration = Duration::from_secs(1);

enum Ask {
    Take,
    Record(bool),
    Last(oneshot::Sender<()>),
}

/// Takes what a Core of this app has counted, which it keeps in memory
/// only and gives again until a batch is acknowledged.
#[derive(Clone)]
pub(crate) struct Collector(mpsc::UnboundedSender<Ask>);

pub(crate) struct Asked(mpsc::UnboundedReceiver<Ask>, Pace);

pub(crate) struct Pace {
    pub ready: watch::Receiver<bool>,
    pub screen: watch::Receiver<bool>,
    /// The Core may have counted for an earlier host, which was asked to forget it.
    pub core_stays: bool,
}

struct Taking<I> {
    inputs: Arc<I>,
    relay: Relay,
    shown: Arc<Shown>,
    pace: Pace,
    /// The first take starts its recording.
    core: Option<Caller>,
    /// As last told, which the settings may not show yet.
    records: Option<bool>,
    due: Option<Instant>,
    /// The recording was turned off, and the Core may not know.
    owes_stop: bool,
}

impl Default for Pace {
    fn default() -> Self {
        let always = || watch::channel(true).1;
        Pace {
            ready: always(),
            screen: always(),
            core_stays: false,
        }
    }
}

impl Pace {
    fn next(&self) -> Option<Duration> {
        let wait = match *self.screen.borrow() {
            true => EVERY,
            false => until_after_slot(now()),
        };
        self.ready.borrow().then_some(wait)
    }
}

pub(super) fn until_after_slot(now: u64) -> Duration {
    Duration::from_millis(SLOT_MILLIS - (now - AFTER_SLOT_MILLIS) % SLOT_MILLIS)
}

impl Collector {
    pub fn open(pace: Pace) -> (Self, Asked) {
        let (asks, asked) = mpsc::unbounded_channel();
        (Collector(asks), Asked(asked, pace))
    }

    pub fn take(&self) {
        let _ = self.0.send(Ask::Take);
    }

    pub fn record(&self, on: bool) {
        let _ = self.0.send(Ask::Record(on));
    }

    /// To be waited for before the Core is stopped. Late, it is only not waited
    /// for: what is being stored still is.
    pub fn last(&self) -> impl Future<Output = ()> + Send + 'static {
        let (reply, taken) = oneshot::channel();
        let _ = self.0.send(Ask::Last(reply));
        async move { drop(timeout(LAST_WITHIN, taken).await) }
    }
}

impl Asked {
    pub async fn work<I: Inputs>(mut self, inputs: Arc<I>, relay: Relay, shown: Arc<Shown>) {
        let mut connected = shown.connected();
        // The Core may be there already, which would be no change.
        connected.mark_changed();
        let mut taking = Taking {
            inputs,
            relay,
            shown,
            core: None,
            records: None,
            due: None,
            owes_stop: self.1.core_stays,
            pace: self.1,
        };
        loop {
            tokio::select! {
                biased;
                Ok(()) = connected.changed() => {
                    let session = *connected.borrow_and_update();
                    taking.connected(session).await;
                }
                Ok(()) = taking.pace.ready.changed() => {
                    taking.collect().await;
                    if taking.due.is_none() {
                        taking.collect().await;
                    }
                }
                Ok(()) = taking.pace.screen.changed() => taking.collect().await,
                ask = self.0.recv() => match ask {
                    None => return,
                    Some(Ask::Take) => taking.collect().await,
                    Some(Ask::Record(on)) => taking.record(on).await,
                    Some(Ask::Last(reply)) => {
                        taking.last().await;
                        let _ = reply.send(());
                    }
                },
                () = due(taking.due) => {
                    taking.inputs.gathering().ask();
                    taking.collect().await;
                }
            }
        }
    }
}

impl<I: Inputs> Taking<I> {
    async fn connected(&mut self, session: Option<u64>) {
        let Some(session) = session else {
            return;
        };
        let core = self.relay.caller();
        self.core = core.filter(|core| core.session() == session);
        self.owes_stop &= self.pace.core_stays;
        self.collect().await;
    }

    fn records(&self) -> bool {
        self.records.unwrap_or_else(|| self.inputs.records_usage())
    }

    async fn last(&mut self) {
        if self.records() {
            self.take_twice().await;
        }
    }

    async fn collect(&mut self) {
        self.due = None;
        let Some(core) = self.core() else {
            return;
        };
        let records = self.records();
        if self.deliver_stop(&core).await && records {
            self.take(&core).await;
        }
        let next = self.pace.next().filter(|_| records);
        self.due = next.map(|next| Instant::now() + next);
    }

    async fn record(&mut self, on: bool) {
        self.records = Some(on);
        if on {
            return self.collect().await;
        }
        self.due = None;
        self.take_twice().await;
        if let Some(core) = self.core() {
            self.owes_stop = true;
            self.deliver_stop(&core).await;
        }
    }

    /// The first may only answer a batch left over from before.
    async fn take_twice(&mut self) {
        for _ in 0..2 {
            let Some(core) = self.core() else {
                return;
            };
            if !self.take(&core).await {
                return;
            }
        }
    }

    fn core(&self) -> Option<Caller> {
        self.core.clone().filter(Caller::is_attached)
    }

    /// One answer holds only a part of what the Core has, and a connection that
    /// moves never lets it be empty.
    async fn take(&self, core: &Caller) -> bool {
        let taken = async {
            let batch = core.call("usage.take", "{}").result::<UsageBatch>().await?;
            let id = batch.id;
            if id != 0 {
                self.inputs.store_usage(batch).await?;
                let ack = json!({ "id": id }).to_string();
                let ack = core.call("usage.ack", &ack);
                ack.result::<IgnoredAny>().await?;
            }
            Ok(())
        };
        self.is_done(core, taken.await)
    }

    async fn deliver_stop(&mut self, core: &Caller) -> bool {
        if self.owes_stop {
            let stopped = core.call("usage.stop", "{}").result::<IgnoredAny>().await;
            self.owes_stop = !self.is_done(core, stopped.map(drop));
        }
        !self.owes_stop
    }

    fn is_done(&self, core: &Caller, done: Result<(), ApiError>) -> bool {
        if let Some(error) = done.as_ref().err().filter(|_| core.is_attached()) {
            self.shown.log(&format!("usage is not collected: {error}"));
        }
        done.is_ok()
    }
}

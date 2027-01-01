use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde_json::json;
use tokio::sync::watch;
use tokio::task::JoinHandle;
use tokio::time::sleep;

use super::core::{attach, Answer, Script};
use super::{quiet, Settings};
use crate::relay::{CorePort, Relay};
use crate::run::collector::{until_after_slot, Collector, Pace};
use crate::run::status::{CoreState, Shown};
use crate::topics::Topics;
use crate::worker::Work;

const MINUTE: Duration = Duration::from_secs(60);

/// A Core that was there before, as in an Android app.
struct Phone {
    core: Arc<Script>,
    port: CorePort,
    serving: JoinHandle<()>,
    inputs: Arc<Settings>,
    shown: Arc<Shown>,
    screen: watch::Sender<bool>,
    collector: Collector,
    _work: Work,
}

async fn phone(records: bool) -> Phone {
    phone_importing(records, Duration::ZERO).await
}

async fn phone_importing(records: bool, import: Duration) -> Phone {
    let (relay, mut port) = Relay::open();
    let settings = Settings {
        records_usage: records.into(),
        ..Settings::default()
    };
    let (inputs, core) = (Arc::new(settings), Arc::<Script>::default());
    let shown = Arc::new(Shown::new(
        Arc::<Topics>::default(),
        Box::new(|_| ()),
        Box::new(|_, _| String::new()),
    ));
    let screen = watch::Sender::new(true);
    let pace = Pace {
        ready: shown.ready(),
        screen: screen.subscribe(),
        core_stays: true,
    };
    let (collector, asked) = Collector::open(pace);
    let work = asked.work(inputs.clone(), relay, shown.clone());
    let work = async move {
        sleep(import).await;
        work.await;
    };
    Phone {
        serving: attach(&mut port, &core).await,
        _work: Work::start(work),
        core,
        port,
        inputs,
        shown,
        screen,
        collector,
    }
}

impl Phone {
    fn gives(&self, id: u64) {
        let batch = Answer::Result(json!({"id": id, "entries": []}));
        self.core.next("usage.take", batch);
    }

    async fn connects(&self, session: u64) {
        self.shown.edit(|status| {
            status.core = CoreState::Connected;
            status.session = session;
        });
        quiet().await;
    }

    async fn runs(&self, ready: bool) {
        self.shown.edit(|status| status.ready = ready);
        quiet().await;
    }

    async fn shines(&self, on: bool) {
        self.screen.send_replace(on);
        quiet().await;
    }

    fn asked(&self) -> Vec<String> {
        let mut seen = self.core.seen();
        seen.retain(|call| call.starts_with("usage."));
        seen
    }

    fn stored(&self) -> Vec<u64> {
        std::mem::take(&mut *lock(&self.inputs.stored))
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_stays_forgets_what_it_counted_for_an_earlier_host() {
    let mut phone = phone(true).await;
    let busy = Answer::Error(ApiError::internal("busy"));
    phone.core.next("usage.stop", busy);
    phone.connects(1).await;
    assert_eq!(phone.asked(), ["usage.stop"]);
    phone.collector.take();
    quiet().await;
    assert_eq!(phone.asked(), ["usage.stop", "usage.take"]);

    phone.core.end();
    (&mut phone.serving).await.unwrap();
    phone.serving = attach(&mut phone.port, &phone.core).await;
    phone.gives(5);
    phone.connects(2).await;
    assert_eq!(phone.asked(), ["usage.take", r#"usage.ack {"id":5}"#]);
    assert_eq!(phone.stored(), [5]);
}

#[tokio::test(start_paused = true)]
async fn a_core_that_connects_during_the_import_is_taken_from_after_it() {
    let phone = phone_importing(true, MINUTE).await;
    phone.connects(1).await;
    phone.gives(5);
    phone.runs(true).await;
    assert!(phone.asked().is_empty(), "the import goes first");
    sleep(MINUTE).await;
    assert_eq!(phone.asked()[..2], ["usage.stop", "usage.take"]);
    assert_eq!(phone.stored(), [5]);
}

#[tokio::test(start_paused = true)]
async fn a_run_is_taken_from_each_minute_while_the_screen_is_on() {
    let phone = phone(true).await;
    phone.connects(1).await;
    phone.asked();
    sleep(5 * MINUTE).await;
    assert!(phone.asked().is_empty(), "nothing runs");

    phone.gives(1);
    phone.runs(true).await;
    assert_eq!(phone.stored(), [1]);
    phone.asked();
    sleep(3 * MINUTE).await;
    assert_eq!(phone.asked(), ["usage.take"; 3]);

    phone.gives(2);
    phone.shines(false).await;
    assert_eq!(phone.stored(), [2]);
    phone.asked();
    sleep(16 * MINUTE).await;
    assert!(!phone.asked().is_empty());
    let quarter = 1_772_366_400_000;
    let waits = [0, 1, 2, 60].map(|second| until_after_slot(quarter + second * 1000).as_secs());
    assert_eq!(waits, [1, 900, 899, 841]);

    phone.gives(3);
    phone.shines(true).await;
    assert_eq!(phone.stored(), [3]);

    phone.gives(4);
    phone.gives(5);
    phone.runs(false).await;
    assert_eq!(phone.stored(), [4, 5]);
    phone.asked();
    sleep(20 * MINUTE).await;
    assert!(phone.asked().is_empty());
}

#[tokio::test(start_paused = true)]
async fn a_run_counts_nothing_while_the_recording_is_off() {
    let phone = phone(false).await;
    phone.connects(1).await;
    phone.runs(true).await;
    phone.shines(false).await;
    sleep(20 * MINUTE).await;
    assert_eq!(phone.asked(), ["usage.stop"]);

    phone.inputs.records_usage.store(true, Ordering::Relaxed);
    phone.collector.record(true);
    quiet().await;
    assert_eq!(phone.asked(), ["usage.take"]);
}

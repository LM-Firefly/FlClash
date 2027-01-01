use std::sync::atomic::Ordering;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use futures_util::future::join;
use serde_json::json;
use tokio::time::{sleep, Instant};

use super::run::{bench, hosted, Bench};
use super::{helper, quiet, Fake};
use crate::run::tests::core::{until, Answer};
use crate::run::tests::Settings;
use crate::tests::host::App;

fn batch(id: u64) -> Answer {
    Answer::Result(json!({"id": id, "entries": []}))
}

/// A Core that runs, and counts since it was connected to.
async fn recording(first: Answer) -> Bench {
    let settings = Settings {
        records_usage: true.into(),
        ..Settings::default()
    };
    let bench = bench(Fake::default(), settings);
    bench.cores.script.next("usage.take", first);
    bench.desktop.start();
    quiet().await;
    bench
}

impl Bench {
    fn asked(&self) -> Vec<String> {
        let mut seen = self.cores.script.seen();
        seen.retain(|call| call.starts_with("usage."));
        seen
    }

    fn stored(&self) -> Vec<u64> {
        lock(&self.inputs.stored).clone()
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_is_taken_from_as_it_connects_and_each_minute() {
    let bench = recording(batch(3)).await;
    assert_eq!(bench.asked(), ["usage.take", r#"usage.ack {"id":3}"#]);
    assert_eq!(bench.stored(), [3]);
    sleep(Duration::from_secs(58)).await;
    assert!(bench.asked().is_empty());
    sleep(Duration::from_secs(3)).await;
    assert_eq!(bench.asked(), ["usage.take"]);
}

#[tokio::test(start_paused = true)]
async fn a_batch_that_is_not_stored_stays_with_the_core() {
    let bench = recording(batch(0)).await;
    bench.asked();
    bench.inputs.fails.store(true, Ordering::Relaxed);
    bench.cores.script.next("usage.take", batch(3));
    bench.desktop.collector().take();
    quiet().await;
    assert_eq!(bench.asked(), ["usage.take"]);

    bench.inputs.fails.store(false, Ordering::Relaxed);
    bench.cores.script.next("usage.take", batch(3));
    bench.desktop.collector().take();
    quiet().await;
    assert_eq!(bench.asked(), ["usage.take", r#"usage.ack {"id":3}"#]);
    assert_eq!(bench.stored(), [3]);
}

#[tokio::test(start_paused = true)]
async fn a_core_gives_what_it_counted_before_it_is_stopped() {
    let bench = recording(batch(0)).await;
    bench.cores.script.next("usage.take", batch(4));
    bench.cores.script.next("usage.take", batch(5));
    bench.desktop.restart().await.unwrap();
    assert_eq!(bench.stored(), [4, 5]);
}

#[tokio::test(start_paused = true)]
async fn a_stop_waits_a_second_at_most_and_loses_nothing_taken() {
    let bench = recording(batch(0)).await;
    bench.cores.script.next("usage.take", Answer::Withheld);
    let asked = Instant::now();
    bench.desktop.restart().await.unwrap();
    assert!(asked.elapsed() < Duration::from_millis(1100));

    let bench = recording(batch(0)).await;
    bench.cores.script.next("usage.take", batch(4));
    bench.inputs.storing.send_replace(true);
    let asked = Instant::now();
    bench.desktop.restart().await.unwrap();
    assert!(asked.elapsed() < Duration::from_millis(1100));
    assert!(bench.stored().is_empty());
    bench.inputs.storing.send_replace(false);
    quiet().await;
    assert_eq!(bench.stored(), [4]);
}

#[tokio::test(start_paused = true)]
async fn a_core_has_time_to_send_the_records_before_it_is_stopped() {
    let bench = recording(batch(0)).await;
    let mut turns = bench.inputs.gathering.follow();
    let asked = async {
        turns.next().await;
        sleep(Duration::from_millis(90)).await;
        bench.cores.started.load(Ordering::Relaxed)
    };
    let (restarted, started) = join(bench.desktop.restart(), asked).await;
    restarted.unwrap();
    assert_eq!(started, 1);
    assert_eq!(bench.cores.started.load(Ordering::Relaxed), 2);
}

#[tokio::test(start_paused = true)]
async fn turning_the_recording_off_keeps_what_was_counted_and_stops_it() {
    let bench = recording(batch(0)).await;
    bench.asked();
    let refused = || Answer::Error(ApiError::internal("busy"));
    bench.cores.script.next("usage.take", batch(6));
    bench.cores.script.next("usage.take", batch(7));
    bench.cores.script.next("usage.stop", refused());
    let record = |on| {
        bench.inputs.records_usage.store(on, Ordering::Relaxed);
        bench.desktop.collector().record(on);
    };
    record(false);
    quiet().await;
    let off = [
        "usage.take",
        r#"usage.ack {"id":6}"#,
        "usage.take",
        r#"usage.ack {"id":7}"#,
        "usage.stop",
    ];
    assert_eq!(bench.asked(), off);
    assert_eq!(bench.stored(), [6, 7]);

    record(true);
    quiet().await;
    assert_eq!(bench.asked(), ["usage.stop", "usage.take"]);
    record(false);
    quiet().await;
    bench.asked();
    sleep(Duration::from_secs(300)).await;
    assert!(bench.asked().is_empty());
}

/// As when a restored backup turns it on: the settings are shown only after.
#[tokio::test(start_paused = true)]
async fn turning_the_recording_on_does_not_wait_for_the_settings_to_be_shown() {
    let bench = bench(Fake::default(), Settings::default());
    bench.desktop.start();
    quiet().await;
    assert!(bench.asked().is_empty());

    bench.desktop.collector().record(true);
    quiet().await;
    assert_eq!(bench.asked(), ["usage.take"]);
}

#[tokio::test]
async fn an_app_sees_what_was_used_until_it_erases_it() {
    let base = helper::bench(Fake::default());
    let (home, host, cores) = hosted(&base);
    let entry = json!({
        "slot": 1_772_366_400_000_i64, "app": "browser", "domain": "example.com",
        "host": "a.example.com", "node": "HK", "direct": false, "up": 3, "down": 4,
    });
    let counted = json!({"id": 1, "entries": [entry]});
    cores.script.next("usage.take", Answer::Result(counted));
    let mut app = App::greeted(&host).await;
    app.result("run.begin", json!({})).await;
    until(|| cores.script.count("usage.ack") > 0).await;
    let recorded = app.result("usage.recorded", json!({})).await;
    assert_eq!(recorded, true);
    let opened = app.result("state.watch", json!({"credit": 0})).await;
    assert_eq!(opened["snapshot"]["topics"]["usage"], 1);

    let off = json!({"set": {"/appSettingProps/trafficStatistics": false}});
    app.result("settings.edit", off).await;
    until(|| cores.script.count("usage.stop") > 0).await;

    assert!(home.path().join("usage.sqlite").exists());
    app.result("state.erase", json!({})).await;
    assert!(!home.path().join("usage.sqlite").exists());
}

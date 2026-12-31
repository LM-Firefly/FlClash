use concord_proto::ErrorData;
use serde_json::{json, Value as Json};

use super::core::Answer;
use super::{bench, quiet, Settings};

#[tokio::test(start_paused = true)]
async fn a_caller_never_reaches_the_next_core() {
    let mut bench = bench(Settings::default());
    let first = bench.attach().await;
    first
        .call("core.stats", "{}")
        .result::<Json>()
        .await
        .unwrap();
    let second = bench.attach().await;
    let error = first.call("core.stats", "{}").result::<Json>().await;
    assert!(matches!(
        error.unwrap_err().data,
        ErrorData::Unavailable { .. }
    ));
    assert!(!first.is_attached() && second.is_attached());
    second
        .call("core.stats", "{}")
        .result::<Json>()
        .await
        .unwrap();
    assert_eq!(bench.core.seen(), ["core.stats", "core.stats"]);
}

#[tokio::test(start_paused = true)]
async fn an_answer_nobody_waits_for_is_cancelled() {
    let mut bench = bench(Settings::default());
    let core = bench.attach().await;
    bench.core.next("core.stats", Answer::Withheld);
    let waiting = core.call("core.stats", "{}");
    quiet().await;
    assert_eq!(bench.core.count("$/cancel"), 0);
    drop(waiting);
    quiet().await;
    assert_eq!(bench.core.count("$/cancel"), 1);

    bench.core.next("core.stats", Answer::Withheld);
    let late = core.call("core.stats", "{}").result::<Json>().await;
    assert!(matches!(late.unwrap_err().data, ErrorData::Timeout { .. }));
    quiet().await;
    assert_eq!(bench.core.count("$/cancel"), 2);
}

#[tokio::test(start_paused = true)]
async fn a_stream_is_never_short_of_credit() {
    let mut bench = bench(Settings::default());
    let core = bench.attach().await;
    let opened = core.call("events.watch", "{}").opened::<Json>().await;
    let (_, mut events) = opened.unwrap();
    for number in 0..6 {
        bench.core.event("events.watch", json!(number));
        assert_eq!(events.next::<u64>().await, Some(vec![number]));
    }
    bench.core.event("events.watch", json!("unknown"));
    assert_eq!(events.next::<u64>().await, Some(vec![]));
    quiet().await;
    assert_eq!(bench.core.count("$/credit"), 7);
    bench.core.resync("events.watch");
    assert_eq!(events.next::<u64>().await, None);
}

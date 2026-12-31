use std::ops::Range;

use concord_message::Encoded;
use futures_util::StreamExt;
use serde_json::{json, Value as Json};
use tokio::time::{pause, sleep, timeout, Duration};

use super::control::{app_with, App};
use super::sources::rows;
use crate::run::tests::core::{until, Answer};

const SOON: Duration = Duration::from_secs(5);
const AT_ONCE: usize = 32;

fn round(nodes: Range<usize>, queued: bool) -> Json {
    let proxies: Vec<_> = nodes.map(|number| number.to_string()).collect();
    json!({"batches": [{"url": "u", "proxies": proxies}], "queued": queued})
}

/// One whose Core answers no more than what is left over.
async fn held(answers: usize) -> App {
    let app = app_with(&rows(), true, || {}).await;
    for _ in 0..answers {
        app.core.next("delay.test", Answer::Withheld);
    }
    app
}

impl App {
    async fn tested(&self, count: usize) {
        until(|| self.core.count("delay.test") == count).await;
        sleep(Duration::from_millis(50)).await;
        assert_eq!(self.core.count("delay.test"), count);
    }
}

#[tokio::test]
async fn a_round_waits_its_turn_and_a_tap_does_not() {
    let app = held(AT_ONCE).await;
    let first = tokio::spawn(app.ask("delays.test", round(0..40, true)));
    app.tested(AT_ONCE).await;
    let again = tokio::spawn(app.ask("delays.test", round(0..40, true)));
    app.tested(AT_ONCE).await;
    app.core
        .release("delay.test", Answer::Result(json!({"value": 7})));
    app.tested(40).await;
    app.call("delays.test", round(90..91, false)).await.unwrap();
    let asked = app.core.seen().into_iter().filter_map(|call| {
        let mut asked: Json = serde_json::from_str(call.strip_prefix("delay.test ")?).unwrap();
        Some(asked["proxy"].take())
    });
    let in_order = (0..40).chain([90]).map(|number| json!(number.to_string()));
    assert_eq!(asked.collect::<Vec<_>>(), in_order.collect::<Vec<_>>());
    assert!(!first.is_finished() && !again.is_finished());
}

#[tokio::test]
async fn nothing_waits_for_a_core_that_is_gone_or_for_another_profile() {
    for is_gone in [true, false] {
        let app = held(AT_ONCE).await;
        let (snapshot, mut changes) = app.engine.open("delays.watch").unwrap();
        assert_eq!(snapshot.unwrap(), b"[]");
        let round = tokio::spawn(app.ask("delays.test", round(0..40, true)));
        app.tested(AT_ONCE).await;
        if is_gone {
            app.core.end();
        } else {
            app.edit("/currentProfileId", json!(1)).await;
        }
        timeout(SOON, round)
            .await
            .expect("it ends")
            .unwrap()
            .unwrap();
        let told = async {
            let mut told = vec![];
            while !told.contains(&json!("settled")) {
                if let Some(Encoded::Event { data, .. }) = changes.next().await {
                    let mut change: Json = serde_json::from_slice(&data).unwrap();
                    told.push(change["state"].take());
                }
            }
            told
        };
        let told = timeout(SOON, told).await.expect("it is told");
        assert_eq!(told[told.len() - 2..], ["cleared", "settled"]);
        assert_eq!(app.core.count("delay.test"), AT_ONCE);
    }
}

#[tokio::test]
async fn a_core_that_never_answers_holds_no_round_up() {
    let app = held(1).await;
    let round = tokio::spawn(app.ask("delays.test", round(0..2, true)));
    app.tested(2).await;
    pause();
    timeout(Duration::from_secs(40), round)
        .await
        .expect("it ends")
        .unwrap()
        .unwrap();
}

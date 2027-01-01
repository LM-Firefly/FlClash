use std::fs;
use std::sync::mpsc;

use concord_message::Encoded;
use concord_proto::ApiError;
use futures_util::StreamExt;
use serde::Deserialize;
use serde_json::value::to_raw_value;
use serde_json::{json, Value as Json};
use tokio::time::{timeout, Duration};

use super::control::app_on;
use super::sources::rows;
use crate::engine::records::{
    Delta, Line, Listed, Records, Row, BEHIND, CLOSED_KEPT, LINES_KEPT, QUERIES_KEPT,
};
use crate::run::gathering::SEEN_MS;
use crate::run::tests::core::{until, Answer};

const SOON: Duration = Duration::from_secs(5);

#[derive(Deserialize)]
struct Shared {
    limits: Json,
    cases: Vec<Case>,
}

#[derive(Deserialize)]
struct Case {
    name: String,
    core: Vec<Step>,
    changes: Vec<Json>,
    snapshot: Json,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Step {
    Session(()),
    Listed(Listed),
    Changed { change: Delta, dropped: u64 },
    Queries { entries: Vec<Row>, dropped: u64 },
    Lines(Vec<Row>),
    Own(Line),
    Gone(()),
    Profile(()),
}

fn shared() -> Shared {
    serde_json::from_str(include_str!("../../../tests/records.json")).unwrap()
}

/// With when each closed left out.
fn snapshot(records: &Records) -> Json {
    let mut snapshot: Json = serde_json::from_slice(&records.watch().unwrap().0).unwrap();
    for closed in snapshot["closed"].as_array_mut().unwrap() {
        closed["closedAt"] = json!(0);
    }
    snapshot
}

fn happen(records: &Records, step: Step) {
    match step {
        Step::Session(()) => records.start_over(),
        Step::Listed(listed) => records.listed(listed),
        Step::Changed { change, dropped } => records.changed(&change, dropped),
        Step::Queries { entries, dropped } => records.queries(entries, dropped),
        Step::Lines(entries) => records.lines(entries, false),
        Step::Own(line) => records.add(&line),
        Step::Gone(()) => records.end(),
        Step::Profile(()) => records.clear(),
    }
}

#[tokio::test]
async fn what_is_told_and_what_is_kept_are_what_the_app_shows() {
    for case in shared().cases {
        let records = Records::default();
        let (_, mut told) = records.watch().unwrap();
        for step in case.core {
            happen(&records, step);
        }
        for change in case.changes {
            let Some(Encoded::Event { data, .. }) = told.next().await else {
                panic!("{}: no {change}", case.name);
            };
            let data: Json = serde_json::from_slice(&data).unwrap();
            assert_eq!(data, change, "{}", case.name);
        }
        assert_eq!(snapshot(&records), case.snapshot, "{}", case.name);
    }
}

#[test]
fn the_app_keeps_as_many() {
    let limits = json!({
        "closed": CLOSED_KEPT,
        "queries": QUERIES_KEPT,
        "lines": LINES_KEPT,
        "gatheredMs": SEEN_MS,
    });
    assert_eq!(shared().limits, limits);
    let records = Records::default();
    let every = CLOSED_KEPT + 1;
    let ids = 0..every;
    let opened: Vec<_> = ids.clone().map(|id| json!({"id": id})).collect();
    let change = json!({"opened": opened, "closed": ids.collect::<Vec<_>>()}).to_string();
    records.changed(&serde_json::from_str(&change).unwrap(), 0);
    let rows = |count| vec![to_raw_value(&json!({"id": 1})).unwrap(); count];
    records.queries(rows(QUERIES_KEPT + 1), 0);
    records.lines(rows(LINES_KEPT + 1), false);
    let kept = snapshot(&records);
    for (rows, limit) in [
        ("closed", CLOSED_KEPT),
        ("queries", QUERIES_KEPT),
        ("lines", LINES_KEPT),
    ] {
        assert_eq!(kept[rows].as_array().unwrap().len(), limit, "{rows}");
    }
    assert_eq!(kept["closed"][0]["info"]["id"], 1);
    assert_eq!(kept["connectionCount"], every);
}

#[tokio::test]
async fn a_client_too_far_behind_is_given_everything_again() {
    let records = Records::default();
    let (_, told) = records.watch().unwrap();
    for _ in 0..=BEHIND {
        records.say("a line");
    }
    let told = told.collect::<Vec<_>>().await;
    assert_eq!(told.len(), BEHIND + 1);
    assert!(matches!(told.last(), Some(Encoded::Resync)));
}

#[tokio::test]
async fn the_core_is_read_without_a_client_and_the_log_as_the_setting_says() {
    let app = app_on("linux", &rows(), true, || {}).await;
    until(|| app.core.count("connection.watch") == 1 && app.core.count("dns.watch") == 1).await;
    assert_eq!(app.core.count("log.watch"), 0);
    app.edit("/appSettingProps/openLogs", json!(true)).await;
    until(|| app.core.count("log.watch") == 1).await;
    app.core.event(
        "log.watch",
        json!({"level": "info", "time": 1, "text": "core"}),
    );
    app.core.event("dns.watch", json!({"id": 1}));
    let changes = vec![json!({"opened": [{"id": 1}]}), json!({})];
    app.core.events_after(2, "connection.watch", changes);
    app.core.end();
    let records = app.engine.records();
    let kept = async {
        loop {
            let kept = snapshot(records);
            if kept["closed"].as_array().unwrap().len() == 1 {
                return kept;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    };
    let kept = timeout(SOON, kept).await.expect("it is closed");
    assert_eq!(kept["connectionCount"], 3);
    assert_eq!(kept["queries"], json!([{"id": 1}]));
    let lines = kept["lines"].as_array().unwrap();
    assert!(lines.iter().any(|line| line["text"] == "core"));

    app.edit("/currentProfileId", json!(1)).await;
    until(|| snapshot(records)["connectionCount"] == 0).await;
}

#[tokio::test]
async fn the_core_holds_the_records_back_until_a_client_or_another_profile_asks() {
    let app = app_on("linux", &rows(), true, || {}).await;
    let seen = app.core.seen_to("dns.watch").await;
    let watch = seen.iter().find(|call| call.starts_with("dns.watch"));
    assert!(watch.unwrap().contains(r#""maxBatchMs":60000"#), "{seen:?}");
    let settle = async || {
        tokio::time::sleep(Duration::from_millis(50)).await;
        app.core.seen();
    };
    settle().await;
    let client = app.engine.records().watch().unwrap();
    until(|| app.core.count("$/credit") > 0).await;
    drop(client);
    settle().await;
    app.edit("/currentProfileId", json!(1)).await;
    until(|| app.core.count("$/credit") > 0).await;
}

fn texts(records: &Records) -> Vec<String> {
    let kept = snapshot(records);
    let lines = kept["lines"].as_array().unwrap().iter();
    lines
        .map(|line| line["text"].as_str().unwrap().into())
        .collect()
}

#[tokio::test]
async fn lines_from_before_the_settings_are_read_stay() {
    let (open, opening) = mpsc::channel::<()>();
    let app = app_on("linux", &rows(), true, move || opening.recv().unwrap()).await;
    until(|| app.core.count("dns.watch") == 1).await;
    app.engine.records().say("early");
    let config = json!({"currentProfileId": 1}).to_string();
    let settings = json!({"flutter.config": config, "flutter.version": 1}).to_string();
    fs::write(app.base.app.home.path().join("settings.json"), settings).unwrap();
    open.send(()).unwrap();
    app.edit("/appSettingProps/openLogs", json!(true)).await;
    until(|| app.core.count("log.watch") == 1).await;
    let lines = texts(app.engine.records());
    assert_eq!(app.setting("/currentProfileId"), 1);
    assert!(lines.contains(&"[APP] early".into()), "{lines:?}");
}

#[tokio::test]
async fn a_watch_refused_over_and_over_is_logged_once() {
    let app = app_on("linux", &rows(), true, || {}).await;
    until(|| app.core.count("dns.watch") == 1).await;
    for _ in 0..2 {
        let refused = ApiError::internal("not now");
        app.core.next("dns.watch", Answer::Error(refused));
    }
    app.core.resync("dns.watch");
    until(|| app.core.count("dns.watch") == 4).await;
    let lines = texts(app.engine.records());
    let of_dns = lines.iter().filter(|line| line.contains("dns.watch"));
    assert_eq!(of_dns.count(), 1, "{lines:?}");
}

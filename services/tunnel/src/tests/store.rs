use std::fs;

use serde_json::Value;

use crate::rules::{Kind, Network};
use crate::store::{Failure, Pause, Reason, Run, Store};

fn run(epoch: u64) -> Run {
    Run {
        epoch,
        request: None,
        token: "t".into(),
        started_at: 1,
        network: "r".into(),
        on_demand: None,
        mcp_fault: None,
    }
}

#[test]
fn a_run_its_process_never_ended_is_killed_once_and_epochs_only_rise() {
    let shared = tempfile::tempdir().unwrap();
    let path = shared.path().join("tunnel/run.json");
    fs::create_dir(path.parent().unwrap()).unwrap();
    fs::write(&path, r#"{"run":"#).unwrap();

    let mut store = Store::new(shared.path());
    assert_eq!(store.open(500).unwrap(), 500);
    store.up(run(500)).unwrap();
    for now in [20, 30] {
        assert_eq!(Store::new(shared.path()).open(now).unwrap(), 501);
    }

    let mut store = Store::new(shared.path());
    store.open(40).unwrap();
    let text = fs::read_to_string(&path).unwrap();
    let killed =
        r#"{"run":null,"ends":[{"epoch":500,"reason":"lost","code":"killed"}],"failure":null}"#;
    assert_eq!(text, killed);

    for epoch in 501..=520 {
        store.end(epoch, Reason::Stopped, None).unwrap();
    }
    let record: serde_json::Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
    assert_eq!(record["ends"].as_array().unwrap().len(), 16);
    assert_eq!(record["ends"][15]["epoch"], 520);
}

#[test]
fn a_request_is_taken_once_and_never_as_a_path() {
    let shared = tempfile::tempdir().unwrap();
    let next = shared.path().join("tunnel/next");
    fs::create_dir(next.parent().unwrap()).unwrap();
    let store = Store::new(shared.path());
    let id = "0123456789abcdef0123456789abcdef";

    fs::write(&next, id).unwrap();
    assert_eq!(store.take_request().unwrap().as_deref(), Some(id));
    assert_eq!(store.take_request().unwrap(), None);
    assert_eq!(store.take_start(id).unwrap_err().code, "input");
    let start = shared.path().join(format!("tunnel/start-{id}.json"));
    fs::write(start, r#"{"apply":"#).unwrap();
    assert_eq!(store.take_start(id).unwrap_err().code, "input");
    let record = shared.path().join("tunnel/run.json");
    fs::create_dir(&record).unwrap();
    assert_eq!(
        Store::new(shared.path()).open(1).unwrap_err().code,
        "internal"
    );
    fs::remove_dir(&record).unwrap();

    let failure = |request: &str| crate::store::Failure {
        request: Some(request.into()),
        code: "x".into(),
        message: "y".into(),
    };
    let record = || -> serde_json::Value {
        serde_json::from_slice(&fs::read(shared.path().join("tunnel/run.json")).unwrap()).unwrap()
    };
    let mut kept = Store::new(shared.path());
    kept.open(1).unwrap();
    kept.end(1, Reason::Stopped, None).unwrap();
    kept.fail(failure(id)).unwrap();
    assert_eq!(record()["ends"].as_array().unwrap().len(), 1);
    assert_eq!(record()["failure"]["request"], id);
    kept.up(run(2)).unwrap();
    assert_eq!(record()["failure"], serde_json::Value::Null);

    fs::write(&next, "../../home/accepted").unwrap();
    assert_eq!(store.take_request().unwrap_err().code, "input");
}

/// Dart's `snapshot_test` and the `tunnel_watch.test` of HarmonyOS read the sample.
#[test]
fn a_record_is_written_as_the_app_reads_it() {
    let shared = tempfile::tempdir().unwrap();
    let mut store = Store::new(shared.path());
    store.end(1, Reason::Stopped, None).unwrap();
    store.end(2, Reason::Lost, Some("tun")).unwrap();
    let on_demand = Pause {
        paused: true,
        network: Some(Network {
            kind: Kind::Wifi,
            ssid: Some("Home".into()),
        }),
        resumed: false,
    };
    let up = Run {
        epoch: 3,
        request: Some("a".into()),
        token: "t".into(),
        started_at: 4,
        network: "n".into(),
        on_demand: Some(on_demand),
        mcp_fault: Some("port_taken".into()),
    };
    store.up(up).unwrap();
    let failure = Failure {
        request: Some("0123456789abcdef0123456789abcdef".into()),
        code: "replay".into(),
        message: "none".into(),
    };
    store.fail(failure).unwrap();
    let text = fs::read(shared.path().join("tunnel/run.json")).unwrap();
    let sample = include_str!("../../../host/tests/wire/tunnel_run.json");
    assert_eq!(
        serde_json::from_slice::<Value>(&text).unwrap(),
        serde_json::from_str::<Value>(sample).unwrap()
    );
}

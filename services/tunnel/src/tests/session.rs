use std::time::Duration;

use serde_json::{json, Value};
use tokio::task::spawn_local;

use super::fake::{local, until, FakeCore, Steps};
use crate::session::Session;

const LIMIT: Duration = Duration::from_secs(30);

#[tokio::test]
async fn an_event_right_behind_the_answer_that_opened_its_stream_arrives_and_is_credited() {
    local(async {
        let core = FakeCore::new(Steps::default());
        core.events
            .borrow_mut()
            .insert("engine.state", json!({"sub": 1, "data": [{"n": 2}]}));
        core.answers
            .borrow_mut()
            .insert("engine.state", json!({"sub": 1, "snapshot": {"n": 1}}));
        let session = Session::open(core.clone(), LIMIT).await.unwrap();
        let mut events = session.watch("engine.state", json!({})).await.unwrap();

        assert_eq!(events.recv().await.unwrap().get(), r#"{"n":1}"#);
        assert_eq!(events.recv().await.unwrap().get(), r#"{"n":2}"#);
        assert_eq!(core.params("$/credit"), [json!({"sub": 1, "n": 1})]);
        assert_eq!(core.params("engine.state"), [json!({"credit": 4})]);

        let resync = json!({"sub": 1, "seq": 3, "resync": true});
        core.reply(json!({"method": "$/event", "params": resync}));
        assert!(events.recv().await.is_none());
    })
    .await;
}

#[tokio::test]
async fn what_waits_fails_with_an_error_without_an_id_and_with_the_end() {
    local(async {
        let core = FakeCore::new(Steps::default());
        core.held.borrow_mut().insert("core.init");
        let session = Session::open(core.clone(), LIMIT).await.unwrap();
        for (round, code) in [(1, "payload_too_large"), (2, "core")] {
            let calling = session.clone();
            let call = spawn_local(async move { calling.call("core.init", None::<&()>).await });
            until(|| core.params("core.init").len() == round).await;
            if round == 1 {
                let error = json!({"message": "too long", "data": {"kind": code}});
                core.reply(json!({"id": null, "error": error}));
            } else {
                core.die();
            }
            assert_eq!(call.await.unwrap().unwrap_err().code, code);
        }
        session.gone().await;
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_stream_whose_answer_was_late_is_ended_once() {
    local(async {
        let core = FakeCore::new(Steps::default());
        core.held.borrow_mut().insert("engine.state");
        let session = Session::open(core.clone(), LIMIT).await.unwrap();
        let late = session.watch("engine.state", json!({})).await;
        assert_eq!(late.err().unwrap().code, "core_timeout");

        let asked: Value = serde_json::from_str(&core.sent.borrow()[1]).unwrap();
        let ended = [json!({"id": asked["id"]})];
        assert_eq!(core.params("$/cancel"), ended);
        core.reply(json!({"id": asked["id"], "result": {"sub": 1}}));
        let event = json!({"sub": 1, "data": [{"n": 1}]});
        core.reply(json!({"method": "$/event", "params": event}));
        session.call("core.init", None::<&()>).await.unwrap();
        assert_eq!(core.params("$/cancel"), ended);
        assert!(core.params("$/credit").is_empty());
    })
    .await;
}

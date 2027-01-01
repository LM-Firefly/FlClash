use std::time::Duration;

use concord_proto::ApiError;
use serde_json::{json, Value as Json};
use tokio::time::sleep;

use super::control::{app_with, App};
use super::sources::rows;
use crate::run::status::{Applied, CoreState};
use crate::run::tests::core::{until, Answer};
use crate::state::State;

/// Longer than a changed setting waits for the next one.
const PUT_OFF: Duration = Duration::from_millis(900);

const ADDR: &str = "100.64.0.2";

fn is_up() -> Answer {
    let node = |id: &str| {
        json!({
            "id": id, "name": id, "dnsName": "", "addrs": [ADDR], "os": "", "online": true,
            "exitOption": true, "lastSeen": 0, "keyExpiry": 0, "routes": [], "rx": 0, "tx": 0,
        })
    };
    Answer::Result(json!({
        "network": "tailscale", "state": "running", "login": {"state": "idle"}, "name": "net",
        "own": node("a"), "exitNode": "", "peers": [node("router")],
    }))
}

/// Runs a profile with the tailnet `on`, or with it off.
async fn running(on: bool) -> App {
    let app = app_with(&rows(), true, || {}).await;
    app.edit("/appSettingProps/autoRun", json!(false)).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.edit("/tailscale/hostname", json!("desk")).await;
    app.edit("/tailscale/enable", json!(on)).await;
    sleep(PUT_OFF).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    app.call("run.start", json!({})).await.unwrap();
    assert!(app.status().running);
    app
}

impl App {
    async fn tailnet(&self) -> Json {
        let read = |state: &mut State| Ok(state.settings().tailscale().json().clone());
        self.base.app.state.run(read).await.unwrap()
    }

    /// What is asked first, null once it is written.
    async fn change(&self, seen: &Json, set: Json) -> Json {
        let change = json!({"seen": seen, "set": set, "agreed": null});
        let mut told = self.answer("tailnet.change", change).await.unwrap();
        told["question"].take()
    }

    async fn exit(&self) -> Json {
        self.tailnet().await["exitNode"].take()
    }

    async fn choice(&self, peer: bool) -> Json {
        let peer = peer.then(|| json!({"id": "router", "addr": ADDR}));
        json!({"seen": self.tailnet().await, "node": ["net", "a"], "peer": peer})
    }
}

#[tokio::test]
async fn what_runs_is_asked_about_until_it_is_stopped() {
    let app = running(true).await;
    let seen = app.tailnet().await;
    let off = || json!({"enable": false});
    assert_ne!(app.change(&seen, off()).await, Json::Null);
    assert_eq!(app.tailnet().await, seen);
    app.call("run.stop", json!({})).await.unwrap();
    sleep(Duration::from_millis(50)).await;
    assert_eq!(app.change(&seen, off()).await, Json::Null);
    assert_eq!(app.tailnet().await["enable"], false);
}

#[tokio::test]
async fn changes_during_an_apply_are_judged_after_it_and_both_stay() {
    let app = running(false).await;
    let seen = app.tailnet().await;
    app.core.next("config.apply", Answer::Withheld);
    let _apply = app.ask("run.apply", json!({"force": true}));
    app.seen_to("config.apply").await;
    let released = async {
        sleep(Duration::from_millis(100)).await;
        assert_eq!(app.tailnet().await, seen, "neither is written yet");
        let applied = json!({"warnings": []});
        app.core.release("config.apply", Answer::Result(applied));
    };
    let (routes, key, ()) = tokio::join!(
        app.change(&seen, json!({"acceptRoutes": true})),
        app.change(&seen, json!({"authKey": "k"})),
        released,
    );
    assert_eq!((routes, key), (Json::Null, Json::Null));
    let saved = app.tailnet().await;
    assert_eq!(saved["acceptRoutes"], true);
    assert_eq!(saved["authKey"], "k");
}

#[tokio::test]
async fn inbound_ports_leave_the_node_applied_as_it_is() {
    let app = running(true).await;
    let ports = json!({"tcp": [22], "udp": []});
    let seen = app.tailnet().await;
    let asked = app.change(&seen, json!({"inbound": ports.clone()})).await;
    assert_eq!(asked, Json::Null);
    assert_eq!(app.tailnet().await["inbound"], ports);
    assert!(app.status().tailnet_applied);
}

#[tokio::test]
async fn a_question_tells_no_phase_of_what_is_not_the_node_that_runs() {
    let routes = || json!({"acceptRoutes": true});
    let app = running(true).await;
    app.core.next("mesh.status", is_up());
    let told = app.change(&app.tailnet().await, routes()).await;
    assert_eq!(told["phase"], "running");
    app.edit("/tailscale/hostname", json!("other")).await;
    app.core.next("mesh.status", is_up());
    let told = app.change(&app.tailnet().await, routes()).await;
    assert_eq!(told["phase"], Json::Null, "{told}");
    assert_eq!(told["disabling"], false);

    for what in ["fell back", "unknown", "gone"] {
        let app = running(true).await;
        let error = match what {
            "fell back" => Some(ApiError::rejected("line 3", true)),
            "unknown" => Some(ApiError::internal("no answer")),
            _ => None,
        };
        if let Some(error) = error {
            app.core.next("config.apply", Answer::Error(error));
            let applied = app.call("run.apply", json!({"force": true})).await;
            applied.unwrap_err();
        } else {
            app.core.end();
            until(|| app.status().core != CoreState::Connected).await;
        }
        assert!(!matches!(app.status().applied, Applied::Profile { .. }));
        app.core.next("mesh.status", is_up());
        let seen = app.tailnet().await;
        let told = app.change(&seen, routes()).await;
        assert_eq!(told["phase"], Json::Null, "{what}");
        assert_eq!(told["disabling"], false, "{what}: {told}");
        assert_eq!(app.tailnet().await, seen, "{what}");
    }
}

#[tokio::test]
async fn an_exit_is_applied_as_it_is_set_and_as_it_is_cleared() {
    let app = running(true).await;
    app.core.seen();
    for peer in [true, false] {
        app.core.next("mesh.status", is_up());
        let set = app.answer("tailnet.set_exit", app.choice(peer).await).await;
        assert_eq!(set.unwrap(), json!(true));
        let seen = app.core.seen();
        let applied = app.config_in(&seen);
        assert_eq!(applied.contains(ADDR), peer, "{applied}");
    }

    app.edit("/tailscale/exitNode", json!(ADDR)).await;
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains(ADDR));
    app.applied().await;
    app.edit("/tailscale/exitNode", json!("")).await;
    let seen = app.seen_to("config.apply").await;
    assert!(!app.config_in(&seen).contains(ADDR));
}

#[tokio::test]
async fn an_exit_goes_back_when_it_is_refused_and_stays_when_nothing_answers() {
    for is_answered in [true, false] {
        let app = running(true).await;
        app.core.next("mesh.status", is_up());
        let choice = app.choice(true).await;
        let told = if is_answered {
            let refusal = Answer::Error(ApiError::rejected("no such exit", false));
            app.core.next("config.apply", refusal);
            app.answer("tailnet.set_exit", choice).await
        } else {
            app.core.next("config.apply", Answer::Withheld);
            app.core.seen();
            let lost = async {
                app.seen_to("config.apply").await;
                app.core.end();
            };
            tokio::join!(app.answer("tailnet.set_exit", choice), lost).0
        };
        told.unwrap_err();
        let left = if is_answered { "" } else { ADDR };
        assert_eq!(app.exit().await, left);
    }
}

#[tokio::test]
async fn an_exit_outlives_the_page_that_set_it() {
    let app = running(true).await;
    app.core.next("mesh.status", is_up());
    app.core.next("config.apply", Answer::Withheld);
    app.core.seen();
    let choice = app.choice(true).await;
    let asked = app.ask("tailnet.set_exit", choice);
    app.seen_to("config.apply").await;
    drop(asked);
    let applied = json!({"warnings": []});
    app.core.release("config.apply", Answer::Result(applied));
    app.applied().await;
    assert_eq!(app.exit().await, ADDR);

    app.call("run.apply", json!({"force": true})).await.unwrap();
    let seen = app.core.seen();
    assert!(app.config_in(&seen).contains(ADDR));
}

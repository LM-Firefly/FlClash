use std::fs;
use std::sync::Arc;

use concord_proto::ApiError;
use serde_json::{json, Value as Json};
use tokio::task::JoinHandle;
use tokio::time::sleep;

use super::control::{app_on, call_in, running, App, PATCHED};
use super::sources::{core_saved, made_in, rows};
use crate::files::{resolve, rule_set_entry};
use crate::run::status::CoreState;
use crate::run::tests::core::{attach, general, until, Answer};
use crate::run::{Inputs, Syncing};
use crate::tests::fetch::profile;

const FIRST: &str = "proxies: [{name: First, type: direct}]\n";
const SECOND: &str = "proxies: [{name: Second, type: direct}]\n";

/// Its extension took a config of the app, and runs on while the app is gone.
struct Phone {
    app: App,
    _reader: JoinHandle<()>,
    started_at: u64,
}

impl Phone {
    async fn of(os: &str, rows: &Json, edits: &[(&str, Json)]) -> Self {
        let mut app = app_on(os, rows, false, || {}).await;
        let reader = attach(&mut app.base.ports[1], &Arc::default()).await;
        app.edit("/currentProfileId", json!(1)).await;
        app.edit("/patchClashConfig/log-level", json!("info")).await;
        let controller = json!("127.0.0.1:9090");
        app.edit("/patchClashConfig/external-controller", controller)
            .await;
        for (path, value) in edits {
            app.edit(path, value.clone()).await;
        }
        let phone = Phone {
            app,
            _reader: reader,
            started_at: 7,
        };
        phone.runs(&[]).await;
        let app = &phone.app;
        let observed = json!({"startedAt": phone.started_at});
        app.call("run.observed", observed).await.unwrap();
        app.call("run.begin", json!({})).await.unwrap();
        app.seen_to("config.apply").await;
        app.applied().await;
        // The edits come as a patch, after which the next app would send its config once.
        sleep(PATCHED).await;
        app.call("run.apply", json!({"force": true})).await.unwrap();
        app.core.seen();
        phone
    }

    /// Has the Core say that it runs what the app would send, but for `changes`.
    async fn runs(&self, changes: &[(&str, Json)]) {
        let composed = self
            .app
            .base
            .sources
            .compose(false, Syncing::default())
            .await
            .unwrap();
        let mut state = json!(general(1));
        state["selections"] = json!(composed.picks);
        state["picks"] = json!(made_in(1, &[]));
        for (key, value) in composed.general.as_object().unwrap() {
            state[key] = value.clone();
        }
        for (key, value) in changes {
            state[*key] = value.clone();
        }
        self.app.core.always("config.general", state);
    }

    async fn leave(&self) {
        self.app.core.end();
        until(|| self.app.status().core != CoreState::Connected).await;
    }

    /// Opens the app on a run it did not start, unless `seen` says so. What the Core is asked.
    async fn back(&mut self, mut seen: Json) -> Vec<String> {
        self.started_at += 1;
        seen["startedAt"] = self.started_at.into();
        let app = &mut self.app;
        app.call("run.observed", seen).await.unwrap();
        app.core.next("engine.state", running());
        app.core.seen();
        let applies = app.status().applies;
        app._serving = attach(&mut app.base.ports[0], &app.core).await;
        until(|| app.status().applies > applies).await;
        app.core.seen()
    }

    async fn reopened(&mut self) -> Vec<String> {
        self.leave().await;
        self.back(json!({})).await
    }
}

fn count(seen: &[String], method: &str) -> usize {
    seen.iter().filter(|call| call.starts_with(method)).count()
}

#[tokio::test]
async fn a_config_the_extension_has_is_not_sent_but_what_its_core_does_not_save() {
    for os in ["ios", "ohos"] {
        let mut phone = Phone::of(os, &rows(), &[]).await;
        let secret = phone.app.setting("/patchClashConfig/secret");
        assert_ne!(secret, "");
        for _ in 0..2 {
            let seen = phone.reopened().await;
            assert_eq!(count(&seen, "config.apply"), 0, "{os} {seen:?}");
            let patch = call_in(&seen, "config.patch");
            let has_secret = patch.contains(&format!(r#""secret":{secret}"#));
            let is_given = has_secret && patch.contains(r#""hostCredential":""#);
            assert!(is_given, "{os} {seen:?}");
        }

        let refused = Answer::Error(ApiError::rejected("no", false));
        phone.app.core.next("config.patch", refused);
        let seen = phone.reopened().await;
        assert_eq!(count(&seen, "config.apply"), 1, "{os} no secret {seen:?}");
    }
}

#[tokio::test]
async fn what_differs_from_the_extension_is_sent_whole() {
    for os in ["ios", "ohos"] {
        let changes = [
            "a setting",
            "a panel",
            "a pick",
            "another profile",
            "no label",
            "broken off",
            "a start",
        ];
        for change in changes {
            let mut phone = Phone::of(os, &rows(), &[]).await;
            match change {
                "a panel" => phone.runs(&[("bindAddress", json!("127.0.0.1"))]).await,
                "a pick" => {
                    let theirs = json!({"Auto": "Theirs"});
                    phone.runs(&[("selections", theirs)]).await;
                }
                "another profile" => {
                    phone.runs(&[("picks", json!(made_in(2, &[])))]).await;
                }
                "no label" => phone.runs(&[("picks", Json::Null)]).await,
                "broken off" => {
                    phone.app.write_profile(1, SECOND);
                    phone.app.core.next("config.apply", Answer::Withheld);
                    tokio::spawn(phone.app.ask("run.apply", json!({})));
                    let seen = phone.app.seen_to("config.apply").await;
                    assert!(phone.app.config_in(&seen).contains("Second"));
                    phone.app.write_profile(1, FIRST);
                }
                _ => {}
            }
            phone.leave().await;
            match change {
                "a setting" => phone.app.write_profile(1, SECOND),
                "a start" => {
                    phone.app.write_profile(1, SECOND);
                    let left = phone.app.answer("run.compose", json!({})).await;
                    left.unwrap();
                    phone.app.write_profile(1, FIRST);
                }
                _ => {}
            }
            let seen = phone.back(json!({})).await;
            assert_eq!(count(&seen, "config.apply"), 1, "{os} {change} {seen:?}");
        }
    }
}

#[tokio::test]
async fn a_pick_made_in_the_extension_is_taken_in_and_nothing_sent() {
    let mut phone = Phone::of("ios", &rows(), &[]).await;
    phone.leave().await;
    core_saved(&phone.app.base, 1, &[("Auto", "Theirs", 1)]);
    phone
        .runs(&[("selections", json!({"Auto": "Theirs"}))])
        .await;
    let seen = phone.back(json!({})).await;
    assert_eq!(count(&seen, "config.apply"), 0, "{seen:?}");
    assert_eq!(phone.app.picks().await, json!({"Auto": "Theirs"}));
}

#[tokio::test]
async fn an_extension_the_app_starts_is_given_what_the_last_one_picked() {
    for os in ["ios", "ohos"] {
        let phone = Phone::of(os, &rows(), &[]).await;
        phone.leave().await;
        assert_eq!(phone.app.picks().await, json!({}));
        core_saved(&phone.app.base, 1, &[("Auto", "Theirs", 3)]);
        let given = phone.app.answer("run.compose", json!({})).await.unwrap();
        let config = &given["apply"]["source"]["whole"];
        assert_eq!(config["selection"], json!({"Auto": "Theirs"}), "{os}");
        assert_eq!(config["selectionSeq"], 3, "{os}");
        assert_eq!(phone.app.picks().await, json!({"Auto": "Theirs"}));
    }
}

/// The settings do not take in a direct mode that may be of a pause.
#[tokio::test]
async fn a_pause_and_a_panel_that_sends_all_direct_are_told_apart() {
    let paused = [
        ("/onDemand/enable", json!(true)),
        ("/onDemand/wifi", json!("pause")),
    ];
    let away = json!({"network": {"kind": "cellular", "ssid": null}});
    let home = json!({"paused": true, "network": {"kind": "wifi", "ssid": "home"}});
    let direct = [("mode", json!("direct"))];

    let mut phone = Phone::of("ohos", &rows(), &paused).await;
    phone.runs(&direct).await;
    phone.leave().await;
    let seen = phone.back(away.clone()).await;
    assert_eq!(count(&seen, "config.apply"), 1, "a panel {seen:?}");
    assert!(phone.app.config_in(&seen).contains("mode: rule"));

    let mut phone = Phone::of("ohos", &rows(), &paused).await;
    phone.runs(&direct).await;
    phone.leave().await;
    let seen = phone.back(home).await;
    assert!(phone.app.status().direct);
    assert_eq!(count(&seen, "config.apply"), 1, "in a pause {seen:?}");
    assert!(phone.app.config_in(&seen).contains("mode: direct"));

    phone.leave().await;
    let seen = phone.back(away).await;
    assert_eq!(count(&seen, "config.apply"), 1, "after it {seen:?}");
    assert!(phone.app.config_in(&seen).contains("mode: rule"));
    assert_eq!(phone.app.setting("/patchClashConfig/mode"), "rule");
}

#[tokio::test]
async fn a_rule_set_file_that_changed_is_sent_by_a_config_that_names_it() {
    let mut row = profile("");
    row["type"] = "custom".into();
    let rows = json!({
        "profiles": [row],
        "rules": [{
            "id": 1, "profile_id": 1, "rule_action": "RULE_SET", "rule_provider": "ads",
            "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
        }],
        "clash_providers": [{
            "id": 1, "kind": "rule", "label": "ads", "url": "", "behavior": "classical",
            "format": "yaml",
        }],
    });
    let mut phone = Phone::of("ios", &rows, &[]).await;
    let file = resolve(phone.app.base.app.home.path(), &rule_set_entry(1, ""));
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    let write = |hosts: usize| fs::write(&file, "- DOMAIN,a.example\n".repeat(hosts)).unwrap();
    write(1);
    for (sent, why) in [(1, "it is there now"), (0, "nothing changed")] {
        let seen = phone.reopened().await;
        assert_eq!(count(&seen, "config.apply"), sent, "{why} {seen:?}");
    }

    phone.leave().await;
    let made = phone.app.answer("run.compose", json!({})).await.unwrap();
    write(2);
    let seen = phone.back(json!({"startedWith": made["number"]})).await;
    assert_eq!(count(&seen, "config.apply"), 0, "started with it {seen:?}");
    for (sent, why) in [(1, "the Core read the old"), (0, "it read the new")] {
        let seen = phone.reopened().await;
        assert_eq!(count(&seen, "config.apply"), sent, "{why} {seen:?}");
    }
}

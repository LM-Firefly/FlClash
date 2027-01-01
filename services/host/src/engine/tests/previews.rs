use std::fs;

use concord_common::sync::lock;
use serde_json::{json, Value as Json};

use super::control::{app_with, App};
use super::sources::rows;
use crate::files::{resolve, script_entry, FINAL_CONFIG};
use crate::run::status::Applied;
use crate::tests::fetch::profile;

fn named(names: &[&str], kind: &str) -> Json {
    let all = names.iter().map(|name| json!({"name": name, "type": kind}));
    all.collect::<Vec<_>>().into()
}

async fn custom() -> App {
    let mut own = profile("");
    own["type"] = "custom".into();
    let group = |id: i64, name: &str, proxies: Json| {
        json!({
            "id": id, "profile_id": 1, "name": name, "type": "select", "proxies": proxies,
            "definition": {},
        })
    };
    let proxy = |id: i64, name: Json| {
        let definition = json!({"name": name, "type": "socks5", "server": "host", "port": 1});
        json!({"id": id, "definition": definition})
    };
    let rows = json!({
        "profiles": [own],
        "proxy_groups": [group(1, "Home", json!(["Tokyo", "7", "DIRECT"])), group(2, "PASS", json!([]))],
        "custom_proxies": [proxy(1, "Tokyo".into()), proxy(2, "Unused".into()), proxy(3, 7.into())],
    });
    app_with(&rows, true, || {}).await
}

#[tokio::test]
async fn a_tailnet_dials_by_what_a_subscription_has() {
    let app = app_with(&rows(), true, || {}).await;
    let [groups, proxies] = [
        named(&["Auto", "GLOBAL", "DIRECT"], "select"),
        named(&["Tokyo", "GLOBAL", "REJECT-IMG", "TAILSCALE", " "], "ss"),
    ];
    let profile = json!({"proxies": proxies, "proxy-groups": groups, "rules": ["MATCH,Auto"]});
    app.write_profile(1, &profile.to_string());
    for name in ["run.outbounds", "run.dial_targets"] {
        let found = app.answer(name, json!({"profile": 1})).await.unwrap();
        let expected = match name {
            "run.outbounds" => {
                json!({"proxyGroups": groups, "proxies": proxies, "matchRules": ["MATCH,Auto"]})
            }
            _ => json!({
                "proxyGroups": named(&["Auto", "GLOBAL"], "select"),
                "proxies": named(&["Tokyo"], "ss"),
            }),
        };
        assert_eq!(found, expected);
        assert_eq!(app.core.seen(), [""; 0]);
    }

    app.write_profile(1, "proxies: []\nrules: [\n");
    let told = app.answer("run.dial_targets", json!({"profile": 1})).await;
    let told = told.unwrap_err();
    assert!(told.message.contains("line "), "{told}");
    assert_eq!(told.data.kind(), "rejected");
}

#[tokio::test]
async fn a_tailnet_dials_by_what_a_custom_profile_uses() {
    let app = custom().await;
    let of = json!({"profile": 1});
    let found = app.answer("run.dial_targets", of).await.unwrap();
    let expected = json!({
        "proxyGroups": [{"name": "Home", "type": "select"}],
        "proxies": [{"name": "Tokyo", "type": "socks5"}, {"name": "7", "type": "socks5"}],
    });
    assert_eq!(found, expected);
    assert_eq!(app.core.seen(), [""; 0]);
}

#[tokio::test]
async fn a_preview_leaves_the_source_that_runs() {
    let app = custom().await;
    let home = app.base.app.home.path();
    let shown = app.answer("run.preview", json!({"profile": 1})).await;
    let shown = shown.unwrap();
    let shown = shown.as_str().unwrap();
    assert!(
        shown.contains("name: Tokyo") && shown.contains("name: Home"),
        "{shown}"
    );
    assert_eq!(app.core.seen(), [""; 0]);
    assert!(!home.join(FINAL_CONFIG).exists());
    assert_eq!(fs::read_dir(home.join("temp")).unwrap().count(), 0);
    assert!(!home.join("profiles/sources/1.yaml").exists());
}

#[tokio::test]
async fn a_preview_logs_what_the_script_says() {
    let mut rows = rows();
    rows["profiles"][0]["extend_type"] = "script".into();
    rows["profiles"][0]["script_id"] = 1.into();
    rows["scripts"] = json!([{"id": 1, "label": "a", "last_update_time": 1}]);
    let app = app_with(&rows, true, || {}).await;
    let script = resolve(app.base.app.home.path(), &script_entry(1));
    fs::create_dir_all(script.parent().unwrap()).unwrap();
    for (then, is_shown) in [("return config", true), ("throw new Error('no')", false)] {
        let text = format!("function main(config) {{ console.log('hello'); {then}; }}");
        fs::write(&script, text).unwrap();
        lock(&app.base.logged).clear();
        let shown = app.answer("run.preview", json!({"profile": 1})).await;
        assert_eq!(shown.is_ok(), is_shown, "{shown:?}");
        let logged = lock(&app.base.logged);
        assert!(
            logged.iter().any(|line| line.ends_with("hello")),
            "{logged:?}"
        );
    }
}

#[tokio::test]
async fn clients_are_told_whether_the_tailnet_runs_as_set() {
    let mut rows = rows();
    rows["profiles"][0]["overrides"] = json!({"tailscale-dialer-proxy": "Auto"});
    let app = app_with(&rows, true, || {}).await;
    app.write_profile(
        1,
        "proxy-groups: [{name: Auto, type: select, proxies: [DIRECT]}]\n",
    );
    app.edit("/currentProfileId", json!(1)).await;
    app.edit("/tailscale/authKey", json!("tskey-1")).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    assert!(!app.status().tailnet_applied, "it is off");

    app.edit("/tailscale/enable", json!(true)).await;
    assert!(!app.status().tailnet_applied);
    app.seen_to("config.apply").await;
    app.applied().await;
    let status = app.status();
    assert!(status.tailnet_applied);
    let told = serde_json::to_string(&status).unwrap();
    assert!(!told.contains("tskey-1"), "{told}");
    let Applied::Profile { tailnet, .. } = status.applied else {
        panic!("it runs a profile");
    };
    assert_eq!(tailnet.dialer.as_deref(), Some("Auto"));
    assert_eq!(tailnet.settings["authKey"], "tskey-1");

    app.edit("/tailscale/exitNode", json!("100.64.0.1")).await;
    assert!(app.status().tailnet_applied, "set while it runs");
    app.edit("/tailscale/hostname", json!("other")).await;
    assert!(!app.status().tailnet_applied);
}

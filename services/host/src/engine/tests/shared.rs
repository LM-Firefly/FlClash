use std::fs;

use concord_proto::ApiError;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};

use super::control::{app_with, call_in, App};
use super::sources::Bench;
use crate::engine::shared::following;
use crate::methods::{self, Method, Run};
use crate::run::tests::core::Answer;
use crate::state::State;
use crate::tests::fetch::profile;

const FILE: &str = "temp/edited";

/// The first profile runs a script, the second takes a rule set.
fn rows() -> Json {
    let mut profiles = [profile("http://sub.example.org/"), profile("")];
    profiles[0]["script_id"] = 1.into();
    profiles[1]["id"] = 2.into();
    profiles[1]["type"] = "custom".into();
    let module = |id: i64, enabled: u8| {
        json!({
            "id": id, "name": "m", "enabled": enabled, "accepted": 1, "scripts": 0,
            "asks_consent": 0, "last_update_time": 1, "arguments": {}, "resources": {},
        })
    };
    let rule_set = |id: i64, label: &str| {
        json!({
            "id": id, "kind": "rule", "label": label, "url": "", "behavior": "classical",
            "format": "yaml",
        })
    };
    json!({
        "profiles": profiles,
        "scripts": [
            {"id": 1, "label": "a", "last_update_time": 1},
            {"id": 2, "label": "b", "last_update_time": 1},
        ],
        "rules": [rule(1, 2, "ads")],
        "clash_providers": [rule_set(1, "ads"), rule_set(2, "other")],
        "mitm_modules": [module(7, 1), module(8, 0)],
    })
}

fn rule(id: i64, profile: impl Into<Json>, rule_set: &str) -> Json {
    json!({
        "id": id, "profile_id": profile.into(), "rule_action": "RULE_SET",
        "rule_provider": rule_set, "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
    })
}

fn insert(id: i64, profile: Option<i64>) -> (&'static str, Json) {
    let mut row = rule(id, profile, "other");
    row.as_object_mut().unwrap().remove("profile_id");
    (
        "rules.insert",
        json!({"profile": profile, "runs": [{"rows": [row]}]}),
    )
}

fn command(name: &str) -> Run<State> {
    match methods::find(name) {
        Some(Method::Command(run)) => run,
        _ => panic!("{name} is no command"),
    }
}

fn stage(base: &Bench) {
    let file = base.app.home.path().join(FILE);
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, "payload: []\n").unwrap();
}

async fn followed(base: &Bench, (name, params): (&'static str, Json)) -> bool {
    stage(base);
    let params = RawValue::from_string(params.to_string()).unwrap();
    let done = base.app.state.run(move |state| {
        let run = |state: &mut State| state.run(|state| command(name)(state, Some(&params)));
        let (done, follow) = following(state, run);
        done?;
        Ok(follow?)
    });
    done.await.unwrap_or_else(|error| panic!("{name}: {error}"))
}

#[tokio::test]
async fn only_what_the_config_is_made_of_is_followed() {
    let app = app_with(&rows(), true, || {}).await;
    let base = &app.base;
    let file = |id: i64| json!({"id": id, "file": FILE});
    let label = |id: i64, label: &str| json!({"id": id, "set": {"label": label}});
    let name = |id: i64, name: &str| json!({"id": id, "set": {"name": name}});

    let current = followed(base, insert(10, None)).await;
    assert!(!current, "none is current");
    base.edit("/currentProfileId", 1).await;
    for (command, expected) in [
        (insert(11, None), true),
        (insert(12, Some(1)), false),
        (("scripts.update", file(1)), true),
        (("scripts.update", file(2)), false),
        (("scripts.update", label(1, "c")), false),
        (("modules.update", name(7, "off")), false),
        (("scripts.delete", json!({"id": 1})), true),
    ] {
        let what = format!("the first: {command:?}");
        assert_eq!(followed(base, command).await, expected, "{what}");
    }

    base.edit("/currentProfileId", 2).await;
    base.edit("/patchClashConfig/mitm/enable", true).await;
    for (command, expected) in [
        (insert(13, None), false),
        (("rule_sets.update", label(1, "ad")), true),
        (insert(14, Some(2)), false),
        (("rule_sets.update", label(2, "used")), true),
        (("modules.update", name(7, "on")), true),
        (("modules.update", name(8, "on")), false),
        (
            ("modules.update", json!({"id": 8, "set": {"enabled": 1}})),
            true,
        ),
    ] {
        let what = format!("the second: {command:?}");
        assert_eq!(followed(base, command).await, expected, "{what}");
    }
}

pub(super) async fn edited(app: &App, name: &str, params: Json) {
    stage(&app.base);
    let params = RawValue::from_string(params.to_string()).unwrap();
    let edited = app.engine.command(command(name), Some(params));
    edited.await.unwrap();
}

#[tokio::test]
async fn the_core_follows_an_edit() {
    let app = app_with(&rows(), true, || {}).await;
    app.edit("/currentProfileId", json!(2)).await;
    app.call("run.apply", json!({})).await.unwrap();
    app.core.seen();
    let rules = json!({"id": 1, "file": FILE});
    stage(&app.base);
    app.call("resources.rewrite_rule_set", rules.clone())
        .await
        .unwrap();
    let seen = app.seen_to("provider.update").await;
    assert!(
        call_in(&seen, "provider.update").contains("\"ads\""),
        "{seen:?}"
    );
    assert_eq!(call_in(&seen, "config.apply"), "", "{seen:?}");
    let refused = Answer::Error(ApiError::internal("no"));
    app.core.next("provider.update", refused);
    stage(&app.base);
    app.call("resources.rewrite_rule_set", rules.clone())
        .await
        .unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    edited(
        &app,
        "rule_sets.update",
        json!({"id": 1, "set": {"label": "ad"}}),
    )
    .await;
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("RULE-SET,ad,"));
}

#[tokio::test]
async fn an_own_rule_set_is_downloaded_by_its_name_and_another_left_to_the_core() {
    let mut rows = rows();
    rows["clash_providers"][0]["url"] = "http://rules.example.org/".into();
    let app = app_with(&rows, true, || {}).await;
    app.edit("/currentProfileId", json!(2)).await;
    app.call("run.apply", json!({})).await.unwrap();
    app.core.serve("payload:\n- DOMAIN,a.example\n");
    for (name, kind, is_own) in [
        ("ads", "rule", true),
        ("ads", "proxy", false),
        ("other", "rule", false),
    ] {
        app.core.seen();
        let named = json!({"name": name, "type": kind});
        app.call("resources.update_provider", named.clone())
            .await
            .unwrap();
        let seen = app.seen_to("provider.update").await;
        let update = call_in(&seen, "provider.update");
        assert!(update.contains(&named.to_string()), "{seen:?}");
        assert_eq!(!call_in(&seen, "web.get").is_empty(), is_own, "{seen:?}");
    }

    app.core.next("web.get", Answer::Withheld);
    let asked = app.ask("resources.update_provider", json!({"name": "ads"}));
    app.seen_to("web.get").await;
    edited(&app, "rule_sets.delete", json!({"id": 1})).await;
    app.core.serve("");
    asked.await.expect("one deleted meanwhile is no failure");
}

#[tokio::test]
async fn the_core_gets_the_profile_that_takes_the_place_of_a_deleted_one() {
    let mut rows = rows();
    rows["profiles"][0]["script_id"] = Json::Null;
    let app = app_with(&rows, true, || {}).await;
    app.write_profile(1, "proxies: []\n");
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    edited(&app, "profiles.delete", json!({"id": 1})).await;
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("RULE-SET,ads,"));
}

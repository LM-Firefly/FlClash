use concord_config::builtin::{nodes, Reject};
use concord_config::rule::{split_rule, RuleParts};
use query::groups::REFUSING;
use serde_json::{json, Value as Json};

use super::commands::App;
use super::golden;
use crate::database::KEPT;
use crate::modules::USER_AGENTS;
use crate::rule::{ACTIONS, HAS_PARAMS, NESTS_RULES};
use crate::snapshot::{BEHAVIORS, FORMATS, GROUP_TYPES, PROFILE_TYPES};

#[test]
fn stored_names_are_those_the_app_knows() {
    let those_of = |table: &[&str]| {
        let actions = ACTIONS.into_iter();
        json!(actions
            .filter(|action| table.contains(action))
            .collect::<Vec<_>>())
    };
    let read_as = |rest: &str, is_so: fn(RuleParts) -> bool| {
        let actions = ACTIONS.into_iter().filter(|action| {
            let line = format!("{},{rest}", action.replace('_', "-"));
            is_so(split_rule(&line, true))
        });
        actions.collect::<Vec<_>>()
    };
    let known = json!({
        "profile types": PROFILE_TYPES.map(|(name, _)| name),
        "rule actions": ACTIONS.as_slice(),
        "rule actions with commas": read_as("a,b,T", |parts| parts.payload == "a,b"),
        "rule actions with params": those_of(&HAS_PARAMS),
        "rule actions with rules in them": those_of(&NESTS_RULES),
        "rule actions with quotes": read_as("\"a,b\",T", |parts| parts.quoted),
        "group types": GROUP_TYPES,
        "rule set behaviors": BEHAVIORS,
        "rule set formats": FORMATS,
        "module user agents": USER_AGENTS.map(|(key, ..)| key),
        "refusing nodes": REFUSING,
    });
    assert_eq!(known, golden("names"));
}

#[test]
fn the_nodes_that_refuse_are_those_of_the_core() {
    let core = nodes().filter(|node| Reject::named(node).is_some());
    assert_eq!(core.collect::<Vec<_>>(), REFUSING);
}

#[test]
fn an_erase_keeps_the_files_the_app_names() {
    let not_the_apps = ["country.mmdb", "geoip.dat", "geoip.db", "host.json"];
    let mut kept = KEPT.to_vec();
    kept.retain(|name| !not_the_apps.contains(name));
    kept.sort_unstable();
    let named: Vec<String> = serde_json::from_value(golden("kept")).unwrap();
    let mut named: Vec<_> = named.iter().map(|name| name.to_lowercase()).collect();
    named.sort_unstable();
    assert_eq!(kept, named, "KEPT in services/host/src/database.rs");
}

#[test]
fn a_name_another_has_is_refused_and_one_already_shared_can_stay() {
    let node = |id: i64, name: &str| json!({"id": id, "definition": {"name": name, "type": "direct"}, "empty_options": []});
    let as_text = |mut node: Json| {
        node["definition"] = node["definition"].to_string().into();
        node
    };
    let set = json!({"id": 9, "label": "ads", "url": "", "behavior": "domain", "format": "yaml"});
    let script = json!({"id": 9, "label": "Local", "last_update_time": 1});
    let mut app = App::seeded();
    let before = app.contents();
    for (method, params) in [
        ("scripts.create", json!({"row": script})),
        (
            "scripts.update",
            json!({"id": 7, "set": {"label": "Local"}}),
        ),
        ("rule_sets.create", json!({"row": set})),
        (
            "rule_sets.update",
            json!({"id": 62, "set": {"label": "ads"}}),
        ),
        (
            "proxies.insert",
            json!({"runs": [{"after": 52, "rows": [node(53, "JP")]}]}),
        ),
        (
            "proxies.insert",
            json!({"runs": [{"after": 52, "rows": [as_text(node(53, "JP"))]}]}),
        ),
        (
            "proxies.replace",
            json!({"rows": [node(51, "TW"), as_text(node(52, "TW"))]}),
        ),
        (
            "proxies.update",
            json!({"id": 51, "set": {"definition/name": "JP"}}),
        ),
        (
            "proxies.replace",
            json!({"rows": [node(51, "TW"), node(52, "TW")]}),
        ),
    ] {
        let error = format!("{:?}", app.call(method, &params).unwrap_err());
        assert!(error.contains("name_taken"), "{method}: {error}");
        assert_eq!(app.contents(), before, "{method}");
    }

    let mut seed = golden("seed");
    seed["scripts"][0]["label"] = seed["scripts"][1]["label"].clone();
    seed["clash_providers"][0]["label"] = seed["clash_providers"][1]["label"].clone();
    let shared = seed["custom_proxies"][1]["definition"]["name"].clone();
    seed["custom_proxies"][0]["definition"]["name"] = shared;
    let mut app = App::holding(&seed);
    for (method, params) in [
        (
            "scripts.update",
            json!({"id": 7, "set": {"last_update_time": 1}}),
        ),
        (
            "rule_sets.update",
            json!({"id": 61, "set": {"behavior": "classical"}}),
        ),
        (
            "proxies.update",
            json!({"id": 51, "set": {"definition/udp": true}}),
        ),
        (
            "proxies.replace",
            json!({"rows": [node(52, "JP"), node(51, "JP")]}),
        ),
        (
            "proxies.update",
            json!({"id": 51, "set": {"definition/name": "HK"}}),
        ),
    ] {
        app.call(method, &params)
            .unwrap_or_else(|error| panic!("{method}: {error:?}"));
    }
}

#[test]
fn a_proxy_provider_an_older_version_kept_takes_no_name_from_a_rule_set() {
    let mut seed = golden("seed");
    let mut left = seed["clash_providers"][0].clone();
    left["id"] = 60.into();
    left["kind"] = "proxy".into();
    left["label"] = "old".into();
    seed["clash_providers"].as_array_mut().unwrap().push(left);
    let mut app = App::holding(&seed);
    let set = json!({"id": 9, "label": "old", "url": "", "behavior": "domain", "format": "yaml"});
    app.call("rule_sets.create", &json!({"row": set})).unwrap();
}

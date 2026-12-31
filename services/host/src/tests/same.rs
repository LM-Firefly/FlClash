//! What the app works out by itself as well. `test/host/same_samples_test.dart` reads these samples.

use concord_common::DEFAULT_TEST_URL;
use concord_config::{keys, parse_rule};
use serde_json::{json, Value as Json};

use super::commands::fill;
use super::{at, golden};
use crate::files::rule_set_entry;
use crate::recipe::Setup;
use crate::rule;
use crate::settings::Settings;
use crate::Database;

#[test]
fn the_core_starts_from_the_defaults_the_app_shows() {
    let defaults = json!({
        "dns": keys::dns_defaults(),
        "sniffer": keys::sniffer_defaults(),
        "ntp": keys::ntp_defaults(),
        "tun": keys::tun_defaults(),
        "geox-url": keys::geox_defaults(),
        "test-url": DEFAULT_TEST_URL,
    });
    assert_eq!(defaults, golden("core_defaults"));
    let usual = Settings::read(&json!({}));
    let usual = &usual.json()["patchClashConfig"];
    for key in ["geox-url", "test-url"] {
        assert_eq!(usual[key], defaults[key], "{key}");
    }
}

/// Where the Core reads a rule another way, the sample says so under `core`.
#[test]
fn a_rule_is_read_as_the_app_reads_it() {
    for case in golden("rule_texts").as_array().unwrap() {
        let text = case["text"].as_str().unwrap();
        let read = rule::parse(text);
        let expected = &case["rule"];
        let found = json!({
            "action": read.action,
            "content": read.content,
            "target": read.target,
            "provider": read.provider,
            "sub_rule": read.sub_rule,
            "no_resolve": read.no_resolve,
            "src": read.src,
        });
        for (key, value) in found.as_object().unwrap() {
            let unset = match key.as_str() {
                "no_resolve" | "src" => json!(false),
                _ => Json::Null,
            };
            assert_eq!(value, expected.get(key).unwrap_or(&unset), "{text}: {key}");
        }
        let same = json!({
            "target": read.target.or(read.sub_rule),
            "no_resolve": read.no_resolve,
            "src": read.src,
        });
        let core = parse_rule(text).ok().map(
            |rule| json!({"target": rule.target, "no_resolve": rule.no_resolve, "src": rule.src}),
        );
        assert_eq!(json!(core), *case.get("core").unwrap_or(&same), "{text}");
    }
}

#[test]
fn a_rule_set_is_in_the_file_the_app_opens() {
    for case in golden("rule_set_files").as_array().unwrap() {
        let url = case["url"].as_str().unwrap();
        let file = rule_set_entry(case["id"].as_i64().unwrap(), url);
        assert_eq!(json!(file), case["file"], "{url}");
    }
}

#[test]
fn a_group_is_written_as_the_app_shows_it() {
    let cases = golden("group_definitions");
    let cases = cases.as_array().unwrap();
    let groups = cases.iter().zip(1..).map(|(case, id)| {
        let mut row = case["row"].clone();
        row["id"] = id.into();
        row["profile_id"] = 1.into();
        row["order"] = format!("a{id}").into();
        row
    });
    let home = tempfile::tempdir().unwrap();
    let profile = json!({
        "id": 1, "type": "custom", "label": "Mine", "url": "", "extend_type": "standard",
        "exit_targets": {}, "auto_update_duration_millis": 0, "auto_update": 0,
        "trust_inbounds": 0, "selected_map": {}, "unfold_set": [], "overrides": {},
    });
    let rows = json!({"profiles": [profile], "proxy_groups": groups.collect::<Vec<_>>()});
    fill(home.path(), &rows);
    let database = Database::open(&at(home.path())).unwrap();
    let setup = Setup::read(&database.conn, Settings::read(&json!({})), Some(1)).unwrap();
    let own = setup.own();
    let made = own[1][1]["proxy-groups"].as_array().unwrap();
    assert_eq!(made.len(), cases.len());
    for (made, case) in made.iter().zip(cases) {
        assert_eq!(*made, case["made"], "{}", case["name"]);
    }
}

#[test]
fn the_settings_file_has_one_name() {
    let name = format!("\"{}\"", super::SETTINGS);
    for (file, text) in [
        ("database.rs", include_str!("../database.rs")),
        ("settings/store.rs", include_str!("../settings/store.rs")),
        (
            "portable/mod.rs",
            include_str!("../desktop/portable/mod.rs"),
        ),
        (
            "running.rs",
            include_str!("../../../../plugins/bridge/rust/src/running.rs"),
        ),
    ] {
        assert!(text.contains(&name), "{file} does not name {name}");
    }
}

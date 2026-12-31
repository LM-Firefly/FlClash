use std::fs;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};

use concord_config::{load, LoadOptions, Profile};
use concord_proto::ApiError;
use rusqlite::{params_from_iter, Connection};
use serde_json::value::to_raw_value;
use serde_json::{json, Map, Value as Json};
use tempfile::TempDir;

use super::{at, break_off, golden, open_state, rows, samples};
use crate::icons;
use crate::making::{self, Files};
use crate::methods::{self, Method};
use crate::recipe::Setup;
use crate::schema::{quoted, TABLES};
use crate::settings::Settings;
use crate::snapshot::is_json;
use crate::state::State;
use crate::topics::Topics;

const TIMES: [&str; 3] = ["last_accessed", "last_update_time", "checked_at"];
const NOW: i64 = 1_790_000_000;

/// The tables that hold rows, with what `state_commands.dart` decodes decoded.
fn contents(conn: &Connection) -> Json {
    let mut tables = Map::new();
    for table in TABLES {
        let mut rows = rows(conn, table.name);
        for row in rows.as_array_mut().unwrap() {
            for (column, value) in row.as_object_mut().unwrap() {
                if TIMES.contains(&column.as_str()) && value.as_i64() > Some(NOW) {
                    *value = 0.into();
                } else if is_json(table, column) && !value.is_null() {
                    *value = serde_json::from_str(value.as_str().unwrap()).unwrap();
                }
            }
        }
        if rows != json!([]) {
            tables.insert(table.name.into(), rows);
        }
    }
    tables.into()
}

pub(super) struct App {
    pub home: TempDir,
    pub state: State,
    topics: Arc<Topics>,
}

impl App {
    pub fn seeded() -> Self {
        Self::holding(&golden("seed"))
    }

    pub fn holding(rows: &Json) -> Self {
        let home = tempfile::tempdir().unwrap();
        fill(home.path(), rows);
        let topics = Arc::new(Topics::default());
        let state = open_state(&at(home.path()), topics.clone()).unwrap();
        App {
            home,
            state,
            topics,
        }
    }

    pub fn call(&mut self, method: &str, params: &Json) -> Result<Json, ApiError> {
        let params = to_raw_value(params).unwrap();
        let Some(Method::Command(run)) = methods::find(method) else {
            panic!("{method} is no command");
        };
        let answer = self.state.run(|state| run(state, Some(&params)))?;
        Ok(serde_json::from_slice(&answer).unwrap())
    }

    pub fn ask(&mut self, method: &str, params: &Json) -> Result<Json, ApiError> {
        let params = to_raw_value(params).unwrap();
        let Some(Method::Query(read)) = methods::find(method) else {
            panic!("{method} is no query");
        };
        let answer = read(&mut self.state.database.conn, Some(&params))?;
        Ok(serde_json::from_slice(&answer).unwrap())
    }

    pub fn contents(&self) -> Json {
        contents(&self.state.database.conn)
    }

    /// The config a profile becomes, as the Core loads it.
    pub fn loaded(&self, profile: i64) -> Profile {
        let settings = Settings::read(&json!({}));
        let setup = Setup::read(&self.state.database.conn, settings, Some(profile)).unwrap();
        let host = super::proxy_providers::host(self);
        let recipe = setup.recipe(&host, false, setup.source(&host, None).unwrap());
        let read = |files: &Files, _| files.text();
        let (said, made) = making::config(&host, &recipe, &Mutex::default(), read);
        assert_eq!(said, [""; 0]);
        load(&made.unwrap(), &LoadOptions::default()).unwrap()
    }

    pub fn shown(&self) -> Json {
        serde_json::from_slice(&self.topics.watch().0).unwrap()
    }
}

pub(crate) fn fill(home: &Path, tables: &Json) {
    let mut database = crate::Database::open(&at(home)).unwrap();
    let tx = database.conn.transaction().unwrap();
    tx.pragma_update(None, "defer_foreign_keys", true).unwrap();
    for (table, rows) in tables.as_object().unwrap() {
        for row in rows.as_array().unwrap() {
            let row = row.as_object().unwrap();
            let values = row.values().map(|value| match value {
                Json::Null => rusqlite::types::Value::Null,
                Json::Number(value) => value.as_i64().unwrap().into(),
                Json::String(value) => value.clone().into(),
                nested => nested.to_string().into(),
            });
            let sql = format!(
                "INSERT INTO {table} ({}) VALUES ({})",
                quoted(row.keys().map(String::as_str)),
                vec!["?"; row.len()].join(", "),
            );
            tx.execute(&sql, params_from_iter(values)).unwrap();
        }
    }
    tx.commit().unwrap();
}

#[test]
fn commands_leave_what_the_app_left() {
    let seed = golden("seed");
    let mut count = 0;
    for entry in fs::read_dir(samples("commands")).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_stem().unwrap().to_str().unwrap();
        let case = golden(&format!("commands/{name}"));
        let mut app = App::seeded();
        assert_eq!(app.contents(), seed, "{name}");
        for call in case["calls"].as_array().unwrap() {
            let method = call["method"].as_str().unwrap();
            let done = app.call(method, &call["params"]);
            done.unwrap_or_else(|error| panic!("{name} {method}: {error}"));
        }
        let mut after = seed.as_object().unwrap().clone();
        after.extend(case["after"].as_object().unwrap().clone());
        after.retain(|_, rows| *rows != json!([]));
        assert_eq!(app.contents(), Json::from(after), "{name}");
        count += 1;
    }
    assert_eq!(count, 50);
}

/// Into the custom profile 2 of the seed.
fn import() -> Json {
    json!({
        "profile": 2, "overrides": {"dns": {"enable": true}, "dns-override-keys": ["enable"]},
        "groups": [
            {"id": 60, "name": "New", "type": "select", "proxies": ["HK"], "definition": {}},
        ],
        "rules": [{
            "id": 61, "rule_action": "MATCH", "rule_target": "New", "no_resolve": false,
            "src": false, "custom_exit": false,
        }],
        "subscriptions": [{
            "id": 62, "type": "url", "label": "Airport", "url": "https://a.test/sub",
            "auto_update": true, "auto_update_duration_millis": 1, "trust_inbounds": false,
            "selected_map": {}, "unfold_set": [], "exit_targets": {},
        }],
        "rule_sets": [{
            "id": 63, "label": "ads(1)", "url": "https://a.test/ads", "behavior": "classical",
            "format": "yaml",
        }],
        "proxies": [
            {"id": 64, "definition": {"name": "New", "type": "direct"}, "empty_options": []},
        ],
        "outbound_names": {}, "rule_set_names": {},
    })
}

#[test]
fn an_import_replaces_what_a_custom_profile_holds_and_adds_to_the_rest() {
    let mut app = App::seeded();
    let before = app.contents();
    app.call("profiles.import", &import()).unwrap();
    let after = app.contents();
    let of = |tables: &Json, table: &str, profile: i64| {
        let rows = tables[table].as_array().unwrap().iter();
        let rows = rows.filter(|row| row["profile_id"] == profile);
        rows.cloned().collect::<Vec<_>>()
    };
    let ids = |rows: Vec<Json>| {
        rows.into_iter()
            .map(|row| row["id"].clone())
            .collect::<Vec<_>>()
    };
    assert_eq!(ids(of(&after, "proxy_groups", 2)), [60]);
    assert_eq!(ids(of(&after, "rules", 2)), [61]);
    assert!(of(&after, "proxy_dialers", 2).is_empty());
    for table in ["proxy_groups", "rules", "proxy_dialers"] {
        assert_eq!(of(&after, table, 3), of(&before, table, 3), "{table}");
    }
    let row = |table: &str, id: i64| {
        let mut rows = after[table].as_array().unwrap().iter();
        rows.find(|row| row["id"] == id).unwrap()
    };
    let kept = before["profiles"].as_array().unwrap().iter();
    let mut kept = kept.filter(|row| row["id"] == 2).cloned();
    let mut overrides = kept.next().unwrap()["overrides"].clone();
    overrides["dns"] = json!({"enable": true});
    overrides["dns-override-keys"] = json!(["enable"]);
    assert_eq!(row("profiles", 2)["overrides"], overrides);
    assert_eq!(row("profiles", 62)["label"], "Airport(1)");
    assert_eq!(row("clash_providers", 63)["label"], "ads(1)");
    let proxies = after["custom_proxies"].as_array().unwrap();
    let last = proxies.iter().max_by_key(|row| row["order"].as_str());
    assert_eq!(last.unwrap()["id"], 64);
}

fn overrides(app: &App) -> Json {
    let contents = app.contents();
    let mut profiles = contents["profiles"].as_array().unwrap().iter();
    profiles.find(|row| row["id"] == 2).unwrap()["overrides"].clone()
}

#[test]
fn an_import_of_settings_alone_leaves_the_rest_of_the_profile() {
    let mut app = App::seeded();
    app.call(
        "profiles.update",
        &json!({"id": 2, "set": {"overrides/tun/mtu": 1400, "overrides/tun-override-keys": ["mtu"]}}),
    )
    .unwrap();
    let before = app.contents();
    let mut expected = overrides(&app);
    let ntp = json!({"enable": true});
    app.call(
        "profiles.import",
        &json!({
            "profile": 2, "overrides": {"ntp": ntp, "ntp-override-keys": ["enable"]},
            "subscriptions": [], "rule_sets": [], "proxies": [],
            "outbound_names": {}, "rule_set_names": {},
        }),
    )
    .unwrap();
    expected["ntp"] = ntp;
    expected["ntp-override-keys"] = json!(["enable"]);
    assert_eq!(overrides(&app), expected);
    let after = app.contents();
    for table in ["proxy_groups", "rules", "proxy_dialers", "custom_proxies"] {
        assert_eq!(after[table], before[table], "{table}");
    }
}

fn follow(dns: Json, sniffer: Json) -> (Json, Json) {
    let mut app = App::seeded();
    let mut import = import();
    let keys = |section: &Json| json!(section.as_object().unwrap().keys().collect::<Vec<_>>());
    import["overrides"] = json!({
        "dns": dns, "dns-override-keys": keys(&dns),
        "sniffer": sniffer, "sniffer-override-keys": keys(&sniffer),
    });
    import["outbound_names"] =
        json!({"A": "B", "B": "My C, D", "DIRECT": "DIRECT", "RULES": "RULES"});
    import["rule_set_names"] = json!({"ads": "lan", "lan": "ads(1)", "twin": "lan"});
    let mut answer = app.call("profiles.import", &import).unwrap();
    (overrides(&app), answer["result"].take())
}

#[test]
fn an_imported_name_becomes_what_the_import_made_of_it() {
    let dns = json!({
        "nameserver": ["1.1.1.1#A", "tls://1.1.1.1#h3=true&B", "8.8.8.8#RULES", "et://A"],
        "nameserver-policy": {"rule-set:ads,lan": "1.1.1.1#A, 8.8.8.8", "+.a.org": "1.1.1.1#B"},
        "fake-ip-filter": ["rule-set:ads", "+.lan"],
    });
    let sniffer = json!({"force-domain": ["rule-set:lan"], "skip-src-address": ["10.0.0.0/8"]});
    let (kept, skipped) = follow(dns, sniffer);
    assert_eq!(skipped, json!([]));
    assert_eq!(
        kept["dns"],
        json!({
            "nameserver": [
                "1.1.1.1#B", "tls://1.1.1.1#h3=true&My%20C%2C%20D", "8.8.8.8#RULES", "et://B",
            ],
            "nameserver-policy": {
                "rule-set:lan,ads(1)": "1.1.1.1#B, 8.8.8.8", "+.a.org": "1.1.1.1#My%20C%2C%20D",
            },
            "fake-ip-filter": ["rule-set:lan", "+.lan"],
        })
    );
    assert_eq!(
        kept["sniffer"],
        json!({"force-domain": ["rule-set:ads(1)"], "skip-src-address": ["10.0.0.0/8"]})
    );
}

#[test]
fn a_policy_keeps_the_first_of_the_sets_that_became_one() {
    for policy in ["nameserver-policy", "proxy-server-nameserver-policy"] {
        let lost = json!({
            "proxy-server-nameserver": ["1.1.1.1"],
            (policy): {"rule-set:ads": "1.1.1.1#Gone", "rule-set:twin": "223.5.5.5"},
        });
        let (kept, skipped) = follow(lost, json!({}));
        assert_eq!(
            skipped,
            json!([format!("dns.{policy}: rule-set:ads: 1.1.1.1#Gone")])
        );
        assert_eq!(kept["dns"][policy], json!({"rule-set:lan": "223.5.5.5"}));
        let twins = json!({
            "proxy-server-nameserver": ["1.1.1.1"],
            (policy): {"rule-set:ads": "1.1.1.1#RULES", "rule-set:twin": "223.5.5.5"},
        });
        let (kept, skipped) = follow(twins, json!({}));
        assert_eq!(skipped, json!([format!("dns.{policy}: rule-set:twin")]));
        assert_eq!(
            kept["dns"][policy],
            json!({"rule-set:lan": "1.1.1.1#RULES"})
        );
    }
}

#[test]
fn a_policy_loses_the_server_its_text_would_split() {
    let dns = json!({"nameserver-policy": {"+.a.org": "et://B, 1.1.1.1", "+.b.org": "et://A"}});
    let (kept, skipped) = follow(dns, json!({}));
    assert_eq!(skipped, json!(["dns.nameserver-policy: +.a.org: et://B"]));
    assert_eq!(
        kept["dns"]["nameserver-policy"],
        json!({"+.a.org": "1.1.1.1", "+.b.org": "et://B"})
    );
}

#[test]
fn a_field_the_core_refuses_the_config_over_is_left_out() {
    let keys = |fields: &[&str]| json!(fields);
    for (dns, skipped, left) in [
        (
            json!({
                "respect-rules": true, "ipv6": true,
                "proxy-server-nameserver": ["1.1.1.1#en0"],
                "proxy-server-nameserver-policy": {"example.com": "223.5.5.5"},
            }),
            keys(&[
                "dns.proxy-server-nameserver: 1.1.1.1#en0",
                "dns.respect-rules",
                "dns.proxy-server-nameserver-policy",
            ]),
            keys(&["ipv6"]),
        ),
        (
            json!({"respect-rules": true, "proxy-server-nameserver": []}),
            keys(&["dns.respect-rules"]),
            keys(&["proxy-server-nameserver"]),
        ),
        (
            json!({"proxy-server-nameserver-policy": {"x.+.a": "1.1.1.1"}, "proxy-server-nameserver": ["1.1.1.1"]}),
            keys(&["dns.proxy-server-nameserver-policy"]),
            keys(&["proxy-server-nameserver"]),
        ),
        (
            json!({"default-nameserver": [], "ipv6": true}),
            keys(&[]),
            keys(&["ipv6", "default-nameserver"]),
        ),
        (
            json!({"default-nameserver": ["dns.google"], "ipv6": true}),
            keys(&["dns.default-nameserver"]),
            keys(&["ipv6"]),
        ),
        (
            json!({"enable": true, "nameserver": []}),
            keys(&[]),
            keys(&["enable", "nameserver"]),
        ),
        (
            json!({"ipv6": true, "fake-ip-filter-mode": "rule", "fake-ip-filter": ["RULE-SET,gone,fake-ip"]}),
            keys(&[
                "dns.fake-ip-filter: RULE-SET,gone,fake-ip",
                "dns.fake-ip-filter-mode",
            ]),
            keys(&["ipv6"]),
        ),
        (
            json!({"enhanced-mode": "redir-host", "fake-ip-filter-mode": "rule"}),
            keys(&[]),
            keys(&["enhanced-mode", "fake-ip-filter-mode"]),
        ),
        (
            json!({"ipv6": true, "enhanced-mode": "hosts", "fake-ip-range": "198.18.0.1", "fake-ip-range6": "bad"}),
            keys(&[
                "dns.enhanced-mode",
                "dns.fake-ip-range",
                "dns.fake-ip-range6",
            ]),
            keys(&["ipv6"]),
        ),
    ] {
        let (kept, listed) = follow(dns.clone(), json!({}));
        assert_eq!(listed, skipped, "{dns}");
        assert_eq!(kept["dns-override-keys"], left, "{dns}");
        for key in skipped.as_array().unwrap() {
            let key = key.as_str().unwrap().split(['.', ':']).nth(1).unwrap();
            assert!(kept["dns"].get(key).is_none(), "{key} in {}", kept["dns"]);
        }
    }

    let (kept, listed) = follow(
        json!({"ipv6": true}),
        json!({"enable": true, "skip-src-address": ["bad"]}),
    );
    assert_eq!(listed, json!(["sniffer.skip-src-address"]));
    assert_eq!(kept["sniffer"], json!({"enable": true}));
}

#[test]
fn an_entry_naming_what_was_not_imported_goes_whole() {
    let dns = json!({
        "nameserver": ["1.1.1.1#Gone", "8.8.8.8", "9.9.9.9#en0"],
        "respect-rules": true,
        "proxy-server-nameserver": ["1.1.1.1#Gone"],
        "nameserver-policy": {"rule-set:gone": "1.1.1.1", "+.a.org": "1.1.1.1#Gone, 8.8.8.8"},
        "fake-ip-filter-mode": "rule",
        "fake-ip-filter": ["RULE-SET,gone,fake-ip", "RULE-SET,ads,real-ip"],
    });
    let sniffer = json!({"skip-domain": ["rule-set:gone"]});
    let before = overrides(&App::seeded())["sniffer"].clone();
    let (kept, skipped) = follow(dns, sniffer);
    assert_eq!(
        skipped,
        json!([
            "dns.nameserver: 1.1.1.1#Gone",
            "dns.nameserver: 9.9.9.9#en0",
            "dns.proxy-server-nameserver: 1.1.1.1#Gone",
            "dns.nameserver-policy: rule-set:gone",
            "dns.nameserver-policy: +.a.org: 1.1.1.1#Gone",
            "dns.fake-ip-filter: RULE-SET,gone,fake-ip",
            "sniffer.skip-domain: rule-set:gone",
            "dns.respect-rules",
        ])
    );
    assert_eq!(
        kept["dns"],
        json!({
            "nameserver": ["8.8.8.8"], "nameserver-policy": {"+.a.org": "8.8.8.8"},
            "fake-ip-filter-mode": "rule", "fake-ip-filter": ["RULE-SET,lan,real-ip"],
        })
    );
    let keys = [
        "nameserver",
        "nameserver-policy",
        "fake-ip-filter-mode",
        "fake-ip-filter",
    ];
    let mut held: Vec<_> = kept["dns-override-keys"].as_array().unwrap().clone();
    held.sort_by_key(|key| keys.iter().position(|known| key == known));
    assert_eq!(held, keys);
    assert_eq!(kept["sniffer"], before);
}

#[test]
fn an_import_that_cannot_be_done_leaves_everything_as_it_was() {
    let mut app = App::seeded();
    let before = app.contents();
    let mut gone = import();
    gone["profile"] = 99.into();
    app.call("profiles.import", &gone).unwrap_err();
    assert_eq!(app.contents(), before);
    let mut taken = import();
    taken["proxies"][0]["id"] = 51.into();
    app.call("profiles.import", &taken).unwrap_err();
    assert_eq!(app.contents(), before);
}

#[test]
fn a_dns_server_follows_a_group_through_names_the_core_decodes() {
    let mut app = App::seeded();
    let named_by_dns_alone = r#"DELETE FROM proxy_dialers;
         UPDATE profiles SET overrides = '{"dns": {"nameserver": ["1.1.1.1#Auto"]},
             "dns-override-keys": ["nameserver"]}' WHERE id = 3"#;
    let conn = &app.state.database.conn;
    conn.execute_batch(named_by_dns_alone).unwrap();
    for name in ["香港", "香港 2", "香港 3"] {
        let renamed = json!({"id": 24, "set": {"name": name}});
        app.call("groups.update", &renamed).unwrap();
    }
    let groups = json!({"profile": 3, "ids": [24]});
    app.call("groups.delete", &groups).unwrap();
    let profile = &app.contents()["profiles"][2];
    assert_eq!(profile["id"], 3);
    assert_eq!(
        profile["overrides"]["dns"]["nameserver"],
        json!(["1.1.1.1"])
    );
}

/// A custom profile of one group, `Pick`, that holds the app's proxy `HK`.
pub(super) fn custom(id: i64, group: i64, overrides: &Json) -> Json {
    let mut row = super::fetch::profile("");
    row["id"] = id.into();
    row["type"] = "custom".into();
    row["trust_inbounds"] = 0.into();
    row["overrides"] = overrides.clone();
    json!({
        "profiles": [row],
        "proxy_groups": [{
            "id": group, "profile_id": id, "name": "Pick", "type": "select",
            "proxies": ["HK"], "definition": {}, "order": "a0",
        }],
        "rules": [{
            "id": group, "profile_id": id, "rule_action": "MATCH", "rule_target": "Pick",
            "no_resolve": 0, "src": 0, "custom_exit": 0, "order": "a0",
        }],
    })
}

pub(super) fn node(id: i64, name: &str, port: u16) -> Json {
    let definition = json!({"name": name, "type": "socks5", "server": "192.0.2.1", "port": port});
    json!({"id": id, "definition": definition, "order": format!("a{id}")})
}

pub(super) fn dns(servers: &Json) -> Json {
    let dns = json!({"enable": true, "nameserver": servers});
    json!({"dns": dns, "dns-override-keys": ["enable", "nameserver"]})
}

#[test]
fn a_dns_exit_is_refused_a_name_the_core_would_split() {
    for (exit, method, id, path) in [
        ("HK", "proxies.update", 11, "definition/name"),
        ("Pick", "groups.update", 21, "name"),
    ] {
        let servers = json!([format!("1.1.1.1#{exit}")]);
        let mut rows = custom(1, 21, &dns(&servers));
        rows["custom_proxies"] = json!([node(11, "HK", 1)]);
        let mut app = App::holding(&rows);
        let before = app.contents();
        for name in ["HK=1", "HK&h3=true"] {
            let error = app.call(method, &json!({"id": id, "set": {path: name}}));
            let error = error.unwrap_err();
            assert_eq!(json!(error.data)["reason"], "dns_exit_unusable", "{error}");
            assert_eq!(app.contents(), before);
        }
        let set = json!({"id": id, "set": {path: "HK 1"}});
        app.call(method, &set).unwrap();
        let profile = app.loaded(1);
        assert_eq!(profile.dns.nameserver[0].proxy.as_deref(), Some("HK 1"));
    }
}

#[test]
fn a_dns_exit_after_an_escaped_separator_follows_its_name() {
    for (fragment, params) in [("h3=true%26HK", 1), ("HK", 0)] {
        let servers = json!([format!("https://1.1.1.1/dns-query#{fragment}")]);
        let mut rows = custom(1, 21, &dns(&servers));
        rows["custom_proxies"] = json!([node(11, "HK", 1)]);
        let mut app = App::holding(&rows);
        let set = json!({"id": 11, "set": {"definition/name": "HK 1"}});
        app.call("proxies.update", &set).unwrap();
        let profile = app.loaded(1);
        let server = &profile.dns.nameserver[0];
        assert_eq!(server.proxy.as_deref(), Some("HK 1"));
        assert_eq!(server.params.len(), params, "{fragment}");
    }
}

#[test]
fn a_renamed_dns_exit_leaves_no_scheme_in_the_parameters() {
    let servers = json!(["1.1.1.1#HK&x=https%3A%2F%2Fexample.com"]);
    let mut rows = custom(1, 21, &dns(&servers));
    rows["custom_proxies"] = json!([node(11, "HK", 1)]);
    let mut app = App::holding(&rows);
    let set = json!({"id": 11, "set": {"definition/name": "HK 1"}});
    app.call("proxies.update", &set).unwrap();
    let profile = app.loaded(1);
    let server = &profile.dns.nameserver[0];
    assert_eq!(server.host, "1.1.1.1");
    assert_eq!(server.proxy.as_deref(), Some("HK 1"));
    assert_eq!(server.params["x"], "https://example.com");
}

#[test]
fn a_profile_of_a_newer_type_is_not_told_as_a_file() {
    let app = App::seeded();
    let ids = || -> Vec<i64> {
        let listed = crate::listed_profiles::listed(&app.state).unwrap();
        listed.iter().map(|profile| profile.id).collect()
    };
    let before = ids();
    let newer = "UPDATE profiles SET type = 'newer' WHERE id = 2";
    assert_eq!(app.state.database.conn.execute(newer, []), Ok(1));
    let left: Vec<_> = before.into_iter().filter(|id| *id != 2).collect();
    assert_eq!(ids(), left);
}

#[test]
fn a_module_that_exits_through_a_group_follows_it_and_keeps_it_in_use() {
    let mut app = App::seeded();
    let named_by_an_exit_alone = r#"DELETE FROM proxy_dialers;
         UPDATE profiles SET exit_targets = '{"PROXY": "Auto"}' WHERE id = 3"#;
    let conn = &app.state.database.conn;
    conn.execute_batch(named_by_an_exit_alone).unwrap();
    let renamed = json!({"id": 24, "set": {"name": "Exit"}});
    app.call("groups.update", &renamed).unwrap();
    let exits = |app: &App| app.contents()["profiles"][2]["exit_targets"].clone();
    assert_eq!(exits(&app), json!({"PROXY": "Exit"}));
    let groups = json!({"profile": 3, "ids": [24]});
    app.call("groups.delete", &groups).unwrap();
    assert_eq!(exits(&app), json!({}));
}

#[test]
fn a_rename_that_is_broken_off_changes_nothing() {
    let case = golden("commands/group-rename");
    let call = &case["calls"][0];
    for step in 0.. {
        let mut app = App::seeded();
        let shown = app.shown();
        let seen = break_off(&mut app.state.database.conn, 40, step);
        let done = app.call(call["method"].as_str().unwrap(), &call["params"]);
        if seen.load(Ordering::Relaxed) <= step {
            assert!(done.is_ok() && step > 5, "{done:?} at {step}");
            break;
        }
        assert_eq!(app.contents(), golden("seed"), "{done:?} at {step}");
        assert_eq!(app.shown(), shown);
    }
}

#[test]
fn a_command_that_cannot_be_done_says_why_and_changes_nothing() {
    let before = golden("seed");
    let mut app = App::seeded();
    let shown = app.shown();
    let row = json!({"id": 60, "rule_action": "MATCH"});
    let group = |id| json!({"id": id, "name": "Twice", "type": "select", "definition": {}});
    for (method, params, kind) in [
        (
            "profiles.update",
            json!({"id": 9, "set": {"label": "x"}}),
            "not_found",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"order": 3}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"id": 3}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"nope": 3}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"label/x": 3}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"unfold_set": [3]}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"selected_map/Auto": 3}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"overrides": "{"}}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "unset": ["label"]}),
            "invalid_params",
        ),
        (
            "profiles.update",
            json!({"id": 1, "unset": ["label/x"]}),
            "invalid_params",
        ),
        (
            "profiles.create",
            json!({"row": {"id": 5, "type": "url"}}),
            "invalid_params",
        ),
        (
            "groups.update",
            json!({"id": 21, "set": {"name": "Proxy"}}),
            "conflict",
        ),
        (
            "profiles.import",
            json!({
                "profile": 2, "overrides": {}, "outbound_names": {}, "rule_set_names": {}, "groups": [group(28), group(29)], "rules": [],
                "subscriptions": [], "rule_sets": [], "proxies": [],
            }),
            "conflict",
        ),
        (
            "groups.update",
            json!({"id": 21, "set": {"type": "nope"}}),
            "invalid_params",
        ),
        (
            "rules.update",
            json!({"id": 31, "set": {"rule_action": "NOPE"}}),
            "invalid_params",
        ),
        (
            "rules.update",
            json!({"id": 31, "set": {"src": 3}}),
            "conflict",
        ),
        ("rules.move", json!({"id": 31, "after": 41}), "not_found"),
        ("rules.move", json!({"id": 99, "after": null}), "not_found"),
        (
            "rules.insert",
            json!({"profile": 9, "runs": [{"rows": [row]}]}),
            "conflict",
        ),
        (
            "rules.insert",
            json!({"profile": 2, "runs": [{"rows": [row, row]}]}),
            "conflict",
        ),
        (
            "rules.disable",
            json!({"profile": 2, "rule": 99, "disabled": true}),
            "conflict",
        ),
    ] {
        let error = match app.call(method, &params) {
            Ok(done) => panic!("{method} {params}: {done}"),
            Err(error) => error,
        };
        assert_eq!(error.data.kind(), kind, "{method} {params}: {error}");
        assert_eq!(app.contents(), before, "{method} {params}");
    }
    assert_eq!(app.shown(), shown);
    app.call("scripts.reorder", &json!({"ids": [8]})).unwrap();
    assert_eq!(app.shown()["topics"]["tables"], json!({"scripts": 1}));
}

#[test]
fn a_value_of_another_type_is_refused() {
    let mut app = App::seeded();
    let before = app.contents();
    for (method, id, column, values) in [
        ("groups.update", 21, "name", json!([5, true, [], {}])),
        ("profiles.update", 1, "url", json!([5, 1.5, false])),
        ("profiles.update", 1, "label", json!([5])),
        (
            "profiles.update",
            1,
            "script_id",
            json!(["7", 1.5, 1e30, u64::MAX, [], {}]),
        ),
        ("profiles.update", 1, "auto_update", json!(["1", 0.0])),
        ("rules.update", 31, "content", json!([5])),
    ] {
        for value in values.as_array().unwrap() {
            for edit in ["set", "expect"] {
                let params = json!({"id": id, edit: {column: value}});
                let error = app.call(method, &params).unwrap_err();
                assert_eq!(error.data.kind(), "invalid_params", "{params}: {error}");
                assert_eq!(app.contents(), before, "{params}");
            }
        }
    }
    let row = json!({
        "id": 5, "type": "url", "label": 5, "url": "", "auto_update": false,
        "auto_update_duration_millis": 0, "selected_map": {}, "unfold_set": [],
    });
    assert!(app.call("profiles.create", &json!({"row": row})).is_err());
    assert_eq!(app.contents(), before);
}

#[test]
fn every_table_a_command_reaches_is_reported() {
    let mut app = App::seeded();
    let shown = app.shown();
    assert_eq!(shown["topics"]["tables"], json!({}));
    let names = |shown: &Json| -> Vec<Json> {
        let profiles = shown["topics"]["profiles"].as_array().unwrap();
        profiles.iter().map(|row| row["label"].clone()).collect()
    };
    assert_eq!(names(&shown), ["Airport", "Mine", "Other", "Local"]);
    assert_eq!(
        shown["topics"]["profiles"][0]["selected_map"],
        json!({"Proxy": "HK", "Auto": "JP"})
    );

    app.call("profiles.delete", &json!({"id": 2})).unwrap();
    let shown = app.shown();
    assert_eq!(names(&shown), ["Airport", "Other", "Local"]);
    let reached = json!({"disabled_rules": 1, "proxy_dialers": 1, "proxy_groups": 1, "rules": 1});
    assert_eq!(shown["topics"]["tables"], reached);
}

#[test]
fn the_first_profile_is_current_until_it_is_deleted() {
    let mut app = App::seeded();
    let current = |app: &App| app.state.settings().current_profile();
    let shown = app.shown()["topics"]["profiles"].clone();
    let ids = |rows: &Json| -> Vec<i64> {
        let rows = rows.as_array().unwrap().iter();
        rows.map(|row| row["id"].as_i64().unwrap()).collect()
    };
    let seeded = ids(&shown);
    assert_eq!(current(&app), None);
    for id in [50, 51] {
        let row = json!({
            "id": id, "type": "file", "label": "New", "url": "", "auto_update": false,
            "auto_update_duration_millis": 0, "selected_map": {}, "unfold_set": [],
        });
        app.call("profiles.create", &json!({"row": row})).unwrap();
        assert_eq!(current(&app), Some(50));
    }
    for (deleted, left) in [(51, Some(50)), (50, seeded.first().copied())] {
        app.call("profiles.delete", &json!({"id": deleted}))
            .unwrap();
        assert_eq!(current(&app), left);
    }
    for (at, id) in seeded.iter().enumerate() {
        app.call("profiles.delete", &json!({"id": id})).unwrap();
        assert_eq!(current(&app), seeded.get(at + 1).copied());
    }
}

#[test]
fn only_the_icons_used_last_are_kept() {
    let app = App::seeded();
    let conn = &app.state.database.conn;
    conn.execute_batch(
        "DELETE FROM icon_records WHERE true;
         WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 1000)
         INSERT INTO icon_records (url, last_accessed) SELECT 'icon ' || i, i FROM n",
    )
    .unwrap();
    icons::used(conn, "new").unwrap();
    let kept = "SELECT count(*), min(last_accessed) FROM icon_records";
    let kept = conn.query_row(kept, [], |row| Ok((row.get(0)?, row.get(1)?)));
    assert_eq!(kept.unwrap(), (1000, 2));
}

#[test]
fn a_link_follows_the_proxy_it_goes_out_through() {
    let link = json!({"proxy": 11, "name": "Exit"});
    let mut row = super::fetch::profile("https://a.example/");
    row["overrides"] = json!({"landing-proxies": {"G": link}, "proxy-exits": {"A": link}});
    let definition = json!({"name": "Exit", "type": "socks5", "server": "192.0.2.1", "port": 1});
    let mut app = App::holding(&json!({
        "profiles": [row], "custom_proxies": [{"id": 11, "definition": definition}],
    }));
    let own = |app: &App| {
        let settings = Settings::read(&json!({}));
        let setup = Setup::read(&app.state.database.conn, settings, Some(1));
        setup.unwrap().own()
    };
    let shown = |app: &App| {
        let overrides = &app.contents()["profiles"][0]["overrides"];
        let landed = overrides["landing-proxies"]["G"]["name"].clone();
        assert_eq!(overrides["proxy-exits"]["A"]["name"], landed);
        landed
    };
    let names = json!({"names": ["Exit"]});
    assert_eq!(app.ask("proxies.users", &names).unwrap(), json!([1]));

    let mut last = own(&app);
    for (method, params, name) in [
        (
            "proxies.update",
            json!({"id": 11, "set": {"definition/port": 2}}),
            "Exit",
        ),
        (
            "proxies.update",
            json!({"id": 11, "set": {"definition/name": "Way"}}),
            "Way",
        ),
        ("proxies.delete", json!({"ids": [11]}), "Way"),
    ] {
        app.call(method, &params).unwrap();
        assert_ne!(own(&app), last, "{method} {params}");
        assert_eq!(shown(&app), name);
        last = own(&app);
    }
}

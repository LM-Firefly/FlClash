use std::collections::BTreeSet;
use std::env;
use std::fs;
use std::path::Path;
use std::sync::Mutex;

use concord_config::dns::{DnsConfig, PolicyKey};
use concord_config::keys::{dns_defaults, overlay};
use concord_config::read_document;
use serde_json::{json, Value as Json};

use super::commands::fill;
use super::{at, golden, samples};
use crate::making::{self, Files};
use crate::recipe::{texts, HostFacts, Setup};
use crate::settings::{read, Settings, OVERRIDES, REFUSED_EMPTY};
use crate::{Database, Result};

fn host(home: &Path, os: &str, case: &Json) -> HostFacts {
    let text = |key: &str| case[key].as_str().unwrap().to_owned();
    HostFacts {
        home: home.into(),
        os: os.into(),
        developer_build: case["developerBuild"] == true,
        user_agent: text("userAgent"),
        hostname: text("hostname"),
        language: text("language"),
        system_version: String::new(),
        build: String::new(),
        writes: Default::default(),
    }
}

/// What the sample's `{home}/a/b` is in `home`, written inside quotes.
fn placed(text: &str, home: &Path) -> String {
    let mut parts = text.split("{home}/");
    let mut placed = parts.next().unwrap().to_owned();
    for part in parts {
        let (path, rest) = part.split_at(part.find('"').unwrap());
        let path = path
            .split('/')
            .fold(home.to_path_buf(), |home, part| home.join(part));
        let quoted = json!(path).to_string();
        placed += quoted.trim_matches('"');
        placed += rest;
    }
    placed
}

fn first_difference(name: &str, found: &str, expected: &str) {
    if found == expected {
        return;
    }
    let same = found.bytes().zip(expected.bytes());
    let at = same.take_while(|(a, b)| a == b).count();
    let around = |text: &str| {
        let bytes = &text.as_bytes()[at.saturating_sub(120)..text.len().min(at + 120)];
        String::from_utf8_lossy(bytes).into_owned()
    };
    panic!(
        "{name} at byte {at}:\n{}\n--- not ---\n{}",
        around(found),
        around(expected)
    );
}

/// The samples are what the app made of the same rows, settings and files while
/// it made them itself, but for two numbers the writer of the Core gives an exponent.
#[tokio::test]
async fn a_recipe_is_the_one_the_app_makes() -> Result<()> {
    let mut made = 0;
    let mut warned = BTreeSet::new();
    for entry in fs::read_dir(samples("recipes")).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_stem().unwrap().to_str().unwrap();
        let case = golden(&format!("recipes/{name}"));
        let home = tempfile::tempdir().unwrap();
        fill(home.path(), &case["rows"]);
        for (path, text) in case["files"].as_object().unwrap() {
            let path = home.path().join(path);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, text.as_str().unwrap()).unwrap();
        }
        let database = Database::open(&at(home.path()))?;
        let settings = Settings::read(&case["settings"]);
        let setup = Setup::read(&database.conn, settings, case["profile"].as_i64())?;
        for (os, expected) in case["made"].as_object().unwrap() {
            let host = host(home.path(), os, &case);
            let allowed = case["tunAllowed"] == true;
            let source = setup.source(&host, None)?;
            let recipe = setup.recipe(&host, allowed, source);
            let text = |key: &str| Some(placed(expected[key].as_str()?, home.path()));
            let name = format!("{name} on {os}");
            let compose = recipe.compose(&[]);
            first_difference(&name, &compose.to_string(), &text("recipe").unwrap());
            if let Some(expected) = text("source") {
                let source = compose["source"]["path"].as_str().unwrap();
                let read = |text: &[u8]| read_document(text).unwrap().root;
                let written = read(&fs::read(source).unwrap());
                assert_eq!(written, read(expected.as_bytes()), "{name}");
            }
            warned.extend(recipe.warnings);
            made += 1;
        }
    }
    assert_eq!(made, 27);
    let expected = [
        "Dropped the dialer of JP: Back leads back to it",
        "Dropped the dialer of Loop: Pick leads back to it",
        "Dropped the dialer of Self: Self leads back to it",
        "MITM module 75: ",
        "MITM module 77: ",
    ];
    assert_eq!(warned.len(), expected.len(), "{warned:?}");
    let mut told = warned.iter().zip(expected);
    assert!(
        told.all(|(line, start)| line.starts_with(start)),
        "{warned:?}"
    );
    Ok(())
}

/// `tool/check_sent_config.dart` has the Core load these, made with a value of
/// its own for every setting. `UPDATE_STATE_SAMPLES=1` writes them again.
#[tokio::test]
async fn what_every_setting_sends_is_what_the_core_is_checked_with() -> Result<()> {
    let case = golden("sent_config/settings");
    let home = tempfile::tempdir().unwrap();
    let profile = json!({
        "id": 1,
        "type": "custom",
        "label": "",
        "url": "",
        "extend_type": "standard",
        "exit_targets": {},
        "auto_update_duration_millis": 0,
        "auto_update": 0,
        "trust_inbounds": 0,
        "selected_map": {},
        "unfold_set": [],
        "overrides": case["overrides"],
    });
    fill(home.path(), &json!({"profiles": [profile]}));
    let database = Database::open(&at(home.path()))?;
    let setup = Setup::read(&database.conn, Settings::read(&case["settings"]), Some(1))?;
    for os in ["android", "linux", "macos", "windows"] {
        let host = HostFacts {
            home: home.path().into(),
            os: os.into(),
            developer_build: false,
            user_agent: "FlClash-Test".into(),
            hostname: "device".into(),
            language: "en-US".into(),
            system_version: match os {
                "macos" => "Version 15.5 (Build 24F74)".into(),
                _ => String::new(),
            },
            build: String::new(),
            writes: Default::default(),
        };
        let source = setup.source(&host, None)?;
        let recipe = setup.recipe(&host, true, source);
        let compose = recipe.compose(&[]);
        let source = compose["source"]["path"].as_str().unwrap();
        fs::copy(samples("sent_config/source/profile.yaml"), source).unwrap();
        let read = |files: &Files, _| files.text();
        let (said, made) = making::config(&host, &recipe, &Mutex::default(), read);
        assert_eq!(said, [""; 0], "{os}");
        let made = String::from_utf8(made.unwrap()).unwrap();
        let written = made.replace(&format!("{}/", home.path().display()), "");
        let path = samples("sent_config").join(format!("{os}.yaml"));
        if env::var_os("UPDATE_STATE_SAMPLES").is_some() {
            fs::write(&path, &written).unwrap();
        }
        first_difference(os, &written, &fs::read_to_string(path).unwrap());
    }
    Ok(())
}

fn made_dns(overrides: &Json, settings: &Json) -> Json {
    made_on("macos", overrides, settings)["dns"].clone()
}

/// The config a custom profile becomes, whose DNS the Core has to take.
fn made_on(os: &str, overrides: &Json, settings: &Json) -> Json {
    let home = tempfile::tempdir().unwrap();
    let profile = |id: i64, kind: &str| {
        json!({
            "id": id, "type": kind, "label": "Mine", "url": "", "extend_type": "standard",
            "exit_targets": {}, "auto_update_duration_millis": 0, "auto_update": 0,
            "trust_inbounds": 0, "selected_map": {}, "unfold_set": [], "overrides": overrides,
        })
    };
    fill(
        home.path(),
        &json!({"profiles": [profile(1, "custom"), profile(2, "file")]}),
    );
    fs::create_dir_all(home.path().join("profiles")).unwrap();
    fs::write(
        home.path().join("profiles/2.yaml"),
        "dns: {enable: true, nameserver: [192.0.2.1]}",
    )
    .unwrap();
    let database = Database::open(&at(home.path())).unwrap();
    let id = if overrides.is_null() { 2 } else { 1 };
    let setup = Setup::read(&database.conn, Settings::read(settings), Some(id)).unwrap();
    let host = host(
        home.path(),
        os,
        &json!({"userAgent": "FlClash-Test", "hostname": "device", "language": "en-US"}),
    );
    let source = setup.source(&host, None).unwrap();
    let recipe = setup.recipe(&host, false, source);
    let read = |files: &Files, _| files.text();
    let (said, made) = making::config(&host, &recipe, &Mutex::default(), read);
    assert_eq!(said, [""; 0]);
    let made = json!(read_document(&made.unwrap()).unwrap().root);
    let whole = overlay(&dns_defaults(), made["dns"].as_object().unwrap().clone());
    for ipv6 in [true, false] {
        DnsConfig::read(&whole, ipv6).unwrap();
    }
    made
}

fn picks(dns: Json) -> Json {
    let keys: Vec<_> = dns.as_object().unwrap().keys().collect();
    json!({"dns": dns, "dns-override-keys": keys})
}

#[test]
fn a_vpn_that_refuses_ipv6_leaves_the_ipv6_of_the_core_to_the_user() {
    for (os, picked) in [
        ("ios", true),
        ("ios", false),
        ("ohos", true),
        ("ohos", false),
    ] {
        let dns = picks(json!({"enable": true, "ipv6": picked}));
        let settings = json!({
            "vpnProps": {"ipv6": false},
            "patchClashConfig": {"ipv6": true, "general-override-keys": ["ipv6"]},
        });
        let made = made_on(os, &dns, &settings);
        assert_eq!(made["dns"]["ipv6"], picked);
        assert_eq!(made["ipv6"], true, "it dials IPv6 servers");
    }
}

#[test]
fn a_custom_profile_with_dns_off_is_sent_the_built_in_dns_alone() {
    let built_in = made_dns(&json!({}), &json!({}));
    assert_eq!(built_in["enable"], true);
    assert_eq!(built_in["enhanced-mode"], "fake-ip");
    for dns in [
        json!({"nameserver": ["1.1.1.1"], "respect-rules": true}),
        json!({"enable": false, "enhanced-mode": "redir-host", "ipv6": true}),
    ] {
        assert_eq!(made_dns(&picks(dns), &json!({})), built_in);
    }
}

#[test]
fn a_custom_profile_with_dns_on_is_sent_what_it_picked_and_no_more() {
    let system = json!({"networkProps": {"appendSystemDns": true}});
    let on = json!({"enable": true});
    assert_eq!(made_dns(&picks(on.clone()), &json!({})), on);
    let mut appended = dns_defaults()["nameserver"].clone();
    appended.as_array_mut().unwrap().push("system://".into());
    assert_eq!(made_dns(&picks(on), &system)["nameserver"], appended);

    let own = json!({"enable": true, "nameserver": ["[2001:db8::1]#DIRECT"]});
    assert_eq!(made_dns(&picks(own.clone()), &json!({})), own);
    let emptied = json!({"enable": true, "nameserver": [], "default-nameserver": []});
    assert_eq!(
        made_dns(&picks(emptied), &json!({})),
        json!({"enable": true})
    );
}

/// The keys and servers are what `test/common/dns_server_test.dart` and
/// `test/models/dns_override_test.dart` hold the app to writing.
#[test]
fn a_policy_the_app_writes_reaches_the_core_whole() {
    let policy = json!({
        "+.a.example,+.b.example": "1.1.1.1#香港%2001",
        "c.example": "1.1.1.1#香港%2001, 8.8.8.8",
    });
    let picked = picks(json!({"enable": true, "nameserver-policy": policy}));
    let made = made_dns(&picked, &json!({}));
    let whole = overlay(&dns_defaults(), made.as_object().unwrap().clone());
    let read = DnsConfig::read(&whole, true).unwrap().0.nameserver_policy;
    let read = read.iter().map(|entry| {
        let exits = entry.servers.iter().map(|server| server.proxy.as_deref());
        (entry.key.clone(), exits.collect::<Vec<_>>())
    });
    let domain = |name: &str| PolicyKey::Domain(name.into());
    assert_eq!(
        read.collect::<Vec<_>>(),
        [
            (domain("+.a.example"), vec![Some("香港 01")]),
            (domain("+.b.example"), vec![Some("香港 01")]),
            (domain("c.example"), vec![Some("香港 01"), None]),
        ]
    );
}

#[test]
fn the_core_refuses_no_other_list_of_the_dns_empty() {
    let held = read(OVERRIDES, &json!({}));
    let mut refused = vec![];
    for (key, value) in held["dns"].as_object().unwrap() {
        if !value.is_array() {
            continue;
        }
        let emptied = json!({"enable": true, (key): []});
        let whole = overlay(&dns_defaults(), emptied.as_object().unwrap().clone());
        if DnsConfig::read(&whole, true).is_err() {
            refused.push(key.as_str());
        }
    }
    refused.sort();
    assert_eq!(refused, REFUSED_EMPTY);
}

#[test]
fn a_server_list_still_empty_in_the_app_overrides_is_not_sent() {
    let picked = |dns: Json| json!({"patchClashConfig": picks(dns)});
    let empty = json!({"nameserver": [], "default-nameserver": [], "ipv6": true});
    let expected = json!({"enable": true, "nameserver": ["192.0.2.1"], "ipv6": true});
    assert_eq!(made_dns(&Json::Null, &picked(empty)), expected);
    let given = made_dns(&Json::Null, &picked(json!({"nameserver": ["1.1.1.1"]})));
    assert_eq!(given["nameserver"], json!(["1.1.1.1"]));
}

/// The app reads the same samples.
#[test]
fn a_custom_profile_takes_the_proxies_the_app_says_it_does() -> Result<()> {
    for case in golden("named_proxies").as_array().unwrap() {
        let name = &case["name"];
        let home = tempfile::tempdir().unwrap();
        let mut overrides = json!({"profile-proxies": case["profile"]});
        let more = case["overrides"].as_object().into_iter().flatten();
        for (key, value) in more {
            overrides[key] = value.clone();
        }
        let profile = json!({
            "id": 1, "type": "custom", "label": "Mine", "url": "", "extend_type": "standard",
            "exit_targets": {}, "auto_update_duration_millis": 0, "auto_update": 0,
            "trust_inbounds": 0, "selected_map": {}, "unfold_set": [], "overrides": overrides,
        });
        let groups = case["groups"].as_array().unwrap().iter().zip(1..);
        let groups = groups.map(|(group, id)| {
            let mut row = group.clone();
            row["id"] = id.into();
            row["profile_id"] = 1.into();
            row
        });
        let proxies = case["proxies"].as_array().unwrap().iter().zip(1..);
        let proxies = proxies
            .map(|(proxy, id)| json!({"id": id, "definition": {"name": proxy, "type": "ss"}}));
        let targets = texts(&case["rules"]).zip(1..);
        let rules = targets.map(|(target, id)| {
            json!({
                "id": id, "profile_id": 1, "rule_action": "DOMAIN", "content": "a.example",
                "rule_target": target, "no_resolve": 0, "src": 0, "order": format!("a{id}"),
            })
        });
        let dials = case["dialers"].as_object().unwrap().iter();
        let dials = dials.map(|(id, target)| {
            let id: i64 = id.parse().unwrap();
            json!({"profile_id": 1, "proxy_id": id, "target": target})
        });
        fill(
            home.path(),
            &json!({
                "profiles": [profile],
                "proxy_groups": groups.collect::<Vec<_>>(),
                "custom_proxies": proxies.collect::<Vec<_>>(),
                "proxy_dialers": dials.collect::<Vec<_>>(),
                "rules": rules.collect::<Vec<_>>(),
            }),
        );
        let database = Database::open(&at(home.path()))?;
        let settings = Settings::read(&json!({}));
        let setup = Setup::read(&database.conn, settings, Some(1))?;
        let preview = setup.own_outbounds().unwrap().proxies;
        let preview: Vec<_> = preview.iter().map(|proxy| proxy.name.as_str()).collect();
        assert_eq!(json!(preview), case["named"], "{name}");
        let own = setup.own();
        let sent = own[1][1]["proxies"].as_array().unwrap();
        let names: Vec<_> = sent.iter().map(|proxy| &proxy["name"]).collect();
        assert_eq!(json!(names), case["named"], "{name}");
        let dialed = case["dialers"].as_object().unwrap().keys();
        let looping: Vec<_> = dialed
            .map(|id| &case["proxies"][id.parse::<usize>().unwrap() - 1])
            .filter(|dialed| {
                let proxy = sent.iter().find(|proxy| proxy["name"] == **dialed);
                proxy.is_some_and(|proxy| proxy.get("dialer-proxy").is_none())
            })
            .collect();
        assert_eq!(json!(looping), case["looping"], "{name}");
    }
    Ok(())
}

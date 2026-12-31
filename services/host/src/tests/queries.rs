use std::{env, fs};

use serde_json::{json, Value as Json};

use super::commands::App;
use super::{golden, samples};

/// `test/host/state_queries_test.dart` asks each of these and reads the answer
/// written here. `UPDATE_STATE_SAMPLES=1` writes them again.
#[test]
fn queries_answer_what_the_app_reads() {
    let mut app = App::seeded();
    let mut answers = vec![];
    for (method, params) in [
        ("dialers.list", json!({"profile": 2})),
        ("groups.count", json!({"profile": 2})),
        ("groups.list", json!({"profile": 2})),
        ("groups.names", json!({"except": 3})),
        ("groups.names", json!({})),
        ("groups.users", json!({"name": "Local"})),
        ("icon_sets.list", json!({})),
        ("icons.find", json!({"text": "example"})),
        ("icons.find", json!({"text": "nothing"})),
        ("modules.list", json!({})),
        ("overrides.names", json!({"overrides": null})),
        ("proxies.list", json!({})),
        ("proxies.users", json!({"names": ["HK"]})),
        ("rule_sets.list", json!({})),
        ("rule_sets.users", json!({"name": "ads"})),
        ("rule_sets.users", json!({"name": "lan"})),
        ("rules.added", json!({"profile": 2})),
        ("rules.disabled", json!({"profile": 2})),
        ("rules.list", json!({})),
        ("rules.list", json!({"profile": 3})),
        ("scripts.list", json!({})),
    ] {
        let answer = app.ask(method, &params);
        let answer = answer.unwrap_or_else(|error| panic!("{method}: {error}"));
        answers.push(json!({"method": method, "params": params, "answer": answer}));
    }
    let answers = Json::from(answers);
    if env::var_os("UPDATE_STATE_SAMPLES").is_some() {
        let text = serde_json::to_string_pretty(&answers).unwrap();
        fs::write(samples("queries.json"), text + "\n").unwrap();
    }
    assert_eq!(answers, golden("queries"));
}

#[test]
fn a_proxy_only_the_profile_holds_is_in_use() {
    let mut app = App::seeded();
    let proxy = json!({"id": 53, "definition": {"name": "US", "type": "socks5"}});
    let runs = json!({"runs": [{"after": 52, "rows": [proxy]}]});
    app.call("proxies.insert", &runs).unwrap();
    let asked = json!({"names": ["US"]});
    assert_eq!(app.ask("proxies.users", &asked).unwrap(), json!([]));
    let held = json!({"id": 3, "set": {"overrides/profile-proxies": [53]}});
    app.call("profiles.update", &held).unwrap();
    assert_eq!(app.ask("proxies.users", &asked).unwrap(), json!([3]));
}

#[test]
fn overrides_name_what_the_core_reads_in_the_picked_keys() {
    let mut app = App::seeded();
    let dns = json!({
        "nameserver": ["1.1.1.1", "tls://1.1.1.1#a&ecs=1.2.3.4/24&b", "1.1.1.1#Proxy%201", "1.1.1.1#"],
        "fallback": ["ts://Tail#Out", "EasyTier://net/path", "8.8.8.8#b"],
        "nameserver-policy": {
            "rule-set:a,b:c": "1.1.1.1#One, 8.8.8.8#Two",
            "Rule-Set:d:e": "1.1.1.1",
            "geosite:cn": "1.1.1.1",
        },
        "fake-ip-filter": [
            "RULE-SET,f,fake-ip",
            "AND,((RULE-SET,g),(NETWORK,UDP)),real-ip",
            "rule-set:h",
            "+.example.com",
        ],
        "fake-ip-filter-mode": "rule",
    });
    let every_key = [
        "nameserver",
        "fallback",
        "nameserver-policy",
        "fake-ip-filter",
    ];
    let servers = json!(["b", "Proxy 1", "Tail", "Out", "net", "One", "Two"]);
    for (mode, sets) in [
        (
            Some("fake-ip-filter-mode"),
            json!(["a", "b", "d:e", "f", "g"]),
        ),
        (None, json!(["a", "b", "d:e", "h"])),
    ] {
        let keys: Vec<_> = every_key.into_iter().chain(mode).collect();
        let overrides = json!({
            "dns": dns,
            "dns-override-keys": keys,
            "ntp": {"dialer-proxy": "Clock"},
            "ntp-override-keys": ["dialer-proxy"],
        });
        let named = app.ask("overrides.names", &json!({"overrides": overrides}));
        let expected = json!({"rule_sets": sets, "dns": servers, "ntp": "Clock"});
        assert_eq!(named.unwrap(), expected);
    }
    let unpicked = json!({"overrides": {"dns": dns, "ntp": {"dialer-proxy": "Clock"}}});
    let nothing = json!({"rule_sets": [], "dns": [], "ntp": null});
    assert_eq!(app.ask("overrides.names", &unpicked).unwrap(), nothing);
}

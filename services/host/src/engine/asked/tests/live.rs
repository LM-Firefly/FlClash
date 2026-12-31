//! What is switched, and what the Core that runs is asked.

use std::sync::mpsc::channel;
use std::time::Duration;

use base64::prelude::{Engine as _, BASE64_STANDARD};
use concord_config::group::GroupKind;
use concord_proto::ApiError;
use query::exits::asked;
use query::groups::SELECTS;
use query::AMBIGUOUS_NAME;
use serde_json::{json, Value as Json};
use tokio::time::{pause, resume, sleep};

use super::super::{call, Asker, IS_LATE, IS_OFF};
use crate::engine::tests::ground::{phone_with, Phone};
use crate::engine::tests::host::opened_at;
use crate::run::status::{now, CoreState};
use crate::run::tests::core::{general, until, Answer};

const SET_MODE: &str = "asked.mode.set";
const SWITCH: &str = "asked.captures.switch";
const CAPTURES: &str = "asked.captures.list";
const EXIT: &str = "asked.exit_ip";
const ROUTE: &str = "route.watch";
const SECRET: &str = "s3cret";
const DECRYPTS: &str = "/patchClashConfig/mitm/enable";
const TRUSTS: &str = "/mcp/allowEditing";

/// With a Core that is connected.
async fn phone(on: &[&str]) -> Phone {
    let home = tempfile::tempdir().unwrap();
    let (host, core) = opened_at(&home, None);
    let mut phone = phone_with((home, host, core)).await;
    for path in on {
        let edit = json!({"set": {*path: true}});
        phone.app.result("settings.edit", edit).await;
    }
    let opened = phone.engine().sources.state.run(|_| Ok(()));
    opened.await.unwrap();
    phone.engine().core.connect();
    until(|| core_of(&phone) == CoreState::Connected).await;
    phone.core.seen();
    phone
}

fn core_of(phone: &Phone) -> CoreState {
    phone.engine().sources.status.get().unwrap().status().core
}

fn settings(phone: &Phone) -> Json {
    let (settings, _) = phone.engine().sources.shown().unwrap();
    settings.json().clone()
}

async fn ask(phone: &Phone, name: &str, given: Json) -> Result<Json, ApiError> {
    call(
        phone.engine(),
        Asker::Assistant { until: None },
        name,
        given,
    )
    .await
}

async fn told(phone: &Phone, name: &str, given: Json) -> Json {
    let told = ask(phone, name, given).await;
    told.unwrap_or_else(|error| panic!("{name}: {}", error.message))
}

async fn refused(phone: &Phone, name: &str, given: Json) -> Json {
    let error = ask(phone, name, given).await.unwrap_err();
    json!(error.data)
}

fn exchange() -> Json {
    json!({
        "id": 7,
        "start": "2026-12-28T00:00:00Z",
        "duration": 5,
        "method": "GET",
        "url": format!("https://a.test/a?token={SECRET}"),
        "status": 200,
        "request-size": 1,
        "response-size": 2,
        "error": SECRET,
        "host": "a.test",
        "path": format!("/a?token={SECRET}"),
        "content-type": SECRET,
        "status-class": "2xx",
        "kind": "json",
        "proto": "HTTP/2.0",
        "ttfb": 1,
        "request-header": {},
        "response-header": {"Content-Type": ["text/plain"]},
        "actions": [],
    })
}

fn captured() -> Json {
    let mut fragment = exchange();
    fragment["path"] = format!("/b#{SECRET}").into();
    json!({
        "capturing": true, "version": 1, "oldest": 7, "held": 2, "matched": 2,
        "exchanges": [exchange(), fragment],
    })
}

#[tokio::test]
async fn without_trust_a_capture_shows_only_what_was_decided() {
    let mut phone = phone(&[]).await;
    phone.core.always("mitm.query", captured());
    let shown = told(&phone, CAPTURES, json!({})).await;
    let one = |path: &str| {
        json!({
            "id": 7, "method": "GET", "host": "a.test", "path": path, "status": 200,
            "request_size": 1, "response_size": 2, "duration": 5,
        })
    };
    assert_eq!(shown["captures"], json!([one("/a"), one("/b")]));
    assert!(!shown.to_string().contains(SECRET), "{shown}");

    let edit = json!({"set": {TRUSTS: true}});
    phone.app.result("settings.edit", edit).await;
    let shown = told(&phone, CAPTURES, json!({})).await;
    let first = &shown["captures"][0];
    assert_eq!(first["path"], exchange()["path"]);
    assert_eq!(first["url"], exchange()["url"]);
}

#[tokio::test]
async fn a_search_of_captures_needs_trust() {
    let phone = phone(&[]).await;
    let search = json!({"search": SECRET});
    let error = refused(&phone, CAPTURES, search.clone()).await;
    assert_eq!(error["reason"], IS_OFF);
    assert_eq!(phone.core.count("mitm.query"), 0);
}

#[tokio::test]
async fn a_body_is_given_as_what_it_is() {
    let phone = phone(&[TRUSTS]).await;
    phone
        .core
        .always("mitm.exchange", json!({"result": exchange()}));
    let read = |base64: bool| json!({"id": 7, "part": "response", "base64": base64});
    let plain = |bytes: &'static [u8], text| (bytes, false, "", text);
    let cases: [(&[u8], bool, &str, Option<&str>); 7] = [
        plain(b"no end of line", Some("no end of line")),
        plain(b"h\xc3", None),
        (b"h\xc3", true, "", Some("h")),
        (b"\xffh", true, "", None),
        plain(b"a\0", None),
        (b"packed", false, "br", None),
        plain(b"", None),
    ];
    for (bytes, truncated, encoding, text) in cases {
        let data = BASE64_STANDARD.encode(bytes);
        let body = json!({"data": data, "truncated": truncated, "encoding": encoding});
        phone.core.always("mitm.body", json!({"result": body}));
        let shown = told(&phone, "asked.captures.read", read(false)).await;
        assert_eq!(shown["text"].as_str(), text, "{bytes:?}");
        let is_binary = text.is_none() && !bytes.is_empty();
        assert_eq!(shown["binary"] == true, is_binary, "{bytes:?}");
        assert_eq!(shown["size"], bytes.len(), "{bytes:?}");
        if is_binary {
            let shown = told(&phone, "asked.captures.read", read(true)).await;
            assert_eq!(shown["text"], data, "{bytes:?}");
        }
    }
    for method in ["mitm.body", "mitm.exchange"] {
        phone.core.always(method, json!({"result": null}));
        let error = refused(&phone, "asked.captures.read", read(false)).await;
        assert_eq!(error["kind"], "not_found", "{method}");
    }
}

#[tokio::test]
async fn the_capture_is_not_turned_on_without_decryption() {
    let phone = phone(&[TRUSTS]).await;
    let before = settings(&phone);
    let error = refused(&phone, SWITCH, json!({"enabled": true})).await;
    assert_eq!(error["reason"], "decryption_off");
    assert_eq!(settings(&phone), before);
}

#[tokio::test]
async fn a_switch_that_waited_too_long_is_not_saved() {
    let phone = phone(&[TRUSTS, DECRYPTS]).await;
    let before = settings(&phone);
    for (name, given) in [
        (SET_MODE, json!({"mode": "global"})),
        (SWITCH, json!({"enabled": true})),
    ] {
        let (release, held) = channel::<()>();
        drop(phone.engine().sources.state.run(move |_| {
            let _ = held.recv();
            Ok(())
        }));
        let asker = Asker::Assistant {
            until: Some(now() + 100),
        };
        let waiting = async {
            sleep(Duration::from_millis(200)).await;
            drop(release);
        };
        let (answer, ()) = tokio::join!(call(phone.engine(), asker, name, given), waiting);
        let error = json!(answer.unwrap_err().data);
        assert_eq!(error["reason"], IS_LATE, "{name}");
        assert_eq!(settings(&phone), before, "{name}");
    }
    assert_eq!(phone.core.count("mitm.query"), 0);
}

#[tokio::test]
async fn a_mode_is_in_effect_once_the_core_has_it() {
    let phone = phone(&[]).await;
    let taking = async {
        until(|| settings(&phone)["patchClashConfig"]["mode"] == "global").await;
        sleep(Duration::from_millis(100)).await;
        let mut general = json!(general(1));
        general["mode"] = "global".into();
        phone.core.always("config.general", general);
    };
    let switched = told(&phone, SET_MODE, json!({"mode": "global"}));
    let (switched, ()) = tokio::join!(switched, taking);
    let wanted = json!({"saved": true, "mode": "global", "in_effect": true, "why_not": null});
    assert_eq!(switched, wanted);
}

/// What is said of a switch that is saved and not in effect.
fn why_not(switched: &Json) -> &str {
    assert_eq!(switched["saved"], true);
    assert_eq!(switched["in_effect"], false);
    switched["why_not"].as_str().unwrap()
}

#[tokio::test]
async fn what_the_core_did_not_take_is_saved_and_not_in_effect() {
    let mut phone = phone(&[TRUSTS, DECRYPTS]).await;
    let mut idle = captured();
    idle["capturing"] = false.into();
    phone.core.always("mitm.query", idle);
    for (is_silent, why) in [
        (true, "It is not known whether"),
        (false, "capturing is false"),
    ] {
        if is_silent {
            phone.core.next("mitm.query", Answer::Withheld);
        }
        // One that was answered is followed by another.
        let asked = phone.core.count("mitm.query") + if is_silent { 1 } else { 2 };
        let hurrying = async {
            until(|| phone.core.count("mitm.query") >= asked).await;
            pause();
        };
        let switched = told(&phone, SWITCH, json!({"enabled": true}));
        let (switched, ()) = tokio::join!(switched, hurrying);
        resume();
        assert!(why_not(&switched).contains(why), "{switched}");
        assert_eq!(
            settings(&phone)["patchClashConfig"]["mitm"]["capture"],
            true
        );
    }

    let engine = phone.engine().clone();
    let asker = Asker::Assistant { until: None };
    let global = json!({"mode": "global"});
    let switching = tokio::spawn(async move { call(&engine, asker, SET_MODE, global).await });
    until(|| settings(&phone)["patchClashConfig"]["mode"] == "global").await;
    let edit = json!({"set": {"/patchClashConfig/mode": "direct"}});
    phone.app.result("settings.edit", edit).await;
    let switched = switching.await.unwrap().unwrap();
    assert!(why_not(&switched).contains("changed again"), "{switched}");

    let status = phone.engine().sources.status.get().unwrap();
    status.edit(|status| status.direct = true);
    let switched = told(&phone, SET_MODE, json!({"mode": "global"})).await;
    assert!(why_not(&switched).contains("paused"), "{switched}");

    phone.core.end();
    until(|| core_of(&phone) == CoreState::Disconnected).await;
    status.edit(|status| status.direct = false);
    let switched = told(&phone, SET_MODE, json!({"mode": "rule"})).await;
    assert!(why_not(&switched).contains("not running"), "{switched}");
}

fn furnish(phone: &Phone, names: &[&str]) {
    let nodes: Vec<_> = names
        .iter()
        .map(|name| json!({"name": name, "type": "ss"}))
        .collect();
    let group = json!({
        "name": "Auto", "type": "Selector", "now": names[0], "all": names,
        "testUrl": "", "hidden": false, "icon": "", "emptyFallback": "",
    });
    let groups = json!({"order": ["Auto"], "groups": [group], "nodes": nodes});
    phone.core.always("proxy.groups", groups);
}

#[tokio::test]
async fn a_node_is_asked_for_by_the_name_the_core_has() {
    let phone = phone(&[]).await;
    let names = [1, 2].map(|key| format!("HK https://a.test/?key={SECRET}{key}"));
    let given = json!({"node": "HK https://a.test/…"});
    furnish(&phone, &[&names[0], "US"]);
    phone.core.next(ROUTE, Answer::Withheld);
    let exit = json!({
        "url": asked(String::new(), None).urls[0], "body": "ip=198.51.100.7\nloc=US\n", "delay": 1,
        "chains": [names[0]], "epoch": 1, "version": 1,
    });
    phone.core.always("probe.outboundIp", exit);
    let opening = async {
        until(|| phone.core.count(ROUTE) == 1).await;
        let stamp = json!({"epoch": 1, "version": 1, "running": true});
        phone.core.open(ROUTE, stamp);
    };
    let (found, ()) = tokio::join!(told(&phone, EXIT, given.clone()), opening);
    assert_eq!(found["ip"], "198.51.100.7");
    let seen = phone.core.seen_to("probe.outboundIp").await;
    let call = seen
        .iter()
        .find(|call| call.starts_with("probe.outboundIp"));
    assert!(call.unwrap().contains(&names[0]), "{seen:?}");

    furnish(&phone, &[&names[0], &names[1]]);
    let error = refused(&phone, EXIT, given).await;
    assert_eq!(error["reason"], AMBIGUOUS_NAME);
    assert_eq!(phone.core.count("probe.outboundIp"), 0);
}

#[tokio::test]
async fn without_trust_the_tailnet_has_no_names() {
    let mut phone = phone(&[]).await;
    let peer = |online: bool| {
        json!({
            "id": SECRET, "name": SECRET, "dnsName": SECRET, "addrs": [SECRET], "os": SECRET,
            "online": online, "exitOption": true, "lastSeen": 0, "keyExpiry": 0,
            "routes": [SECRET], "rx": 0, "tx": 0,
        })
    };
    let status = json!({
        "network": "tailscale", "state": "needsLogin", "error": SECRET,
        "login": {"state": "ready", "url": format!("https://login.test/{SECRET}")},
        "name": SECRET, "own": peer(true), "exitNode": SECRET,
        "peers": [peer(true), peer(false)],
    });
    phone.core.always("mesh.status", status);
    let name = "asked.tailnet.status";
    let shown = told(&phone, name, json!({})).await;
    let masked = json!({
        "state": "needs_login", "uses_exit_node": true, "peers_online": 1, "peers": 2,
    });
    assert_eq!(shown, masked);

    let edit = json!({"set": {TRUSTS: true}});
    phone.app.result("settings.edit", edit).await;
    let shown = told(&phone, name, json!({})).await;
    assert_eq!(shown["state"], "needs_login");
    assert_eq!(shown["login"]["state"], "ready");
    assert_eq!(shown["peers"][0]["dns_name"], SECRET);
}

#[tokio::test]
async fn what_is_to_be_done_is_asked_of_the_core() {
    let phone = phone(&[]).await;
    let close = "asked.connections.close";
    for given in [
        json!({}),
        json!({"ids": []}),
        json!({"ids": [1], "all": true}),
    ] {
        let error = refused(&phone, close, given).await;
        assert_eq!(error["kind"], "invalid_params");
    }
    let answer = json!({
        "rcode": 3, "rcodeName": "NXDOMAIN", "questions": [], "truncated": false, "recursionDesired": true,
        "recursionAvailable": true, "authenticData": false, "checkingDisabled": false,
        "answers": [
            {"name": "a.test", "rtype": 28, "typeName": "AAAA", "ttl": 60, "data": "2001:db8::1"},
        ],
        "authorities": [], "additionals": [],
    });
    phone.core.always("dns.query", answer);
    let open = [1, 2].map(|id| {
        json!({
            "id": id, "start": 1000, "network": "tcp", "sourceIp": "127.0.0.1", "sourcePort": 1,
            "destinationPort": 443, "host": "one.test", "inboundType": "tun",
            "chains": ["DIRECT"], "rule": "MATCH", "rulePayload": "", "upload": 0, "download": 0,
        })
    });
    let open = json!({"sub": 900, "snapshot": {"connections": open}});
    phone.core.always("connection.watch", open);
    assert_eq!(
        refused(&phone, close, json!({"ids": [9]})).await["reason"],
        "not_open"
    );
    let found = json!({
        "rcode": "NXDOMAIN",
        "answers": [{"name": "a.test", "type": "AAAA", "ttl": 60, "data": "2001:db8::1"}],
    });
    for (name, given, answer) in [
        (
            close,
            json!({"ids": [1, 9]}),
            json!({"asked": 2, "closed": 1, "not_open": [9]}),
        ),
        (
            close,
            json!({"all": true}),
            json!({"asked": "all", "closed": 2, "not_open": []}),
        ),
        (
            "asked.dns.query",
            json!({"name": "a.test", "type": "aaaa"}),
            found,
        ),
        ("asked.dns.clear", json!({}), json!({"cleared": true})),
    ] {
        assert_eq!(told(&phone, name, given).await, answer, "{name}");
    }
    let seen = phone.core.seen();
    let asked = ["connection.close", "dns."];
    let seen = seen
        .iter()
        .filter(|call| asked.iter().any(|of| call.starts_with(of)));
    let wanted = [
        r#"connection.close {"ids":[1,9]}"#,
        r#"connection.close {"all":true}"#,
        r#"dns.query {"name":"a.test","qtype":"AAAA"}"#,
        "dns.clearCache",
    ];
    assert_eq!(seen.collect::<Vec<_>>(), wanted);
}

#[test]
fn a_group_the_user_picks_in_is_known_by_the_name_of_the_core() {
    assert_eq!(SELECTS, GroupKind::Select.display_name());
}

#[tokio::test]
async fn without_trust_what_is_hidden_is_not_found_by_a_search() {
    let mut phone = phone(&[]).await;
    let payload = format!("https://r.test/?token={SECRET}");
    let rule = json!({"index": 0, "type": "DOMAIN", "payload": payload, "target": "Auto"});
    phone.core.always("rule.list", json!({"rules": [rule]}));
    for (is_trusted, found) in [(false, 0), (true, 1)] {
        let edit = json!({"set": {TRUSTS: is_trusted}});
        phone.app.result("settings.edit", edit).await;
        let rules = told(&phone, "query.rules", json!({"search": SECRET})).await;
        assert_eq!(rules["total"], found, "trusted: {is_trusted}");
    }
}

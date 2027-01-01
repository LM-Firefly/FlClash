use futures_util::future::join_all;
use serde_json::{json, Value as Json};
use tokio::time::{sleep, Duration};

use super::control::{app_with, call_in, App};
use super::shared::edited;
use crate::run::tests::core::{until, Answer};
use crate::settings::effects::APPLIED;
use crate::tests::fetch::profile;
use concord_proto::ApiError;

fn rows() -> Json {
    let mut profiles = [profile(""), profile("")];
    profiles[1]["id"] = 2.into();
    profiles[1]["type"] = "custom".into();
    let rule = |id: i64, profile: Json| {
        json!({
            "id": id, "profile_id": profile, "rule_action": "MATCH", "rule_target": "DIRECT",
            "no_resolve": 0, "src": 0,
        })
    };
    let mut shared = rule(3, Json::Null);
    shared["custom_exit"] = 1.into();
    shared["rule_target"] = "a".into();
    let node = |id: i64, name: &str| {
        let definition = json!({"name": name, "type": "socks5", "server": "192.0.2.1", "port": id});
        json!({"id": id, "definition": definition})
    };
    json!({
        "profiles": profiles,
        "scripts": [{"id": 1, "label": "a", "last_update_time": 1}],
        "rules": [rule(1, 1.into()), rule(2, 2.into()), shared],
        "custom_proxies": [node(1, "used"), node(2, "unused")],
        "proxy_groups": [{
            "id": 1, "profile_id": 2, "name": "Proxy", "type": "select",
            "proxies": ["used"], "use": [], "definition": {},
        }],
    })
}

fn exit_rule(exit: &str, id: i64) -> Json {
    json!({
        "id": id, "profile_id": Json::Null, "rule_action": "DOMAIN", "content": "a.example",
        "rule_target": exit, "no_resolve": 0, "src": 0, "custom_exit": 1,
    })
}

async fn running(profile: i64) -> App {
    running_on(&rows(), profile).await
}

async fn running_on(rows: &Json, profile: i64) -> App {
    let app = app_with(rows, true, || {}).await;
    app.write_profile(1, "dns: {enable: true, nameserver: [192.0.2.1]}\n");
    app.edit("/currentProfileId", profile.into()).await;
    app.call("run.apply", json!({})).await.unwrap();
    until(|| !app.status().unapplied).await;
    app.core.seen();
    app
}

async fn applies_on_leaving(app: &App) -> bool {
    app.call("run.apply_own", json!({})).await.unwrap();
    !call_in(&app.core.seen(), "config.apply").is_empty()
}

#[tokio::test]
async fn an_edit_of_what_the_config_has_of_the_profile_waits_to_be_applied() {
    let set = |id: i64, set: Json| json!({"id": id, "set": set});
    let port = |port: u16| json!({"definition/port": port});
    let target = json!({"rule_target": "REJECT"});
    let turned = |disabled: bool| json!({"profile": 1, "rule": 3, "disabled": disabled});
    let dial = json!({"profile": 2, "proxy": 1, "target": "DIRECT"});
    let picked = |dns: Json| {
        let keys: Vec<_> = dns.as_object().unwrap().keys().collect();
        json!({"overrides/dns-override-keys": keys, "overrides/dns": dns})
    };
    let (off, on) = (json!({"ipv6": true}), json!({"ipv6": true, "enable": true}));
    let unused = json!({"overrides/proxy-providers/unused": {"filter": "x"}});
    let dialer = json!({"overrides/tailscale-dialer-proxy": "DIRECT"});
    let edits = [
        (1, "rules.update", set(1, target.clone()), true),
        (1, "rules.update", set(2, target.clone()), false),
        (1, "rules.disable", turned(true), true),
        (1, "rules.disable", turned(false), true),
        (1, "profiles.update", set(1, json!({"label": "b"})), false),
        (
            1,
            "profiles.update",
            set(1, json!({"selected_map": {"a": "b"}})),
            false,
        ),
        (
            1,
            "profiles.update",
            set(1, json!({"exit_targets": {"a": "REJECT"}})),
            true,
        ),
        (2, "rules.update", set(2, target), true),
        (
            2,
            "groups.update",
            set(1, json!({"type": "url-test"})),
            true,
        ),
        (2, "proxies.update", set(1, port(8)), true),
        (2, "proxies.update", set(2, port(8)), false),
        (2, "dialers.set", dial, true),
        (2, "profiles.update", set(2, picked(off)), false),
        (2, "profiles.update", set(2, picked(on)), true),
        (2, "profiles.update", set(2, unused), false),
        (2, "profiles.update", set(2, dialer.clone()), false),
        (1, "profiles.update", set(1, dialer), false),
        (
            1,
            "profiles.update",
            set(1, json!({"exit_targets/c": "b"})),
            false,
        ),
    ];
    for profile in [1, 2] {
        let app = running(profile).await;
        for (of, name, params, expected) in &edits {
            if *of != profile {
                continue;
            }
            edited(&app, name, params.clone()).await;
            match expected {
                true => until(|| app.status().unapplied).await,
                false => sleep(Duration::from_millis(50)).await,
            }
            assert_eq!(app.status().unapplied, *expected, "{name} {params}");
            app.call("run.apply_own", json!({})).await.unwrap();
            until(|| !app.status().unapplied).await;
        }
    }
}

#[tokio::test]
async fn without_a_core_only_an_edit_is_noted() {
    let app = app_with(&rows(), true, || {}).await;
    app.edit("/currentProfileId", 1.into()).await;
    app.core.end();
    until(|| app.base.sources.relay.caller().is_none()).await;
    app.call("run.apply_own", json!({})).await.ok();
    let noted = app.status().config_edits;
    app.call("run.apply_own", json!({})).await.unwrap();
    assert_eq!(app.status().config_edits, noted);

    let edit = json!({"id": 1, "set": {"rule_target": "REJECT"}});
    edited(&app, "rules.update", edit).await;
    app.call("run.apply_own", json!({})).await.unwrap_err();
    assert_eq!(app.status().config_edits, noted + 1);
}

#[tokio::test]
async fn an_edit_taken_back_is_not_left() {
    let app = running(1).await;
    let turned = |disabled: bool| json!({"profile": 1, "rule": 3, "disabled": disabled});
    edited(&app, "rules.disable", turned(true)).await;
    until(|| app.status().unapplied).await;
    edited(&app, "rules.disable", turned(false)).await;
    until(|| !app.status().unapplied).await;
    assert!(!applies_on_leaving(&app).await);
}

#[tokio::test]
async fn what_is_back_as_it_was_is_not_left_however_it_is_stored() {
    let mut rows = rows();
    let rule = |(id, order): (i64, &str)| {
        json!({
            "id": id, "profile_id": 1, "rule_action": "DOMAIN", "content": format!("{id}.example"),
            "rule_target": "DIRECT", "no_resolve": 0, "src": 0, "order": order,
        })
    };
    rows["rules"] = [(1, "a0"), (2, "a1"), (3, "a2")].map(rule).into();
    let mut gap = rows.clone();
    gap["rules"] = [(1, "a0"), (2, "a2"), (3, "a3")].map(rule).into();
    let mut exits = rows.clone();
    exits["rules"] = [("a", 1), ("b", 2)]
        .map(|(exit, id)| exit_rule(exit, id))
        .into();
    exits["profiles"][0]["exit_targets"] = json!({"a": "REJECT", "b": "DIRECT"});
    rows["profiles"][0]["label"] = "used".into();
    rows["proxy_groups"][0]["use"] = json!(["used"]);
    let providers = json!({"used": {"filter": "x"}, "b": {"filter": "y"}});
    rows["profiles"][1]["overrides"] = json!({"proxy-providers": providers});
    let after = |id: i64, after: i64| json!({"id": id, "after": after});
    let unset = |id: i64, path: &str| json!({"id": id, "unset": [path]});
    let set = |id: i64, path: &str, to: Json| json!({"id": id, "set": {path: to}});
    let picked = |section: &str, key: &str, field: &str, to: Json| {
        let keys = format!("overrides/{section}-override-keys");
        let edit = json!({format!("overrides/{section}/{field}"): to, keys.as_str(): [key]});
        let back = set(2, &keys, json!([]));
        ("profiles.update", json!({"id": 2, "set": edit}), back)
    };
    let exit = "exit_targets/a";
    let provider = "overrides/proxy-providers/used";
    let options = providers["used"].clone();
    let http = json!({"ports": []});
    let moved = |edit: Json, back: Json| ("rules.move", edit, back);
    let updated = |edit: Json, back: Json| ("profiles.update", edit, back);
    for (rows, profile, (name, edit, back)) in [
        (&rows, 1, moved(after(3, 1), after(2, 1))),
        (&gap, 1, moved(after(2, 3), after(2, 1))),
        (
            &exits,
            1,
            updated(unset(1, exit), set(1, exit, "REJECT".into())),
        ),
        (
            &rows,
            2,
            updated(unset(2, provider), set(2, provider, options)),
        ),
        (
            &rows,
            2,
            picked("sniffer", "sniff.HTTP", "sniff/HTTP", http),
        ),
        (&rows, 2, picked("dns", "enable", "enable", true.into())),
        (&rows, 2, picked("ntp", "enable", "enable", true.into())),
        (&rows, 2, picked("tun", "mtu", "mtu", 1400.into())),
    ] {
        let app = running_on(rows, profile).await;
        edited(&app, name, edit).await;
        until(|| app.status().unapplied).await;
        edited(&app, name, back).await;
        until(|| !app.status().unapplied).await;
        assert!(!applies_on_leaving(&app).await);
    }
}

#[tokio::test]
async fn what_only_a_setting_brings_into_a_config_counts_with_it() {
    let mut rows = rows();
    rows["mitm_modules"] = json!([{"id": 1, "name": "a", "last_update_time": 1}]);
    let exits = json!({"exit_targets/c": "DIRECT"});
    let dialer = json!({"overrides/tailscale-dialer-proxy": "DIRECT"});
    for (setting, set) in [
        ("/patchClashConfig/mitm/enable", exits),
        ("/tailscale/enable", dialer),
    ] {
        for profile in [1, 2] {
            let app = running_on(&rows, profile).await;
            app.edit(setting, true.into()).await;
            app.call("run.apply", json!({})).await.unwrap();
            until(|| !app.status().unapplied).await;
            let edit = json!({"id": profile, "set": set});
            edited(&app, "profiles.update", edit).await;
            until(|| app.status().unapplied).await;
        }
    }
}

#[tokio::test]
async fn a_setting_that_makes_the_config_again_leaves_no_edit() {
    let mut rows = rows();
    rows["mitm_modules"] = json!([{"id": 1, "name": "a", "last_update_time": 1}]);
    rows["rules"][0]["rule_target"] = "TAILSCALE".into();
    for profile in [0, 1] {
        let profile = &mut rows["profiles"][profile];
        profile["exit_targets"] = json!({"c": "DIRECT"});
        profile["overrides"] = json!({
            "tailscale-dialer-proxy": "DIRECT",
            "dns": {"enable": true, "nameserver": ["192.0.2.1"]},
            "dns-override-keys": ["enable", "nameserver"],
        });
    }
    let settings = APPLIED.iter().map(|topic| match *topic {
        "/patchClashConfig" => "/patchClashConfig/mitm/enable",
        "/tailscale" => "/tailscale/enable",
        "/networkProps/appendSystemDns" => topic,
        _ => panic!("say how to change {topic}, and have it change what is of the profile"),
    });
    let cases = settings.flat_map(|setting| [(setting, 1), (setting, 2)]);
    let rows = &rows;
    let made = cases.map(|(setting, profile)| async move {
        let app = running_on(rows, profile).await;
        for on in [true, false] {
            app.core.seen();
            app.edit(setting, on.into()).await;
            app.seen_to("config.apply").await;
            app.applied().await;
            sleep(Duration::from_millis(50)).await;
            assert!(!app.status().unapplied, "{setting} {on} of {profile}");
        }
    });
    join_all(made).await;
}

#[tokio::test]
async fn the_order_of_the_name_server_policies_is_an_edit() {
    let mut rows = rows();
    let policy = json!({"a.example": "192.0.2.1", "b.example": "192.0.2.2"});
    let dns = json!({"enable": true, "nameserver-policy": policy});
    rows["profiles"][1]["overrides"] =
        json!({"dns": dns, "dns-override-keys": ["enable", "nameserver-policy"]});
    let app = running_on(&rows, 2).await;
    let swapped = json!({"b.example": "192.0.2.2", "a.example": "192.0.2.1"});
    let set = json!({"overrides/dns/nameserver-policy": swapped});
    edited(&app, "profiles.update", json!({"id": 2, "set": set})).await;
    until(|| app.status().unapplied).await;
}

#[tokio::test]
async fn what_the_core_refused_is_left_and_only_asked_again_by_the_user() {
    let app = running(1).await;
    let turned = |disabled: bool| json!({"profile": 1, "rule": 3, "disabled": disabled});
    edited(&app, "rules.disable", turned(true)).await;
    let refused = Answer::Error(ApiError::rejected("no", false));
    app.core.next("config.apply", refused);
    app.call("run.apply", json!({})).await.unwrap_err();
    app.core.seen();
    assert!(!applies_on_leaving(&app).await);
    assert!(app.status().unapplied);

    app.call("run.apply", json!({})).await.unwrap();
    assert!(!call_in(&app.core.seen(), "config.apply").is_empty());
    until(|| !app.status().unapplied).await;
}

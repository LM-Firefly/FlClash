use std::fs;
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::oneshot;
use tokio::time::{sleep, timeout};

use super::lifecycle::Cores;
use super::run::{hosted_at, mac};
use super::{helper, Fake};
use crate::engine::asked::NAMES;
use crate::engine::tests::host::device;
use crate::run::tests::core::{until, Answer};
use crate::settings::edits::Edits;
use crate::tests::commands::fill;
use crate::tests::fetch::profile;
use crate::tests::host::App;
use crate::{Device, Host};

const SECRET: &str = "s3cret";
const LINK: &str = "https://user:s3cret@sub.example.org/s3cret?key=s3cret";
const CONTENT: &str =
    "proxies: [{name: One, type: trojan, server: a.example, port: 443, password: s3cret}]\n";
const HELD: Duration = Duration::from_millis(300);

/// The command line at a host whose app has not come.
struct Bench {
    _home: TempDir,
    host: Arc<Host>,
    cores: Arc<Cores>,
    cli: App,
    base: helper::Bench,
}

fn named(id: i64, label: &str) -> Json {
    let mut row = profile(LINK);
    row["id"] = id.into();
    row["label"] = label.into();
    row["age_secret_key"] = format!("AGE-SECRET-KEY-{SECRET}").into();
    row
}

fn refusal(why: &str) -> Answer {
    Answer::Error(ApiError::rejected(why, false))
}

async fn bench(labels: &[&str]) -> Bench {
    bench_on(Fake::default(), labels).await
}

async fn bench_on(platform: Fake, labels: &[&str]) -> Bench {
    let base = helper::bench(platform);
    let installed = Device {
        developer_build: false,
        ..device("macos")
    };
    let home = tempfile::tempdir().unwrap();
    let rows: Vec<_> = (1..)
        .zip(labels)
        .map(|(id, label)| named(id, label))
        .collect();
    fs::create_dir_all(home.path().join("profiles")).unwrap();
    for id in 1..=labels.len() {
        fs::write(home.path().join(format!("profiles/{id}.yaml")), CONTENT).unwrap();
    }
    fill(home.path(), &json!({"profiles": rows}));
    let (host, cores) = hosted_at(&home, installed, &base);
    let mut bench = Bench {
        cli: App::greeted(&host).await,
        _home: home,
        host,
        cores,
        base,
    };
    bench.set("/currentProfileId", 1).await;
    bench
}

impl Bench {
    async fn set(&mut self, path: &str, value: impl Into<Json>) {
        let edit = json!({"set": {path: value.into()}});
        self.cli.result("settings.edit", edit).await;
    }

    async fn ask(&mut self, method: &str, params: Json) -> Json {
        self.cli.result(method, params).await["result"].take()
    }

    async fn refused(&mut self, method: &str, params: Json) -> Json {
        self.cli.error(method, params).await["data"].take()
    }

    async fn status(&mut self) -> Json {
        self.ask("query.status", json!({})).await
    }

    async fn settled(&mut self) -> Json {
        let settled = async {
            loop {
                let status = self.status().await;
                if status["settled"] == true {
                    return status;
                }
                sleep(Duration::from_millis(5)).await;
            }
        };
        timeout(Duration::from_secs(10), settled)
            .await
            .expect("in time")
    }

    async fn start(&mut self) -> Json {
        self.ask("run.start", json!({})).await;
        self.settled().await
    }

    async fn current(&mut self) -> Json {
        let listed = self.ask("query.profiles", json!({})).await;
        let listed = listed["profiles"].as_array().unwrap().clone();
        let current = listed
            .into_iter()
            .find(|profile| profile["current"] == true);
        current.unwrap()["id"].take()
    }

    fn count(&self, method: &str) -> usize {
        self.cores.script.count(method)
    }
}

fn connection(id: u64, upload: u64) -> Json {
    json!({
        "id": id, "start": 1000 + id, "network": "tcp", "sourceIp": "127.0.0.1", "sourcePort": 1,
        "destinationPort": 443, "host": "one.test", "inboundType": "tun", "chains": [LINK, "Auto"],
        "rule": "DOMAIN", "rulePayload": LINK, "upload": upload, "download": 0,
    })
}

fn connections(upload: u64) -> Json {
    json!({"sub": 900, "snapshot": {"connections": [connection(1, upload)]}})
}

/// Names after a link wherever a config can have one.
fn answers(bench: &Bench) {
    let group = json!({
        "name": "Auto", "type": "Selector", "now": LINK, "all": [LINK, format!("{LINK}2")],
        "testUrl": "", "hidden": false, "icon": "", "emptyFallback": "",
    });
    let nodes = json!([{"name": LINK, "type": "ss"}, {"name": format!("{LINK}2"), "type": "ss"}]);
    let rule = json!({"type": "DOMAIN", "payload": LINK, "target": LINK});
    let left = json!({"rule": "SCRIPT", "payload": LINK, "needs": ["script"]});
    let script = &bench.cores.script;
    let groups = json!({"order": ["Auto"], "groups": [group], "nodes": nodes});
    script.always("proxy.groups", groups);
    script.always("proxy.states", json!({"proxies": []}));
    script.always("rule.list", json!({"rules": [rule]}));
    script.always("connection.watch", connections(5));
    let found = json!({
        "mode": "rule", "rule": "DOMAIN", "payload": LINK, "index": 3,
        "chains": [LINK, "Auto"], "ip": "192.0.2.1", "unknown": [left],
    });
    script.always("rule.match", found);
}

#[tokio::test]
async fn the_user_is_told_a_link_whole_and_no_key_of_the_app() {
    let mut bench = bench(&[LINK, &format!("{LINK}2"), "File"]).await;
    answers(&bench);
    bench.cores.script.next("engine.start", refusal(LINK));
    let status = bench.start().await;
    assert_eq!(status["error"]["message"], LINK);
    let line = json!({"level": "info", "time": 1, "text": format!("read {LINK}")});
    bench.cli.result("records.log", line).await;

    let link = json!({"name": "sub.example.org"});
    let mut asked = vec![
        ("proxies.pick", link.clone(), true),
        ("profiles.use", link.clone(), true),
        ("profiles.refresh", link.clone(), true),
        ("query.connections", json!({}), true),
        ("query.logs", json!({}), true),
        ("query.profiles", json!({}), true),
        ("query.proxies", json!({}), true),
        ("query.requests", json!({}), true),
        ("query.route", json!({"address": "one.test"}), true),
        ("query.rules", json!({}), true),
        ("query.status", json!({}), true),
        ("query.dns", json!({}), false),
        ("query.traffic", json!({"by": "node"}), false),
        ("proxies.test", json!({}), true),
    ];
    let mut names: Vec<_> = asked.iter().map(|(name, ..)| *name).collect();
    names.push("query.profile");
    let mut all = NAMES.iter().filter(|name| !name.starts_with("asked."));
    assert!(all.all(|name| names.contains(name)), "{NAMES:?}");
    for (method, params, holds_one) in asked.drain(..) {
        let answer = bench.cli.call(method, params).await.to_string();
        assert!(!answer.contains("AGE-SECRET-KEY"), "{method}: {answer}");
        assert_eq!(answer.contains(LINK), holds_one, "{method}: {answer}");
    }
    let content = bench.ask("query.profile", json!({})).await;
    assert_eq!(
        content,
        json!({"id": "1", "name": LINK, "content": CONTENT})
    );
}

#[tokio::test]
async fn open_connections_are_as_the_core_has_them_now() {
    let mut bench = bench(&["Home"]).await;
    bench.start().await;
    for upload in [5, 70] {
        bench
            .cores
            .script
            .always("connection.watch", connections(upload));
        let listed = bench.ask("query.connections", json!({})).await;
        assert_eq!(listed["connections"][0]["upload"], upload);
        assert_eq!(listed["total"], 1);
    }
}

#[tokio::test]
async fn a_name_means_one_profile_or_none() {
    let mut bench = bench(&["Home", "Home 2", "Work", "3"]).await;
    bench.start().await;
    for (given, id) in [
        ("Home", "1"),
        ("ome 2", "2"),
        ("wor", "3"),
        ("3", "4"),
        ("2", "2"),
    ] {
        let used = bench.ask("profiles.use", json!({"name": given})).await;
        assert_eq!(used["id"], id, "{given}");
        assert_eq!(bench.current().await, id, "{given}");
    }
    let refusal = bench.refused("profiles.use", json!({"name": "home"})).await;
    assert_eq!(refusal["reason"], "ambiguous_name");
    let candidates = refusal["issues"].as_array().unwrap().iter();
    let candidates = candidates.map(|issue| (issue["message"].clone(), issue["path"].clone()));
    let fitting = [("Home", "1"), ("Home 2", "2")].map(|(name, id)| (json!(name), json!(id)));
    assert_eq!(candidates.collect::<Vec<_>>(), fitting);
    for nothing in ["away", "", " "] {
        let refusal = bench
            .refused("profiles.use", json!({"name": nothing}))
            .await;
        assert_eq!(refusal["kind"], "not_found", "{nothing:?}");
    }
    assert_eq!(bench.current().await, "2");
}

#[tokio::test]
async fn a_switch_of_profiles_answers_what_its_own_apply_came_to() {
    let mut bench = bench(&["Good", "Bad"]).await;
    let refusal_of = json!({"name": "Bad"});
    let unavailable = bench.refused("profiles.use", refusal_of.clone()).await;
    assert_eq!(unavailable["kind"], "unavailable");
    assert_eq!(
        bench.current().await,
        "1",
        "it is not written without a Core"
    );

    bench.start().await;
    let mut app = App::greeted(&bench.host).await;
    for has_app in [false, true] {
        if has_app {
            app.result("run.begin", json!({})).await;
        }
        let before = bench.count("config.apply");
        bench
            .cores
            .script
            .next("config.apply", refusal("no such cipher"));
        let refused = bench.cli.error("profiles.use", refusal_of.clone()).await;
        let message = refused["message"].as_str().unwrap();
        assert!(
            message.contains("\"Bad\" is the current profile now"),
            "{message}"
        );
        assert!(message.ends_with("no such cipher"), "{message}");
        assert_eq!(bench.current().await, "2");
        assert_eq!(bench.count("config.apply"), before + 1);
        for _ in 0..2 {
            bench.ask("profiles.use", json!({"name": "Good"})).await;
        }
        assert_eq!(bench.current().await, "1", "with an app: {has_app}");
    }
}

#[tokio::test]
async fn a_start_is_settled_once_the_core_has_answered_it() {
    let mut bench = bench(&["Home"]).await;
    bench.cores.script.next("engine.start", Answer::Withheld);
    bench.ask("run.start", json!({})).await;
    until(|| bench.count("engine.start") == 1).await;
    sleep(HELD).await;
    let status = bench.status().await;
    let shown = ["settled", "running", "ready"].map(|name| status[name] == true);
    assert_eq!(shown, [false, true, false], "{status}");
    bench
        .cores
        .script
        .release("engine.start", Answer::Result(json!({})));
    let status = bench.settled().await;
    assert_eq!(
        (&status["ready"], &status["error"]),
        (&json!(true), &Json::Null)
    );

    bench.cores.script.next("engine.stop", Answer::Withheld);
    bench.ask("run.stop", json!({})).await;
    until(|| bench.count("engine.stop") == 1).await;
    assert_eq!(bench.status().await["settled"], false);
    bench
        .cores
        .script
        .release("engine.stop", Answer::Result(json!({})));
    assert_eq!(bench.settled().await["running"], false);
}

#[tokio::test]
async fn a_tun_is_on_only_while_it_runs() {
    let mut bench = bench_on(mac(0, true), &["Home"]).await;
    bench.set("/patchClashConfig/tun/enable", true).await;
    let status = bench.start().await;
    assert_eq!(status["tun"], "on", "{status}");

    bench.ask("run.stop", json!({})).await;
    let status = bench.settled().await;
    let shown = ["running", "tun", "tun_error"].map(|name| status[name].clone());
    assert_eq!(shown, [json!(false), json!("off"), Json::Null]);
}

#[tokio::test]
async fn an_app_that_opens_later_finds_the_run_as_it_is() {
    let mut bench = bench(&["Home"]).await;
    let edits = Edits::default().set("/tailscale/enable", true);
    let set = bench.host.state.run(|state| state.edit(edits));
    set.await.unwrap();
    let status = bench.start().await;
    assert_eq!(
        (&status["running"], &status["ready"]),
        (&json!(true), &json!(true))
    );
    let mut app = App::greeted(&bench.host).await;
    let shown = app.result("state.watch", json!({"credit": 0})).await;
    let run = &shown["snapshot"]["topics"]["run"];
    assert_eq!(run["tailnet_applied"], true, "{run}");
    app.result("run.begin", json!({})).await;
    sleep(HELD).await;
    assert_eq!(bench.cores.started.load(Ordering::Relaxed), 1);
    assert_eq!(bench.count("engine.start"), 1);
    assert_eq!(bench.count("engine.stop"), 0);
    assert_eq!(bench.settled().await["started_at"], status["started_at"]);
}

#[tokio::test]
async fn a_start_that_failed_is_no_error_once_a_config_is_taken() {
    let mut bench = bench(&["Home", "Other"]).await;
    bench
        .cores
        .script
        .next("engine.start", refusal("the port is taken"));
    let status = bench.start().await;
    assert_eq!(status["error"]["message"], "the port is taken");
    assert_eq!(status["running"], false);
    bench.ask("profiles.use", json!({"name": "Other"})).await;
    assert_eq!(bench.settled().await["error"], Json::Null);
}

#[tokio::test]
async fn a_start_that_fails_during_an_apply_is_still_told_after_it() {
    let mut bench = bench(&["Home"]).await;
    bench.cores.script.next("config.apply", Answer::Withheld);
    bench
        .cores
        .script
        .next("engine.start", refusal("the port is taken"));
    bench.ask("run.start", json!({})).await;
    until(|| bench.count("engine.start") == 1).await;
    sleep(HELD).await;
    let taken = Answer::Result(json!({"warnings": []}));
    bench.cores.script.release("config.apply", taken);
    let status = bench.settled().await;
    assert_eq!(status["error"]["message"], "the port is taken");
}

#[tokio::test]
async fn a_config_that_was_refused_is_told_until_one_is_taken() {
    let mut bench = bench(&["Good", "Bad"]).await;
    bench.start().await;
    bench
        .cores
        .script
        .next("config.apply", refusal("no such cipher"));
    bench.refused("profiles.use", json!({"name": "Bad"})).await;
    bench.ask("run.stop", json!({})).await;
    bench.settled().await;
    let status = bench.start().await;
    assert_eq!(
        (&status["running"], &status["ready"]),
        (&json!(true), &json!(true))
    );
    assert_eq!(status["error"]["message"], "no such cipher");
    bench.ask("profiles.use", json!({"name": "Good"})).await;
    assert_eq!(bench.settled().await["error"], Json::Null);
}

#[tokio::test]
async fn a_route_reads_from_the_group_to_the_node() {
    let mut bench = bench(&["Home"]).await;
    answers(&bench);
    bench.start().await;
    bench.cores.script.seen();
    let found = bench
        .ask("query.route", json!({"address": "one.test"}))
        .await;
    let asked = r#"rule.match {"host":"one.test","port":443,"network":"tcp"}"#;
    assert_eq!(bench.cores.script.seen(), [asked]);
    let rule = json!({"index": 3, "type": "DOMAIN", "payload": LINK});
    let left = json!({"index": null, "type": "SCRIPT", "payload": LINK, "needs": ["script"]});
    let expected = json!({
        "host": "one.test", "port": 443, "network": "tcp", "ip": "192.0.2.1", "mode": "rule",
        "rule": rule, "chain": ["Auto", LINK], "unknown": [left],
    });
    assert_eq!(found, expected);
}

#[tokio::test]
async fn a_route_is_of_an_address_as_it_may_be_written() {
    let mut bench = bench(&["Home"]).await;
    answers(&bench);
    bench.start().await;
    for (address, host, port) in [
        (" example.org ", "example.org", 443),
        ("example.org:8443", "example.org", 8443),
        ("http://example.org/a?b#c", "example.org", 80),
        (
            "https://user:pass@a.example:8443/b?c=d@e#f",
            "a.example",
            8443,
        ),
        ("192.0.2.1:53", "192.0.2.1", 53),
        ("2001:db8::1", "2001:db8::1", 443),
        ("[2001:db8::1]:53", "2001:db8::1", 53),
        ("http://[2001:db8::1]/", "2001:db8::1", 80),
    ] {
        let found = bench.ask("query.route", json!({"address": address})).await;
        let found = (&found["host"], &found["port"]);
        assert_eq!(found, (&json!(host), &json!(port)), "{address}");
    }
    for address in ["example.org:x", "https://", ""] {
        let refused = bench.refused("query.route", json!({"address": address}));
        assert_eq!(refused.await["reason"], "invalid_address", "{address}");
    }
}

fn root(times: usize) -> Fake {
    let stats = (0..times).map(|_| "root:admin -rwsr-x---");
    stats.fold(Fake::default(), |mac, stat| mac.answers("stat", 0, stat))
}

impl Bench {
    async fn setting(&mut self, path: &str) -> Json {
        let watched = self.cli.result("state.watch", json!({"credit": 0})).await;
        let topics = &watched["snapshot"]["topics"];
        topics.pointer(path).cloned().unwrap_or_default()
    }
}

#[tokio::test]
async fn a_tun_without_the_rights_is_refused_and_stays_off() {
    let mut bench = bench(&["Home"]).await;
    bench.start().await;
    let refused = bench.refused("asked.tun.switch", json!({"enabled": true}));
    assert_eq!(refused.await["reason"], "not_authorized");
    assert_eq!(bench.setting("/patchClashConfig/tun/enable").await, false);
    assert_eq!(bench.status().await["tun"], "off");
}

#[tokio::test]
async fn a_tun_is_turned_on_and_off() {
    let mut bench = bench_on(root(20), &["Home"]).await;
    bench.start().await;
    for (enabled, state) in [(true, "on"), (false, "off")] {
        let turned = bench.ask("asked.tun.switch", json!({"enabled": enabled}));
        let turned = turned.await;
        assert_eq!(
            (&turned["tun"], &turned["in_effect"]),
            (&json!(state), &json!(true))
        );
        assert_eq!(bench.setting("/patchClashConfig/tun/enable").await, enabled);
        assert_eq!(bench.status().await["tun"], state);
    }
}

#[tokio::test]
async fn a_system_proxy_that_is_not_cleared_is_not_said_to_be_off() {
    let mut bench = bench(&["Home"]).await;
    bench.start().await;
    let platform = bench.base.platform.clone();
    let turned = |enabled: bool| json!({"enabled": enabled});
    let on = bench.ask("asked.system_proxy.switch", turned(true)).await;
    assert_eq!(on["in_effect"], true, "{on}");
    let (end, ended) = oneshot::channel();
    lock(&platform.changes).push_back(ended);
    end.send(Err("busy".to_owned().into())).unwrap();
    let error = bench.refused("asked.system_proxy.switch", turned(false));
    assert_eq!(error.await["reason"], "not_switched");
    assert_eq!(bench.setting("/networkProps/systemProxy").await, false);
    let off = bench.ask("asked.system_proxy.switch", turned(false)).await;
    assert_eq!(off["in_effect"], true, "{off}");
    let changes = lock(&platform.proxies).clone();
    assert_eq!(changes[changes.len() - 2..], ["cleared", "cleared"]);
}

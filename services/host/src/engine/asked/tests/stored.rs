//! The profiles, scripts, nodes, groups and rule sets, and what others change of them meanwhile.

use std::collections::BTreeSet;
use std::fs;
use std::future::Future;
use std::path::PathBuf;
use std::sync::mpsc::channel;
use std::thread;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use serde_json::value::to_raw_value;
use serde_json::{json, Map, Value as Json};
use tokio::time::{advance, pause, resume, sleep};

use crate::engine::asked::{call, Answer, Asker};
use crate::engine::tests::ground::{phone_with, Phone};
use crate::engine::tests::host::opened_at;
use crate::files::{resolve, script_entry};
use crate::methods::{self, Method};
use crate::recipe;
use crate::rows;
use crate::run::tests::core;
use crate::schema::TABLES;
use crate::settings::edits::Edits;
use crate::state::State;
use crate::tests::commands::fill;
use crate::tests::fetch::profile;
use crate::Result;

const TEXT: &str = "proxies:\n  - {name: a, type: socks5, server: 192.0.2.1, port: 1080}\n";
const SCRIPT: &str = "const main = (config) => config;";
/// Longer than what is asked for takes to come to its next turn of the state.
const QUEUED: Duration = Duration::from_millis(200);

const EDIT: &str = "asked.items.edit";

struct Bench {
    phone: Phone,
}

fn node(id: i64, name: &str) -> Json {
    let definition = json!({
        "name": name, "type": "socks5", "server": "192.0.2.1", "port": 1080,
        "username": "me", "password": "s3cr3t",
    });
    json!({"id": id, "definition": definition})
}

fn group(id: i64, profile: i64, name: &str, proxies: &[&str]) -> Json {
    json!({
        "id": id, "profile_id": profile, "name": name, "type": "select", "proxies": proxies,
        "definition": {},
    })
}

fn rule(id: i64, target: &str) -> Json {
    json!({
        "id": id, "rule_action": "DOMAIN", "content": "a.test", "rule_target": target,
        "no_resolve": 0, "src": 0,
    })
}

/// "Home" runs a script, "Mine" and "Other" are custom, and "Later" was never downloaded.
fn stored() -> Json {
    let all = [
        (1, "Home", "url"),
        (2, "Work", "url"),
        (3, "Mine", "custom"),
        (4, "Other", "custom"),
        (5, "Later", "url"),
    ];
    let profiles = all.map(|(id, label, kind)| {
        let mut row = profile("");
        (row["id"], row["label"], row["type"]) = (id.into(), label.into(), kind.into());
        if id == 1 {
            row["script_id"] = 9.into();
        }
        row
    });
    let script = |id, label| json!({"id": id, "label": label, "last_update_time": 1});
    json!({
        "profiles": profiles,
        "scripts": [script(9, "Nine"), script(10, "Ten")],
        "custom_proxies": [node(11, "Tokyo"), node(12, "Osaka"), node(13, "Same")],
        "proxy_groups": [
            group(31, 3, "Auto", &["Tokyo"]), group(32, 3, "Spare", &["DIRECT"]),
            group(41, 4, "Far", &["DIRECT"]), group(42, 4, "Same", &["DIRECT"]),
        ],
    })
}

async fn bench() -> Bench {
    bench_with(json!({})).await
}

async fn bench_with(more: Json) -> Bench {
    let home = tempfile::tempdir().unwrap();
    fs::create_dir_all(home.path().join("profiles")).unwrap();
    for id in [1, 2] {
        fs::write(home.path().join(format!("profiles/{id}.yaml")), TEXT).unwrap();
    }
    for id in [9, 10] {
        let file = resolve(home.path(), &script_entry(id));
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, SCRIPT).unwrap();
    }
    fill(home.path(), &stored());
    fill(home.path(), &more);
    let (host, core) = opened_at(&home, None);
    let bench = Bench {
        phone: phone_with((home, host, core)).await,
    };
    // Nothing is shown of the settings until the state is open.
    bench.turn(|_| ()).await;
    bench
}

/// What the app does when the user changes something in it.
fn command(name: &'static str, params: Json) -> impl FnOnce(&mut State) + Send + 'static {
    move |state| {
        let Some(Method::Command(run)) = methods::find(name) else {
            panic!("{name} is no command");
        };
        let params = to_raw_value(&params).unwrap();
        state.run(|state| run(state, Some(&params))).unwrap();
    }
}

fn adds_rule(target: &str) -> impl FnOnce(&mut State) + Send + 'static {
    let runs = json!([{"after": null, "rows": [rule(71, target)]}]);
    command("rules.insert", json!({"profile": 3, "runs": runs}))
}

/// `reason` of a refusal, or the state of a conflict.
fn why(answer: Answer<Json>) -> String {
    let error = answer.expect_err("a refusal");
    match error.data {
        ErrorData::Rejected {
            reason: Some(why), ..
        }
        | ErrorData::Conflict { state: Some(why) } => why,
        _ => error.message,
    }
}

impl Bench {
    fn file(&self, entry: &str) -> PathBuf {
        resolve(self.phone.home.path(), entry)
    }

    async fn ask(&self, name: &str, given: Json) -> Answer<Json> {
        call(self.phone.engine(), Asker::Owner, name, given).await
    }

    async fn item(&self, kind: &str, name: &str) -> Json {
        let given = json!({"kind": kind, "name": name});
        self.ask("asked.items.list", given).await.unwrap()
    }

    async fn turn(&self, does: impl FnOnce(&mut State) + Send + 'static) {
        let done = self.phone.engine().sources.state.run(|state| {
            does(state);
            Ok(())
        });
        done.await.unwrap();
    }

    async fn rows(&self) -> Json {
        let read = self.phone.engine().sources.state.run(|state| {
            let conn = &state.database.conn;
            let all = TABLES.into_iter().map(|table| {
                let rows = recipe::rows(rows::read(conn, table, "", [])?);
                Ok((table.name.to_owned(), rows.into()))
            });
            Ok(all.collect::<Result<Map<_, _>>>()?)
        });
        read.await.unwrap().into()
    }

    /// Has `meanwhile` come after the `turns`th turn of the state the call takes, once it has
    /// done all it does before its next one.
    fn raced(
        &self,
        turns: usize,
        name: &'static str,
        given: Json,
        meanwhile: impl FnOnce(&mut State) + Send + 'static,
    ) -> impl Future<Output = Answer<Json>> {
        let engine = self.phone.engine().clone();
        async move {
            let state = engine.sources.state.clone();
            let hold = || {
                let (release, held) = channel::<()>();
                drop(state.run(move |_| Ok(held.recv().is_ok())));
                release
            };
            let mut release = hold();
            let asked = tokio::spawn(async move { call(&engine, Asker::Owner, name, given).await });
            for _ in 1..turns {
                sleep(QUEUED).await;
                let next = hold();
                release.send(()).unwrap();
                release = next;
            }
            sleep(QUEUED).await;
            drop(state.run(|state| {
                thread::sleep(QUEUED);
                meanwhile(state);
                Ok(())
            }));
            release.send(()).unwrap();
            asked.await.unwrap()
        }
    }
}

type Meanwhile = Box<dyn FnOnce(&mut State) + Send>;

#[tokio::test]
async fn a_group_goes_only_as_it_was_read() {
    let delete = json!({"kind": "group", "action": "delete", "name": "Auto", "profile": "Mine"});
    let changes: [fn() -> Meanwhile; 3] = [
        || Box::new(adds_rule("Auto")),
        || {
            let dial = json!({"profile": 3, "proxy": 12, "target": "Auto"});
            Box::new(command("dialers.set", dial))
        },
        || {
            let set = json!({"overrides/tailscale-dialer-proxy": "Auto"});
            Box::new(command("profiles.update", json!({"id": 3, "set": set})))
        },
    ];
    for (index, change) in changes.into_iter().enumerate() {
        let bench = bench().await;
        let mut given = delete.clone();
        given["version"] = bench.item("profile", "Mine").await["version"].take();
        bench.turn(change()).await;
        let changed = bench.rows().await;
        assert_eq!(why(bench.ask(EDIT, given).await), "stale", "{index}");
        assert_eq!(bench.rows().await, changed, "{index}");
    }
    let bench = bench().await;
    let raced = bench.raced(2, EDIT, delete, adds_rule("Auto")).await;
    assert_eq!(why(raced), "stale");
    let left = bench.rows().await;
    assert_eq!(left["rules"][0]["rule_target"], "Auto");
    assert_eq!(left["proxy_groups"][0]["name"], "Auto");
}

#[tokio::test]
async fn a_profile_goes_or_takes_a_script_only_as_it_was_read() {
    for change in ["rule", "script", "text"] {
        let bench = bench().await;
        let version = bench.item("profile", "Work").await["version"].take();
        match change {
            "rule" => {
                let runs = json!([{"after": null, "rows": [rule(71, "DIRECT")]}]);
                let insert = json!({"profile": 2, "runs": runs});
                bench.turn(command("rules.insert", insert)).await;
            }
            "script" => {
                let update = json!({"id": 2, "set": {"script_id": 9}});
                bench.turn(command("profiles.update", update)).await;
            }
            _ => {
                let file = bench.file("profiles/2.yaml");
                let modified = fs::metadata(&file).unwrap().modified().unwrap();
                fs::write(&file, TEXT.replace("1080", "1081")).unwrap();
                let file = fs::File::options().write(true).open(file).unwrap();
                file.set_modified(modified).unwrap();
            }
        }
        let changed = bench.rows().await;
        let delete = json!({"name": "Work", "version": version});
        let take = json!({
            "kind": "script", "action": "use", "name": "Ten", "profile": "Work",
            "version": version,
        });
        for (name, given) in [("asked.profiles.delete", delete), (EDIT, take)] {
            assert_eq!(why(bench.ask(name, given).await), "stale", "{change}");
            assert_eq!(bench.rows().await, changed, "{change}");
        }
        assert!(bench.file("profiles/2.yaml").exists());
    }
}

#[tokio::test]
async fn whatever_goes_with_a_profile_is_in_its_version() {
    let bench = bench_with(json!({"rules": [rule(70, "DIRECT")]})).await;
    let goes_with_it = TABLES.iter().filter(|table| {
        let mut columns = table.columns.iter();
        columns.any(|(_, of)| of.contains("REFERENCES profiles (id) ON DELETE CASCADE"))
    });
    for table in goes_with_it {
        let add = match table.name {
            "rules" => "(id, profile_id, rule_action) VALUES (72, 3, 'MATCH')",
            "disabled_rules" => "(profile_id, rule_id) VALUES (3, 70)",
            "proxy_groups" => "(id, profile_id, name, type) VALUES (33, 3, 'New', 'select')",
            "proxy_dialers" => "(profile_id, proxy_id, target) VALUES (3, 11, 'DIRECT')",
            other => panic!("{other} is not in the version yet"),
        };
        let before = bench.item("profile", "Mine").await["version"].take();
        let sql = format!("INSERT INTO {} {add}", table.name);
        bench
            .turn(move |state| assert_eq!(state.database.conn.execute(&sql, []), Ok(1)))
            .await;
        let after = bench.item("profile", "Mine").await["version"].take();
        assert_ne!(before, after, "{}", table.name);
    }
}

#[tokio::test]
async fn a_group_that_would_not_load_is_not_saved() {
    let bench = bench().await;
    let before = bench.rows().await;
    for content in [
        r#"{"name": "Auto", "type": "select", "proxies": ["Nowhere"]}"#,
        r#"{"name": "Auto", "type": "select", "proxies": ["Tokyo"], "colour": "red"}"#,
        r#"{"name": "Auto", "type": "select", "proxies": ["Tokyo"], "rules": ["MATCH,DIRECT"]}"#,
        "name: Auto\ntype: select\nproxies: [Tokyo]\nrules:\n  - MATCH,DIRECT\n",
    ] {
        let given = json!({
            "kind": "group", "action": "change", "name": "Auto", "profile": "Mine",
            "content": content,
        });
        assert!(bench.ask(EDIT, given).await.is_err(), "{content}");
        assert_eq!(bench.rows().await, before, "{content}");
    }
}

#[tokio::test]
async fn a_trial_leaves_nothing_behind() {
    let bench = bench().await;
    let before = bench.rows().await;
    bench
        .turn(|state| {
            let tried = state.tried(|tx| Ok(tx.execute("DELETE FROM proxy_groups", [])?));
            assert_eq!(tried.unwrap(), 4);
        })
        .await;
    assert_eq!(bench.rows().await, before);
}

#[tokio::test]
async fn what_others_use_is_not_deleted() {
    let node = |name: &str| json!({"kind": "node", "action": "delete", "name": name});
    let takes = |set: Json| command("groups.update", json!({"id": 32, "set": set}));
    let bench = bench().await;
    let before = bench.rows().await;
    assert_eq!(why(bench.ask(EDIT, node("Tokyo")).await), "in_use");
    assert_eq!(bench.rows().await, before);
    let takes_osaka = takes(json!({"proxies": ["Osaka"]}));
    let raced = bench.raced(1, EDIT, node("Osaka"), takes_osaka).await;
    assert_eq!(why(raced), "in_use");
    assert_eq!(
        bench.rows().await["custom_proxies"],
        before["custom_proxies"]
    );

    let delete = json!({"name": "Work"});
    let takes_work = takes(json!({"use": ["Work"]}));
    let raced = bench.raced(2, "asked.profiles.delete", delete, takes_work);
    assert_eq!(why(raced.await), "in_use");
    let left = bench.rows().await;
    assert_eq!(left["profiles"].as_array().unwrap().len(), 5);
    assert!(bench.file("profiles/2.yaml").exists());
}

#[tokio::test]
async fn a_script_is_taken_only_as_it_was_tried() {
    let take = json!({"kind": "script", "action": "use", "name": "Ten", "profile": "Work"});
    for is_deleted in [true, false] {
        let bench = bench().await;
        let file = bench.file(&script_entry(10));
        let raced = bench.raced(2, EDIT, take.clone(), move |state| match is_deleted {
            true => command("scripts.delete", json!({"id": 10}))(state),
            false => fs::write(file, format!("{SCRIPT}\n")).unwrap(),
        });
        assert_eq!(why(raced.await), "stale", "{is_deleted}");
        let left = bench.rows().await;
        assert_eq!(left["profiles"][1]["script_id"], Json::Null);
    }
    let bench = bench().await;
    let stop = json!({"kind": "script", "action": "stop_using", "profile": "Home"});
    let file = bench.file(&script_entry(9));
    let rewrites = move |_: &mut State| fs::write(file, "throw 1;").unwrap();
    let stopped = bench.raced(2, EDIT, stop, rewrites).await.unwrap();
    assert_eq!(
        (&stopped["name"], &stopped["was"]),
        (&Json::Null, &json!("Nine"))
    );
    let left = bench.rows().await;
    assert_eq!(left["profiles"][0]["script_id"], Json::Null);
}

#[tokio::test]
async fn a_name_stands_for_one_outbound() {
    let of_node = |name: &str| {
        let node = json!({"name": name, "type": "socks5", "server": "192.0.2.1", "port": 1});
        node.to_string()
    };
    let of_group = |name: &str| {
        let group = json!({"name": name, "type": "select", "proxies": ["DIRECT"]});
        group.to_string()
    };
    let add_node = |name| json!({"kind": "node", "action": "add", "content": of_node(name)});
    let add_group = |name| {
        json!({
            "kind": "group", "action": "add", "profile": "Mine", "content": of_group(name),
        })
    };
    let change = |mut given: Json, name: &str| {
        (given["action"], given["name"]) = ("change".into(), name.into());
        given
    };
    let bench = bench().await;
    let before = bench.rows().await;
    for (given, expected) in [
        (add_node("Osaka"), "name_taken"),
        (add_node("Far"), "name_taken"),
        (change(add_node("Tokyo"), "Osaka"), "name_taken"),
        (change(add_node("Far"), "Osaka"), "name_taken"),
        (add_group("Tokyo"), "name_taken"),
        (add_group("Osaka"), "name_taken"),
        (add_group("Spare"), "name_taken"),
        (change(add_group("Tokyo"), "Auto"), "name_taken"),
        (change(add_group("Osaka"), "Auto"), "name_taken"),
        (change(add_group("Spare"), "Auto"), "name_taken"),
        (add_node("DIRECT"), "refused"),
        (add_node("GLOBAL"), "refused"),
        (add_group("DIRECT"), "refused"),
    ] {
        assert_eq!(
            why(bench.ask(EDIT, given.clone()).await),
            expected,
            "{given}"
        );
        assert_eq!(bench.rows().await, before, "{given}");
    }

    let mut new = group(43, 4, "New", &["DIRECT"]);
    new.as_object_mut().unwrap().remove("profile_id");
    let runs = json!([{"after": null, "rows": [new]}]);
    let takes_it = command("groups.insert", json!({"profile": 4, "runs": runs}));
    let raced = bench.raced(1, EDIT, add_node("New"), takes_it).await;
    assert_eq!(why(raced), "name_taken");
    let runs = json!([{"after": null, "rows": [node(14, "Newer")]}]);
    let takes_it = command("proxies.insert", json!({"runs": runs}));
    let raced = bench.raced(2, EDIT, add_group("Newer"), takes_it).await;
    assert_eq!(why(raced), "name_taken");

    bench.ask(EDIT, add_group("GLOBAL")).await.unwrap();
    // A name that two had before does not keep either from being changed.
    bench
        .ask(EDIT, change(add_node("Same"), "Same"))
        .await
        .unwrap();
    let mut same = change(add_group("Same"), "Same");
    same["profile"] = "Other".into();
    bench.ask(EDIT, same).await.unwrap();
}

#[tokio::test]
async fn what_is_named_is_still_there_once_it_is_saved() {
    let goes = || command("proxies.delete", json!({"ids": [12]}));
    let given = json!({"scope": "profile", "profile": "Mine", "rule": "DOMAIN,a.test,Osaka"});
    let bench = bench_with(json!({"proxy_groups": [group(33, 3, "All", &["Osaka"])]})).await;
    let raced = bench.raced(4, "asked.rules.add", given, goes()).await;
    assert_eq!(why(raced), "stale");
    assert_eq!(bench.rows().await["rules"], json!([]));

    let bench = self::bench().await;
    let content = r#"{"name": "New", "type": "select", "proxies": ["Osaka"]}"#;
    let given = json!({
        "kind": "group", "action": "add", "profile": "Mine", "content": content,
    });
    let raced = bench.raced(2, EDIT, given, goes()).await;
    assert_eq!(why(raced), "stale");
    let left = bench.rows().await;
    assert_eq!(left["proxy_groups"].as_array().unwrap().len(), 4);
}

#[tokio::test]
async fn what_went_with_a_group_is_told() {
    let bench = bench_with(json!({
        "proxy_groups": [group(33, 3, "Only", &["Auto"])],
        "rules": [
            {"id": 71, "profile_id": 3, "rule_action": "DOMAIN", "content": "a.test",
             "rule_target": "Auto"},
            {"id": 72, "profile_id": 3, "rule_action": "DOMAIN", "content": "b.test",
             "rule_target": "Only"},
            {"id": 73, "profile_id": 3, "rule_action": "MATCH", "rule_target": "Spare"},
        ],
        "proxy_dialers": [{"profile_id": 3, "proxy_id": 11, "target": "Only"}],
    }))
    .await;
    let ids = |rows: &Json, table: &str| -> BTreeSet<i64> {
        let rows = rows[table].as_array().unwrap().iter();
        rows.map(|row| row["id"].as_i64().unwrap()).collect()
    };
    let before = bench.rows().await;
    let delete = json!({"kind": "group", "action": "delete", "name": "Auto", "profile": "Mine"});
    let renames = command(
        "profiles.update",
        json!({"id": 2, "set": {"label": "Office"}}),
    );
    let raced = bench.raced(2, EDIT, delete.clone(), renames).await;
    assert_eq!(why(raced), "stale", "another gives the nodes now");
    let answer = bench.ask(EDIT, delete).await.unwrap();
    let told = json!({
        "groups": ["Only"], "rules": ["DOMAIN,a.test,Auto", "DOMAIN,b.test,Only"],
        "fronts": ["Tokyo"],
    });
    assert_eq!(answer["also_deleted"], told);
    let after = bench.rows().await;
    let gone = |table| &ids(&before, table) - &ids(&after, table);
    assert_eq!(gone("proxy_groups"), BTreeSet::from([31, 33]));
    assert_eq!(gone("rules"), BTreeSet::from([71, 72]));
    assert_eq!(after["proxy_dialers"], json!([]));
}

#[tokio::test]
async fn every_profile_has_a_version_that_stays() {
    let bench = bench().await;
    for name in ["Mine", "Later"] {
        let first = bench.item("profile", name).await["version"].take();
        assert!(first.is_string(), "{name}");
        // As when the config of a custom one is made again.
        if name == "Mine" {
            fs::write(bench.file("profiles/3.yaml"), "mode: rule\n").unwrap();
        }
        assert_eq!(
            bench.item("profile", name).await["version"],
            first,
            "{name}"
        );
    }
}

#[tokio::test]
async fn a_group_written_back_as_it_was_read_is_the_same() {
    let mut rich = group(33, 3, "Rich", &["Tokyo", "Spare"]);
    rich["definition"] = json!({
        "url": "http://a.test/", "interval": 300, "tolerance": 50, "include-all-proxies": true,
        "hidden": true, "strategy": "round-robin",
    });
    let bench = bench_with(json!({"proxy_groups": [rich]})).await;
    let before = bench.rows().await;
    let of = json!({"kind": "group", "name": "Rich", "profile": "Mine"});
    let text = bench.ask("asked.items.list", of).await.unwrap()["text"].take();
    let given = json!({
        "kind": "group", "action": "change", "name": "Rich", "profile": "Mine", "content": text,
    });
    bench.ask(EDIT, given).await.unwrap();
    assert_eq!(bench.rows().await, before);
}

#[tokio::test]
async fn without_trust_neither_scripts_nor_passwords_are_shown() {
    let bench = bench().await;
    let asker = Asker::Assistant { until: None };
    for (kind, name) in [("script", "Nine"), ("node", "Tokyo"), ("profile", "Home")] {
        let given = json!({"kind": kind, "name": name});
        let shown = call(bench.phone.engine(), asker, "asked.items.list", given).await;
        let shown = shown.unwrap().to_string();
        assert!(shown.contains(name), "{shown}");
        for secret in ["s3cr3t", "config =>", "(config)", "version"] {
            assert!(!shown.contains(secret), "{kind} shows {secret}: {shown}");
        }
    }
    let shown = bench.item("node", "Tokyo").await.to_string();
    assert!(shown.contains("s3cr3t"), "the user sees all: {shown}");
}

#[tokio::test]
async fn a_node_keeps_all_that_was_written() {
    let bench = bench().await;
    let content = "name: New\ntype: socks5\nserver: &at 192.0.2.7\nport: 1080\n";
    let given = json!({"kind": "node", "action": "add", "content": content});
    bench.ask(EDIT, given).await.unwrap();
    let nodes = bench.rows().await["custom_proxies"].take();
    let nodes = nodes.as_array().unwrap().iter();
    let mut new = nodes.filter(|node| node["definition"]["name"] == "New");
    assert_eq!(new.next().unwrap()["definition"]["server"], "192.0.2.7");
    let given = json!({
        "kind": "node", "action": "add",
        "content": format!("{}rules:\n  - MATCH,DIRECT\n", content.replace("New", "Newer")),
    });
    assert_eq!(why(bench.ask(EDIT, given).await), "refused");
}

#[tokio::test]
async fn a_list_of_nodes_tells_who_uses_each() {
    let bench = bench().await;
    let link = json!({"proxy": 12, "name": "Osaka"});
    let set = json!({"overrides/proxy-exits": {"a": link}});
    let links = command("profiles.update", json!({"id": 1, "set": set}));
    bench.turn(links).await;
    let mut listed = bench
        .ask("asked.items.list", json!({"kind": "node"}))
        .await
        .unwrap();
    let nodes = listed["items"].as_array_mut().unwrap().iter_mut();
    let users: Vec<_> = nodes.map(|node| node["used_by"].take()).collect();
    // "Other" means its own group by the name that a node has too.
    assert_eq!(users, [json!(["Mine"]), json!(["Home"]), json!([])]);
}

fn core_set(name: &str) -> Json {
    json!({
        "name": name, "type": "rule", "vehicleType": "HTTP", "count": 1, "path": "",
        "behavior": "domain", "format": "yaml",
    })
}

/// "Mine" runs, with the app's rule set "ads" in it. The Core has "own" from it besides.
async fn running() -> Bench {
    let mut rule = rule(71, "DIRECT");
    (rule["rule_action"], rule["rule_provider"]) = ("RULE_SET".into(), "ads".into());
    rule["profile_id"] = 3.into();
    let set = json!({
        "id": 51, "kind": "rule", "label": "ads", "url": "", "behavior": "domain", "format": "yaml",
    });
    let mut bench = bench_with(json!({"rules": [rule], "clash_providers": [set]})).await;
    let core = bench.phone.core.clone();
    let web = core.web();
    core.serve("payload:\n  - a.test\n");
    core.listens_at(web);
    core.always(
        "provider.list",
        json!({"providers": [core_set("ads"), core_set("own")]}),
    );
    core.always(
        "ruleSet.inspect",
        json!({"behavior": "domain", "format": "yaml"}),
    );
    bench
        .turn(move |state| {
            let url = format!("http://127.0.0.1:{web}/sets.test/ads.yaml");
            let sql = "UPDATE clash_providers SET url = ?1";
            assert_eq!(state.database.conn.execute(sql, [url]), Ok(1));
        })
        .await;
    let current = json!({"set": {"/currentProfileId": 3}});
    bench.phone.app.result("settings.edit", current).await;
    bench.phone.runs().await;
    bench
}

fn switches_to(profile: i64) -> impl FnOnce(&mut State) + Send + 'static {
    move |state| {
        let current = Edits::default().set("/currentProfileId", profile);
        state.edit(current).unwrap();
    }
}

#[tokio::test]
async fn a_rule_set_of_the_apps_is_not_one_of_the_cores_too() {
    let bench = running().await;
    let listed = bench.ask("asked.items.list", json!({"kind": "rule_set"}));
    let listed = listed.await.unwrap();
    let names = listed["items"].as_array().unwrap().iter();
    let names: Vec<_> = names.map(|set| (&set["name"], &set["id"])).collect();
    let (ads, own) = (json!("ads"), json!("own"));
    assert_eq!(names, [(&ads, &json!("51")), (&own, &Json::Null)]);
    let before = bench.phone.core.count("web.get");
    let updated = bench.ask("asked.rule_sets.update", json!({"name": "ads"}));
    assert_eq!(
        updated.await.unwrap(),
        json!({"updated": [{"id": "51", "name": "ads"}], "failed": []})
    );
    assert_eq!(bench.phone.core.count("web.get"), before + 1);
    let updated = bench
        .ask("asked.rule_sets.update", json!({}))
        .await
        .unwrap();
    let both = json!([{"id": "51", "name": "ads"}, {"id": null, "name": "own"}]);
    assert_eq!(updated, json!({"updated": both, "failed": []}));
}

#[tokio::test]
async fn a_rule_set_of_the_core_is_left_once_another_profile_runs() {
    for has_same_name in [false, true] {
        let bench = running().await;
        let counts = || ["provider.update", "web.get"].map(|asked| bench.phone.core.count(asked));
        let before = counts();
        let switches = move |state: &mut State| {
            let of_the_app = [
                "INSERT INTO clash_providers (id, kind, label, url, behavior, format)
                 SELECT 52, kind, 'own', url, behavior, format FROM clash_providers",
                "INSERT INTO rules (id, profile_id, rule_action, rule_provider, rule_target)
                 VALUES (72, 4, 'RULE_SET', 'own', 'DIRECT')",
            ];
            for sql in of_the_app.into_iter().filter(|_| has_same_name) {
                assert_eq!(state.database.conn.execute(sql, []), Ok(1));
            }
            switches_to(4)(state);
        };
        let given = json!({"name": "own"});
        let raced = bench.raced(3, "asked.rule_sets.update", given, switches);
        assert_eq!(raced.await.unwrap(), json!({"updated": [], "failed": []}));
        assert_eq!(counts(), before, "{has_same_name}");
        for profile in [4, 3] {
            bench.turn(switches_to(profile)).await;
            let listed = bench.ask("asked.items.list", json!({"kind": "rule_set"}));
            let listed = listed.await.unwrap();
            let mut sets = listed["items"].as_array().unwrap().iter();
            assert!(sets.all(|set| set["last_update"].is_null()), "{listed}");
        }
    }
}

#[tokio::test]
async fn how_a_rule_set_of_the_core_was_updated_is_kept_while_it_is_not_listed() {
    let bench = running().await;
    let core = &bench.phone.core;
    let lists = |names: &[&str]| {
        let sets: Vec<_> = names.iter().map(|name| core_set(name)).collect();
        core.always("provider.list", json!({"providers": sets}));
    };
    let own = json!({"name": "own"});
    let all = json!({"kind": "rule_set"});

    core.next("provider.update", core::Answer::Withheld);
    let engine = bench.phone.engine().clone();
    let given = own.clone();
    let first =
        tokio::spawn(
            async move { call(&engine, Asker::Owner, "asked.rule_sets.update", given).await },
        );
    core.seen_to("provider.update").await;
    lists(&[]);
    bench.ask("asked.items.list", all.clone()).await.unwrap();
    lists(&["ads", "own"]);
    let again = bench.ask("asked.rule_sets.update", own).await.unwrap();
    assert_eq!(again["already_updating"], json!(["own"]));
    core.release("provider.update", core::Answer::Result(json!({})));
    let updated = first.await.unwrap().unwrap()["updated"].take();
    assert_eq!(updated[0]["name"], "own");
    assert_eq!(
        bench.item("rule_set", "own").await["last_update"]["ok"],
        true
    );

    bench.turn(switches_to(4)).await;
    lists(&[]);
    bench.ask("asked.items.list", all).await.unwrap();
    bench.turn(switches_to(3)).await;
    lists(&["ads", "own"]);
    assert_eq!(
        bench.item("rule_set", "own").await["last_update"]["ok"],
        true
    );
}

#[tokio::test]
async fn a_rule_for_the_tailnet_is_saved_and_told_to_wait_while_tailscale_is_off() {
    let bench = running().await;
    bench.turn(switches_to(1)).await;
    let told = async |name: &str, given: Json| {
        let changed = bench.ask(name, given).await.unwrap();
        assert_eq!(changed["saved"], true, "{name}");
        let why = changed["why_not"].as_str().unwrap_or_default();
        (changed["in_effect"] == true, why.contains("Tailscale"))
    };
    let (done, waits) = ((true, false), (false, true));
    let add = |rule: &str| json!({"scope": "global", "rule": rule});
    let switch = |on: bool| json!({"position": 1, "enabled": on});
    let change = json!({"scope": "global", "position": 2, "rule": "DOMAIN,c.test,TAILSCALE"});
    let place = json!({"scope": "global", "position": 1, "to": 2});
    for (name, given, expected) in [
        ("asked.rules.add", add("DOMAIN,a.test,DIRECT"), done),
        ("asked.rules.add", add("DOMAIN,b.test,TAILSCALE"), waits),
        ("asked.rules.change", change, waits),
        ("asked.rules.move", place, waits),
        ("asked.rules.switch", switch(false), done),
        ("asked.rules.switch", switch(true), waits),
    ] {
        assert_eq!(told(name, given.clone()).await, expected, "{name} {given}");
    }
}

#[tokio::test]
async fn an_answer_given_early_tells_what_was_left_out_too() {
    let bench = running().await;
    let core = &bench.phone.core;
    let error = ApiError::internal("no list");
    core.next("provider.list", core::Answer::Error(error));
    core.next("web.get", core::Answer::Withheld);
    core.seen();
    let engine = bench.phone.engine().clone();
    let asked = tokio::spawn(async move {
        let asker = Asker::Assistant {
            until: Some(u64::MAX),
        };
        call(&engine, asker, "asked.rule_sets.update", json!({})).await
    });
    core.seen_to("web.get").await;
    pause();
    advance(Duration::from_secs(20)).await;
    let answer = asked.await.unwrap().unwrap();
    resume();
    core.serve("payload:\n  - b.test\n");
    assert_eq!(
        (&answer["started"], &answer["names"]),
        (&json!(true), &json!(["ads"]))
    );
    let note = answer["note"].as_str().unwrap();
    assert!(note.contains("left out: no list"), "{note}");
    assert!(note.contains("Ask list_items in a while"), "{note}");
}

/// A config whose group has a member that is nowhere.
const BROKEN: &str =
    "proxies: []\nproxy-groups:\n  - {name: Auto, type: select, proxies: [Nowhere]}\n";

impl Bench {
    fn setting(&self, path: &str) -> Json {
        let (settings, _) = self.phone.engine().sources.shown().unwrap();
        settings.json().pointer(path).cloned().unwrap_or_default()
    }
}

#[tokio::test]
async fn a_profile_that_cannot_be_used_is_not_switched_to() {
    let bench = running().await;
    fs::write(bench.file("profiles/2.yaml"), BROKEN).unwrap();
    let used = bench.ask("profiles.use", json!({"name": "Work"})).await;
    let refused = used.unwrap_err().message;
    assert!(refused.contains("Nowhere"), "{refused}");
    assert_eq!(bench.setting("/currentProfileId"), 3);
}

#[tokio::test]
async fn a_profile_that_cannot_be_used_is_added_and_told() {
    let bench = bench().await;
    for (name, content, why) in [("Bad", BROKEN, Some("Nowhere")), ("Good", TEXT, None)] {
        let given = json!({"name": name, "content": content});
        let added = bench.ask("asked.profiles.add", given).await.unwrap();
        assert_eq!(
            (&added["saved"], &added["name"]),
            (&json!(true), &json!(name))
        );
        let told = added["why_not"].as_str();
        assert_eq!(told.is_some(), why.is_some(), "{added}");
        assert!(
            told.unwrap_or_default().contains(why.unwrap_or_default()),
            "{added}"
        );
    }
}

#[tokio::test]
async fn what_has_a_taken_name_is_neither_added_nor_renamed() {
    let bench = running().await;
    let module = "INSERT INTO mitm_modules (id, name, last_update_time) VALUES (61, 'Chat', 1)";
    bench
        .turn(move |state| assert_eq!(state.database.conn.execute(module, []), Ok(1)))
        .await;
    let argument = json!({
        "name": "Token", "kind": {"type": "text"}, "number": false, "default": "none", "line": 1,
    });
    let read = json!({
        "format": "surge", "meta": {"name": "Chat"}, "arguments": [argument], "resources": [],
        "declaredScripts": [], "asksConsent": false, "issues": {}, "views": {}, "rules": [],
        "ruleSets": [], "network": {}, "ignored": [],
    });
    bench.phone.core.always("mitm.readModule", read);
    let before = bench.rows().await;
    let set = |name: &str| {
        let url = "https://a.test/a.yaml";
        json!({"name": name, "url": url, "behavior": "domain", "format": "yaml"})
    };
    for (name, given) in [
        (
            "asked.profiles.add",
            json!({"name": "Home", "content": TEXT}),
        ),
        ("asked.profiles.create", json!({"name": "Home"})),
        (
            "asked.profiles.rename",
            json!({"name": "Work", "new_name": "Home"}),
        ),
        (
            "asked.modules.add",
            json!({"text": "#!name=Chat\n[Script]\n"}),
        ),
        (
            EDIT,
            json!({"kind": "script", "action": "add", "name": "Nine", "content": SCRIPT}),
        ),
        ("asked.rule_sets.add", set("ads")),
        // The Core has it from the config.
        ("asked.rule_sets.add", set("own")),
    ] {
        assert_eq!(
            why(bench.ask(name, given.clone()).await),
            "name_taken",
            "{name} {given}"
        );
        assert_eq!(bench.rows().await, before, "{name} {given}");
    }
}

#[tokio::test]
async fn a_group_is_not_saved_as_a_node() {
    let bench = bench().await;
    let before = bench.rows().await;
    let content = "name: New\ntype: select\nproxies: [DIRECT]\n";
    let given = json!({"kind": "node", "action": "add", "content": content});
    let refused = bench.ask(EDIT, given).await.unwrap_err().message;
    assert!(refused.contains("group"), "{refused}");
    assert_eq!(bench.rows().await, before);
}

#[tokio::test]
async fn the_rules_that_run_are_written_as_in_a_config_and_numbered_as_added() {
    let bench = running().await;
    let mut own = rule(72, "DIRECT");
    (own["rule_action"], own["content"]) = ("IP_CIDR".into(), "10.0.0.0/8".into());
    own["no_resolve"] = 1.into();
    let runs = json!([{"after": null, "rows": [own]}]);
    bench
        .turn(command("rules.insert", json!({"profile": 3, "runs": runs})))
        .await;
    let entry =
        |kind: &str, payload: &str| json!({"type": kind, "payload": payload, "target": "DIRECT"});
    let logic = "((DomainSuffix,a.test) && (Network,udp))";
    let rules = [
        entry("DomainSuffix", "lab.test"),
        entry("AND", logic),
        entry("RuleSet", "ads"),
        entry("IPCIDR", "10.0.0.0/8"),
    ];
    bench
        .phone
        .core
        .always("rule.list", json!({"rules": rules}));
    let found = async |search: Option<&str>| {
        let listed = bench.ask("query.rules", json!({"search": search})).await;
        listed.unwrap()["rules"].take()
    };
    let suffix = found(Some("DOMAIN-SUFFIX,")).await;
    assert_eq!(
        suffix[0]["payload"],
        "((DOMAIN-SUFFIX,a.test),(NETWORK,udp))"
    );
    let suffix = found(Some("DOMAIN-SUFFIX")).await;
    assert_eq!(
        (&suffix[0]["payload"], &suffix[0]["added"]),
        (&json!("lab.test"), &Json::Null)
    );

    let of = json!({"scope": "profile", "profile": "Mine"});
    let listed = bench.ask("asked.rules.list", of).await.unwrap()["rules"].take();
    let all = found(None).await;
    for (rule, written) in [
        (&all[2], "RULE-SET,ads,DIRECT"),
        (&all[3], "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve"),
    ] {
        let added = &rule["added"];
        assert_eq!(
            (&added["scope"], &added["rule"]),
            (&json!("profile"), &json!(written))
        );
        let mut listed = listed.as_array().unwrap().iter();
        let same = listed.find(|one| one["position"] == added["position"]);
        assert_eq!(same.unwrap()["rule"], written);
    }
}

#[tokio::test]
async fn the_current_profile_is_shown_though_another_has_its_id_for_a_name() {
    let bench = running().await;
    let renames = command("profiles.update", json!({"id": 2, "set": {"label": "3"}}));
    bench.turn(renames).await;
    let given = json!({"kind": "profile", "current": true});
    let shown = bench.ask("asked.items.list", given).await.unwrap();
    assert_eq!(shown["name"], "Mine");
}

#[tokio::test]
async fn a_custom_profile_is_created() {
    let bench = bench().await;
    let created = bench
        .ask("asked.profiles.create", json!({"name": "New"}))
        .await;
    let id = created.unwrap()["id"].take();
    let rows = bench.rows().await["profiles"].take();
    let mut rows = rows.as_array().unwrap().iter();
    let new = rows.find(|row| json!(row["id"].to_string()) == id);
    let new = new.unwrap();
    assert_eq!(
        (&new["label"], &new["type"]),
        (&json!("New"), &json!("custom"))
    );
}

#[tokio::test]
async fn a_rule_set_is_added_and_downloaded() {
    let bench = running().await;
    let url = bench.rows().await["clash_providers"][0]["url"].take();
    let before = bench.phone.core.count("web.get");
    let given = json!({"name": "new", "url": url, "behavior": "domain", "format": "yaml"});
    let added = bench.ask("asked.rule_sets.add", given).await.unwrap();
    assert_eq!(added["why_not"], Json::Null, "{added}");
    assert_eq!(bench.phone.core.count("web.get"), before + 1);
    let sets = bench.rows().await["clash_providers"].take();
    let mut sets = sets.as_array().unwrap().iter();
    assert!(sets.any(|set| set["label"] == "new" && set["url"] == url));
}

#[tokio::test]
async fn the_log_of_the_core_is_turned_on_and_off() {
    let bench = bench().await;
    for enabled in [true, false] {
        let turned = bench.ask("asked.core_logs.switch", json!({"enabled": enabled}));
        assert_eq!(turned.await.unwrap()["core_logs"], enabled);
        assert_eq!(bench.setting("/appSettingProps/openLogs"), enabled);
    }
}

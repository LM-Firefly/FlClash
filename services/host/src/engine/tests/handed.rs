use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::time::Duration;

use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::time::sleep;

use super::host::{device, opened_at};
use super::sources::{bench_of, rows};
use crate::engine::control::Engine;
use crate::engine::served::Served;
use crate::files::{module_entry, profile_entries, resolve};
use crate::run::tests::core::{attach, until, Script};
use crate::settings::edits::Edits;
use crate::tests::commands::fill;
use crate::tests::fetch::profile;
use crate::tests::host::App;
use crate::worker::{Owned, Worker};
use crate::{CoreHere, Device, Host};

const PROFILE: &str = "proxies:\n  - {name: a, type: ss, server: 192.0.2.1, port: 1, cipher: \
     aes-128-gcm, password: hush-hush}\nrules:\n  - MATCH,a\n";

pub(crate) struct Bench {
    pub home: TempDir,
    pub host: Arc<Host>,
    pub app: App,
    _here: CoreHere,
}

pub(crate) async fn bench(text: &str) -> Bench {
    bench_on("ios", text).await
}

/// A phone with one profile, which is chosen.
async fn bench_on(os: &str, text: &str) -> Bench {
    bench_with(os, text, &[]).await
}

async fn bench_with(os: &str, text: &str, modules: &[(Json, String)]) -> Bench {
    let home = tempfile::tempdir().unwrap();
    let mut row = profile("");
    (row["id"], row["label"]) = (1.into(), "Home".into());
    let rows: Vec<_> = modules.iter().map(|(row, _)| row).collect();
    fill(
        home.path(),
        &json!({"profiles": [row], "mitm_modules": rows}),
    );
    for (row, text) in modules {
        let path = resolve(home.path(), &module_entry(row["id"].as_i64().unwrap()));
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }
    let [entry, _] = profile_entries(1);
    let path = resolve(home.path(), &entry);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, text).unwrap();
    let (host, port) = opened_at(&home, None);
    let device = Device {
        kept_usage: Some(home.path().join("shared/tunnel/usage")),
        ..device(os)
    };
    let mut here = host.serve_core(device, port, |_| ());
    drop(attach(&mut here.port, &Arc::<Script>::default()).await);
    let app = App::greeted(&host).await;
    let mut bench = Bench {
        home,
        host,
        app,
        _here: here,
    };
    bench.set("/currentProfileId", 1).await;
    bench
}

/// Keeps a worker from its next job until it is dropped.
pub(crate) struct Hold {
    is_there: Arc<AtomicBool>,
    _until: mpsc::Sender<()>,
}

impl Hold {
    pub fn on<T: Owned>(worker: &Worker<T>) -> Self {
        let (until, dropped) = mpsc::channel();
        let is_there = Arc::<AtomicBool>::default();
        let told = is_there.clone();
        drop(worker.run(move |_| {
            told.store(true, Ordering::Relaxed);
            let _ = dropped.recv();
            Ok(())
        }));
        Hold {
            is_there,
            _until: until,
        }
    }

    pub fn is_there(&self) -> bool {
        self.is_there.load(Ordering::Relaxed)
    }
}

fn module(id: i64, enabled: u8) -> Json {
    json!({
        "id": id, "name": "from its link", "enabled": enabled, "accepted": 1, "scripts": 0,
        "asks_consent": 0, "last_update_time": 1, "arguments": {}, "resources": {},
        "url": "http://modules.example.org/secret.module",
    })
}

impl Bench {
    pub async fn set(&mut self, path: &str, value: impl Into<Json>) {
        let edit = json!({"set": {path: value.into()}});
        self.app.result("settings.edit", edit).await;
    }

    fn file(&self, name: &str) -> PathBuf {
        self.home.path().join("shared/tunnel/mcp").join(name)
    }

    fn given(&self) -> Json {
        let text = fs::read(self.file("mcp.json")).unwrap_or_default();
        serde_json::from_slice(&text).unwrap_or_default()
    }

    fn profile(&self) -> String {
        fs::read_to_string(self.file("profile.yaml")).unwrap_or_default()
    }

    fn topic(&self, name: &str) -> Json {
        let (published, _) = self.host.engine.get().unwrap().topics.watch();
        let mut published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"][name].take()
    }
}

#[tokio::test]
async fn the_extension_has_the_profile_as_the_user_allows_and_nothing_once_it_is_off() {
    for os in ["ios", "ohos"] {
        is_handed_over(bench_on(os, PROFILE).await).await;
    }
}

async fn is_handed_over(mut bench: Bench) {
    assert!(!bench.file("").exists());

    bench.set("/mcp/enable", true).await;
    until(|| !bench.topic("mcp_handed").is_null()).await;
    let (given, masked) = (bench.given(), bench.profile());
    assert_eq!(given["profile"], json!({"id": 1, "name": "Home"}));
    assert_eq!(given["profiles"][0]["current"], true);
    assert_eq!(
        (&given["trusted"], &given["unreadable"]),
        (&json!(false), &Json::Null)
    );
    assert!(!given["token"].as_str().unwrap().is_empty());
    assert!(masked.contains("192.0.2.1") && !masked.contains("hush-hush"));
    assert_eq!(given["file"]["size"], masked.len());
    assert!(given["file"]["version"].is_null());
    let sections = given["file"]["sections"].as_array().unwrap().iter();
    let sections = sections.map(|section| {
        let at = |place: usize| section[place].as_u64().unwrap() as usize;
        (section[0].as_str().unwrap(), &masked[at(1)..at(2)])
    });
    let sections: Vec<_> = sections.collect();
    assert!(sections[0].0 == "proxies" && sections[0].1.starts_with("proxies:"));
    assert_eq!(sections[1], ("rules", "rules:\n  - MATCH,a\n"));

    assert_eq!(given["allowLan"], false);
    bench.set("/mcp/allowLan", true).await;
    until(|| bench.given()["allowLan"] == true).await;
    assert_eq!(bench.given()["allowTailscale"], false);
    bench.set("/mcp/allowTailscale", true).await;
    until(|| bench.given()["allowTailscale"] == true).await;

    let before = bench.topic("mcp_handed");
    bench.set("/mcp/allowEditing", true).await;
    until(|| bench.given()["trusted"] == true).await;
    assert_eq!(bench.profile(), PROFILE);
    assert!(bench.given()["file"]["version"].is_string());
    until(|| bench.topic("mcp_handed") != before).await;

    bench.set("/mcp/allowEditing", false).await;
    until(|| bench.given()["trusted"] == false && bench.given()["file"].is_object()).await;
    assert_eq!(bench.profile(), masked);

    bench.set("/mcp/enable", false).await;
    until(|| bench.topic("mcp_handed").is_null()).await;
    assert!(!bench.file("").exists());
}

#[tokio::test]
async fn a_profile_whose_secrets_cannot_be_hidden_is_not_left() {
    let mut bench = bench("proxies: [{password: hush-hush").await;
    bench.set("/mcp/enable", true).await;
    until(|| !bench.given().is_null()).await;
    let given = bench.given();
    assert!(given["file"].is_null() && given["unreadable"].is_string());
    assert!(!bench.file("profile.yaml").exists());

    bench.set("/mcp/allowEditing", true).await;
    until(|| bench.profile().contains("hush-hush")).await;
    bench.set("/mcp/allowEditing", false).await;
    until(|| bench.given()["trusted"] == false).await;
    until(|| !bench.file("profile.yaml").exists()).await;
}

#[cfg(unix)]
#[tokio::test]
async fn what_cannot_be_taken_away_is_told_and_does_not_count_as_off() {
    use std::os::unix::fs::PermissionsExt;

    let mut bench = bench(PROFILE).await;
    bench.set("/mcp/allowEditing", true).await;
    bench.set("/mcp/enable", true).await;
    until(|| bench.given()["trusted"] == true).await;
    until(|| !bench.topic("mcp_handed").is_null()).await;
    let directory = bench.file("");
    let allow = |mode| fs::set_permissions(&directory, fs::Permissions::from_mode(mode)).unwrap();

    for (told, path) in [(1, "/mcp/allowEditing"), (2, "/mcp/enable")] {
        let (before, profile) = (bench.topic("mcp_handed"), bench.profile());
        allow(0o500);
        bench.set(path, false).await;
        until(|| bench.topic("mcp_handed") != before).await;
        assert!(bench.topic("mcp_handed").is_string());
        assert_eq!(bench.profile(), profile);
        let notices = bench.topic("notices");
        let notices = notices.as_array().unwrap();
        assert_eq!(notices.len(), told, "{notices:?}");
        assert!(notices
            .iter()
            .all(|notice| notice["kind"] == "action_failed"));

        allow(0o700);
        let failed = bench.topic("mcp_handed");
        bench.set("/mcp/port", 7000 + told as u64).await;
        until(|| bench.topic("mcp_handed") != failed).await;
        until(|| !directory.exists() || bench.given()["file"].is_object()).await;
        assert!(!bench.profile().contains("hush-hush"));
    }
    assert!(bench.topic("mcp_handed").is_null() && !directory.exists());
}

#[tokio::test]
async fn calls_are_counted_without_anyone_looking_at_them() {
    let mut bench = bench(PROFILE).await;
    bench.set("/mcp/enable", true).await;
    until(|| bench.file("mcp.json").exists()).await;
    let calls = bench.home.path().join("shared/tunnel/calls");
    let left = [9, 10].map(|number| calls.join(format!("{number}.json")));
    let leave = |path: &PathBuf| {
        let call = json!({
            "client": "agent", "ip": "192.0.2.9", "tool": "status", "ended": "well", "at": 0,
            "calls": 2, "millis": 2, "longest": 1,
        });
        fs::write(path, json!([call]).to_string()).unwrap();
    };
    leave(&left[0]);
    bench.set("/mcp/allowEditing", true).await;
    until(|| !left[0].exists()).await;

    bench.set("/mcp/enable", false).await;
    until(|| !bench.file("").exists()).await;
    leave(&left[1]);
    bench.set("/mcp/port", 7000).await;
    until(|| !left[1].exists()).await;
    let calls = bench.app.result("mcp.calls", json!({})).await;
    assert_eq!(calls["result"]["callers"][0]["calls"], 4, "{calls}");
}

/// Told at once, and it stays so.
async fn is_taken_back(bench: &Bench, what: &str) {
    until(|| bench.given()["trusted"] == false).await;
    let given = bench.given();
    assert!(given["file"].is_null(), "{what}: {given}");
    assert!(given["modules"].is_null(), "{what}: {given}");
}

async fn stays_taken_back(bench: &Bench, what: &str) {
    until(|| bench.given()["file"].is_object()).await;
    for _ in 0..40 {
        assert_eq!(bench.given()["trusted"], false, "{what}");
        sleep(Duration::from_millis(5)).await;
    }
    assert!(!bench.profile().contains("hush-hush"), "{what}");
}

#[tokio::test]
async fn trust_taken_back_is_handed_over_first() {
    let mut bench = bench(PROFILE).await;
    bench.set("/mcp/enable", true).await;
    let sources = bench.host.engine.get().unwrap().sources.clone();

    bench.set("/mcp/allowEditing", true).await;
    until(|| bench.given()["trusted"] == true).await;
    let first = Hold::on(&sources.state);
    drop(sources.state.run(|state| {
        let edits = Edits::default().set("/mcp/allowEditing", false);
        state.edit(edits)
    }));
    let second = Hold::on(&sources.state);
    drop(first);
    is_taken_back(&bench, "while it reads").await;
    assert!(second.is_there());
    drop(second);
    stays_taken_back(&bench, "while it reads").await;

    bench.set("/mcp/allowEditing", true).await;
    until(|| bench.given()["trusted"] == true).await;
    let counting = Hold::on(&sources.usage);
    bench.set("/mcp/port", 7000).await;
    sleep(Duration::from_millis(100)).await;
    bench.set("/mcp/allowEditing", false).await;
    is_taken_back(&bench, "while calls are counted").await;
    assert!(counting.is_there());
    drop(counting);
    stays_taken_back(&bench, "while calls are counted").await;
}

#[tokio::test]
async fn a_whole_profile_is_never_left_as_the_masked_one() {
    let rules = "  - DOMAIN,one.example.org,a\n".repeat(20_000);
    let mut bench = bench(&PROFILE.replace("  - MATCH", &format!("{rules}  - MATCH"))).await;
    bench.set("/mcp/enable", true).await;
    until(|| bench.given()["file"].is_object()).await;
    assert!(!bench.profile().contains("hush-hush"));
    let sources = bench.host.engine.get().unwrap().sources.clone();

    bench.set("/mcp/allowEditing", true).await;
    until(|| bench.profile().contains("hush-hush")).await;
    drop(sources.state.run(|state| {
        let edits = Edits::default().set("/mcp/allowEditing", false);
        state.edit(edits)
    }));
    let held = Hold::on(&sources.state);
    until(|| held.is_there()).await;
    until(|| bench.given()["trusted"] == false && bench.given()["file"].is_null()).await;
    drop(held);
    stays_taken_back(&bench, "while it is handed over").await;
}

#[tokio::test]
async fn modules_are_handed_over_as_they_change() {
    let rule = "[Rule]\nDOMAIN,one.example.org,DIRECT\n";
    let modules = [
        (module(7, 1), format!("#!name=Own\n{rule}")),
        (module(8, 0), rule.to_owned()),
    ];
    let mut bench = bench_with("ios", PROFILE, &modules).await;
    bench.set("/mcp/enable", true).await;
    until(|| !bench.topic("mcp_handed").is_null()).await;
    let handed = |enabled: bool| {
        json!([
            {"id": 7, "name": "Own", "enabled": true},
            {"id": 8, "name": null, "enabled": enabled},
        ])
    };
    assert_eq!(bench.given()["modules"], handed(false));
    let turned = |enabled: u8| json!({"id": 8, "set": {"enabled": enabled}});
    bench.app.result("modules.update", turned(1)).await;
    until(|| bench.given()["modules"] == handed(true)).await;

    sleep(Duration::from_millis(100)).await;
    fs::write(bench.file("mcp.json"), "{}").unwrap();
    let rule = json!({
        "id": 1, "rule_action": "MATCH", "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
    });
    let added = json!({"profile": null, "runs": [{"rows": [rule]}]});
    bench.app.result("rules.insert", added).await;
    sleep(Duration::from_millis(300)).await;
    assert_eq!(bench.given(), json!({}));
    bench.app.result("modules.update", turned(0)).await;
    until(|| bench.given()["modules"] == handed(false)).await;
}

#[tokio::test]
async fn a_state_that_opens_late_is_waited_for() {
    let (opens, opened) = mpsc::channel::<()>();
    let wait = move || {
        let _ = opened.recv();
    };
    let base = bench_of("ios", true, &rows(), wait);
    let directory = base.app.home.path().join("shared/tunnel/mcp");
    fs::create_dir_all(&directory).unwrap();
    let file = directory.join("mcp.json");
    let left = json!({"port": 1, "trusted": true, "file": {"size": 1}}).to_string();
    fs::write(&file, &left).unwrap();
    drop(base.app.state.run(|state| {
        let edits = Edits::default().set("/mcp/enable", true);
        state.edit(edits.set("/currentProfileId", 1))
    }));
    let (sources, topics) = (base.sources.clone(), base.app.topics.clone());
    let updates = sources.host.home.join("update");
    let _engine = Engine::start(
        sources,
        topics.clone(),
        updates,
        |sources, topics, service| {
            let log = Box::new(|_: &str| ());
            Box::new(Served::start_worker(sources, topics, service, log, None))
        },
    );
    sleep(Duration::from_millis(100)).await;
    assert_eq!(fs::read_to_string(&file).unwrap(), left);

    drop(opens);
    until(|| {
        let given: Json = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
        given["trusted"] == false && given["file"]["sections"].is_array()
    })
    .await;
    let published: Json = serde_json::from_slice(&topics.watch().0).unwrap();
    let notices = published["topics"]["notices"].as_array();
    assert!(notices.is_none_or(Vec::is_empty), "{notices:?}");
}

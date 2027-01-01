use std::collections::BTreeSet;
use std::fs;
use std::sync::{mpsc, Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use door::Launch;
use futures_util::future::FutureExt;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::watch;
use tokio::task::{spawn_blocking, JoinHandle};
use tokio::time::{sleep, timeout};

use super::control::{call_in, config_in};
use super::sources::SERVED;
use super::tunnel::{Door, TOKENS};
use crate::files::{resolve, FINAL_CONFIG};
use crate::relay::CorePort;
use crate::run::status::Applied;
use crate::run::tests::core::{attach, led_to, until, Answer, Script};
use crate::settings::edits::Edits;
use crate::tests::fetch::profile;
use crate::tests::host::{hello, App};
use crate::tests::net::{Web, OK};
use crate::tests::{at, golden};
use crate::{Device, Host};
use crate::{Own, SettingsStore};

pub(crate) fn device(os: &str) -> Device {
    Device {
        os: os.into(),
        developer_build: true,
        debug: false,
        user_agent: "FlClash/v0".into(),
        device_names: vec!["手机".into(), "Phone".into()],
        language: "zh_Hans_CN".into(),
        system_version: String::new(),
        sdk_int: (os == "android").then_some(36),
        own_app: "FlClash".into(),
        kept_usage: None,
        updates: None,
        roots: String::new(),
    }
}

pub(crate) fn opened() -> (TempDir, Arc<Host>, CorePort) {
    opened_with(None)
}

pub(crate) fn opened_with(quits: Option<watch::Sender<bool>>) -> (TempDir, Arc<Host>, CorePort) {
    let home = tempfile::tempdir().unwrap();
    let (host, port) = opened_at(&home, quits);
    (home, host, port)
}

pub(crate) fn opened_at(
    home: &TempDir,
    quits: Option<watch::Sender<bool>>,
) -> (Arc<Host>, CorePort) {
    let store = SettingsStore::from(Own::File(home.path().join("settings.json")));
    let opened = Host::start(&at(home.path()), "1", store, Box::new(|_| ()), quits);
    opened.unwrap()
}

struct Bench {
    home: TempDir,
    host: Arc<Host>,
    app: App,
    core: Arc<Script>,
    web: u16,
    /// The one inside the app, if it is another.
    reader: Arc<Script>,
    _serving: Vec<JoinHandle<()>>,
}

async fn bench(os: &str) -> Bench {
    bench_of(os, opened()).await
}

async fn bench_of(os: &str, opened: (TempDir, Arc<Host>, CorePort)) -> Bench {
    let (home, host, port) = opened;
    let edits = Edits::default().set("/networkProps/bypassPrivateRoute", false);
    drop(host.state.run(|state| state.edit(edits)));
    let mut here = host.serve_core(device(os), port, |_| ());
    let reader = Arc::<Script>::default();
    let mut serving = vec![attach(&mut here.port, &reader).await];
    let mut app = App::greeted(&host).await;
    let mut core = reader.clone();
    if os == "ios" {
        let door = Door::open(home.path());
        app.result("run.observed", door.up(TOKENS[0])).await;
        let (tunnels, ended) = door.answer(TOKENS[0]).await;
        core = tunnels;
        serving.push(ended);
    }
    core.serve(SERVED);
    Bench {
        app,
        _serving: serving,
        reader,
        web: core.web(),
        core,
        host,
        home,
    }
}

/// `test/host/app_host_test.dart` opens the app from the sample.
#[tokio::test]
async fn an_app_can_open_from_the_first_state() {
    let keys = |of: &Json| -> BTreeSet<_> { of.as_object().unwrap().keys().cloned().collect() };
    let sample = &golden("wire/first")["topics"];
    for os in ["android", "ios"] {
        let mut bench = bench(os).await;
        let opened = bench.app.result("state.watch", json!({"credit": 1})).await;
        let topics = &opened["snapshot"]["topics"];
        let mut first = keys(topics);
        for topic in ["service_look", "starts_at_boot", "system_work"] {
            assert_eq!(first.remove(topic), os == "android", "{topic}");
        }
        assert!(first.remove("mcp_handed"), "{os}");
        if os == "ios" {
            first.insert("mcp_fault".to_owned());
        }
        assert_eq!(first, keys(sample), "{os}");
        assert_eq!(keys(&topics["run"]), keys(&sample["run"]), "{os}");
        let kept = bench.home.path().join("service.json");
        match os {
            "android" => until(|| kept.exists()).await,
            _ => assert!(!kept.exists(), "{os}"),
        }
    }
}

fn new_rule() -> Json {
    let rule = json!({
        "id": 1, "rule_action": "MATCH", "rule_target": "DIRECT",
        "no_resolve": 0, "src": 0,
    });
    json!({"profile": null, "runs": [{"rows": [rule]}]})
}

fn added(bench: &Bench) -> Json {
    let mut row = profile("http://sub.example.org/");
    row["id"] = 7.into();
    row.as_object_mut().unwrap().remove("extend_type");
    led_to(bench.web, &json!({"kind": "subscription", "row": row}))
}

#[tokio::test]
async fn a_client_has_the_host_run_the_core() {
    for (os, abilities) in [("android", json!(["start"])), ("ios", Json::Null)] {
        let mut bench = bench(os).await;
        let hello = bench.app.result("host.hello", hello()).await;
        assert_eq!(hello["abilities"], abilities);
        assert_eq!(Arc::ptr_eq(&bench.reader, &bench.core), os == "android");
        let engine = bench.host.engine.get().unwrap();
        assert_eq!(engine.sources.host.language, "zh-Hans-CN");

        bench.app.result("run.begin", json!({})).await;
        bench.core.seen_to("config.apply").await;
        let row = added(&bench);
        bench.app.result("resources.add", row).await;
        let seen = bench.core.seen_to("config.apply").await;
        let config = |seen: &[String]| config_in(call_in(seen, "config.apply"), bench.home.path());
        assert!(config(&seen).contains("Served"));
        bench.app.result("rules.insert", new_rule()).await;
        let seen = bench.core.seen_to("config.apply").await;
        assert!(config(&seen).contains("MATCH,DIRECT"));
    }
}

#[tokio::test]
async fn the_core_of_the_app_answers_what_needs_no_run_and_the_tunnels_the_rest() {
    let mut bench = bench("ios").await;
    for (asked, reaches, by_the_app) in [
        ("mitm.certificate", "mitm.certificate", true),
        ("mitm.validate", "mitm.validate", true),
        ("core.stats", "core.stats", false),
        ("mitm.make_ca", "mitm.generateCertificate", true),
        ("run.read_ca", "mitm.certificate", false),
    ] {
        let count = || [&bench.reader, &bench.core].map(|core| core.count(reaches));
        let before = count();
        bench.app.send(1, asked, json!({}));
        until(|| count() != before).await;
        let more = [by_the_app, !by_the_app].map(usize::from);
        assert_eq!(
            count(),
            [before[0] + more[0], before[1] + more[1]],
            "{asked}"
        );
        bench.app.next().await;
    }
}

#[tokio::test]
async fn closing_breaks_off_what_goes_on_and_keeps_the_settings() {
    let mut bench = bench("android").await;
    bench.core.next("web.get", Answer::Withheld);
    let row = added(&bench);
    bench.app.send(1, "resources.add", row);
    bench.core.seen_to("web.get").await;
    let edit = json!({"set": {"/patchClashConfig/log-level": "debug"}});
    bench.app.result("settings.edit", edit).await;
    let closing = bench.host.close();
    bench.host.state.run(|_| Ok(())).await.unwrap();
    let settings = fs::read_to_string(bench.home.path().join("settings.json"));
    assert!(
        settings.unwrap().contains("debug"),
        "before the Core has ended"
    );
    closing.await.unwrap();
    assert!(!bench.host.is_open());
    let answer = bench.app.next().await;
    assert_eq!(answer["error"]["data"]["kind"], "unavailable", "{answer}");
    assert_eq!(bench.app.kind("run.start", json!({})).await, "unavailable");
}

#[tokio::test]
async fn an_erase_waits_until_no_icon_can_be_written() {
    let (home, host, port) = opened();
    let edits = Edits::default().set("/appSettingProps/checkCertificate", false);
    host.state.run(|state| state.edit(edits)).await.unwrap();
    let (checking, checked) = mpsc::channel();
    let (go_on, goes_on) = mpsc::channel();
    let goes_on = Arc::new(Mutex::new(goes_on));
    // A system that takes long to check a certificate cannot be broken off.
    let _here = host.serve_core(device("android"), port, move |line| {
        if line.starts_with("untrusted certificate") {
            checking.send(()).unwrap();
            lock(&goes_on).recv().unwrap();
        }
    });
    let app = App::greeted(&host).await;
    let web = Web::secure(|_| OK.into()).await;
    let icon = json!({"url": format!("https://localhost:{}/icon", web.port)});
    app.send(1, "icons.get", icon);
    let checked = spawn_blocking(move || checked.recv_timeout(Duration::from_secs(5)));
    checked.await.unwrap().unwrap();
    let mut erased = host.erase().boxed();
    let early = timeout(Duration::from_millis(500), &mut erased).await;
    assert!(early.is_err());
    go_on.send(()).unwrap();
    erased.await.unwrap();
    sleep(Duration::from_millis(100)).await;
    assert!(!home.path().join("cache/icons").exists());
}

#[tokio::test]
async fn a_config_still_being_made_brings_nothing_back_after_an_erase() {
    let mut bench = bench("android").await;
    let row = added(&bench);
    bench.app.result("resources.add", row).await;
    bench.app.result("run.begin", json!({})).await;
    bench.core.seen_to("config.apply").await;
    let made = resolve(bench.home.path(), FINAL_CONFIG);
    assert!(fs::read_to_string(&made).unwrap().contains("Served"));

    let (reaching, reached) = mpsc::channel();
    let (go_on, goes_on) = mpsc::channel();
    let writes = bench.host.engine.get().unwrap().writes();
    *lock(&writes.before) = Some(Box::new(move || {
        reaching.send(()).unwrap();
        goes_on.recv().unwrap();
    }));
    bench.app.send(1, "rules.insert", new_rule());
    let reached = spawn_blocking(move || reached.recv_timeout(Duration::from_secs(5)));
    reached.await.unwrap().unwrap();
    bench.host.erase().await.unwrap();
    assert!(!made.exists());
    go_on.send(()).unwrap();
    sleep(Duration::from_millis(100)).await;
    assert!(!made.exists());
}

#[cfg(unix)]
#[tokio::test]
async fn an_erase_waits_until_no_backup_can_be_unpacked() {
    let (_home, host, port) = opened();
    let _here = host.serve_core(device("android"), port, |_| ());
    let app = App::greeted(&host).await;
    // Opening it for reading waits for a writer.
    let outer = tempfile::tempdir().unwrap();
    let given = outer.path().join("given");
    let made = std::process::Command::new("mkfifo").arg(&given).status();
    assert!(made.unwrap().success());
    let restore = json!({"file": given, "all": true});
    app.send(1, "backup.unpack", restore);
    sleep(Duration::from_millis(500)).await;
    let mut erased = host.erase().boxed();
    let early = timeout(Duration::from_millis(500), &mut erased).await;
    let writer = spawn_blocking(move || fs::OpenOptions::new().write(true).open(given));
    drop(writer.await.unwrap().unwrap());
    assert!(early.is_err());
    erased.await.unwrap();
}

/// Longer than an apply is put off.
const PUT_OFF: Duration = Duration::from_millis(2500);

impl Bench {
    /// Runs a profile in a process of its own.
    async fn resident() -> Self {
        Bench::running(Some(watch::channel(false).0)).await
    }

    async fn running(quits: Option<watch::Sender<bool>>) -> Self {
        let mut bench = bench_of("android", opened_with(quits)).await;
        bench.app.result("run.begin", json!({})).await;
        bench.core.seen_to("config.apply").await;
        let row = added(&bench);
        bench.app.result("resources.add", row).await;
        bench.core.seen_to("config.apply").await;
        let applied = || {
            let engine = bench.host.engine.get().unwrap();
            let status = engine.core.run().shown().status();
            matches!(status.applied, Applied::Profile { id: Some(7), .. })
        };
        until(applied).await;
        bench.core.seen();
        bench
    }

    /// As a page does that has it applied only as it is left.
    async fn change(&mut self) {
        let preview = json!({"proxies": [], "proxyGroups": [], "rules": 1, "digest": "other"});
        self.core.always("profile.preview", preview);
        let mut insert = new_rule();
        insert["profile"] = 7.into();
        self.app.result("rules.insert", insert).await;
        self.applies_nothing("its page is open").await;
    }

    /// Another connection than `app`, which asks for no windows.
    async fn watching(&self) -> App {
        let mut app = App::greeted(&self.host).await;
        app.send(1, "ui.watch", json!({"credit": 1}));
        assert!(app.next().await["error"].is_null());
        app
    }

    fn watched_by(&self) -> usize {
        self.host.engine.get().unwrap().app.borrow().open
    }

    async fn applies_nothing(&self, why: &str) {
        sleep(PUT_OFF).await;
        assert_eq!(call_in(&self.core.seen(), "config.apply"), "", "{why}");
    }

    async fn applies_the_change(&self) {
        let seen = self.core.seen_to("config.apply").await;
        let config = config_in(call_in(&seen, "config.apply"), self.home.path());
        assert!(config.contains("MATCH,DIRECT"));
    }
}

#[tokio::test]
async fn what_an_app_left_unapplied_is_applied_once_it_is_gone() {
    let mut bench = Bench::resident().await;
    drop(bench.watching().await);
    bench.applies_nothing("nothing was changed").await;
    bench.change().await;
    drop(App::greeted(&bench.host).await);
    bench.applies_nothing("it was no app").await;
    drop(bench.watching().await);
    bench.applies_the_change().await;
}

#[tokio::test]
async fn an_app_that_is_asked_nothing_more_has_not_left() {
    let mut bench = Bench::resident().await;
    bench.change().await;
    let app = bench.watching().await;
    app.notify("$/cancel", json!({"id": 1}));
    until(|| bench.watched_by() == 0).await;
    drop(App::greeted(&bench.host).await);
    bench.applies_nothing("the app is there").await;
    drop(app);
    bench.applies_the_change().await;
}

#[tokio::test]
async fn only_the_last_app_to_leave_has_what_is_left_applied() {
    let mut bench = Bench::resident().await;
    bench.change().await;
    let (one, other) = (bench.watching().await, bench.watching().await);
    drop(one);
    until(|| bench.watched_by() == 1).await;
    bench.applies_nothing("another app is there").await;
    drop(other);
    bench.applies_the_change().await;
}

#[tokio::test]
async fn the_app_a_host_is_part_of_does_not_leave_it() {
    let mut bench = Bench::running(None).await;
    bench.change().await;
    drop(bench.watching().await);
    bench.applies_nothing("as before, on a phone").await;
}

#[tokio::test]
async fn what_a_start_without_the_app_needs_is_kept_until_an_erase() {
    for quits in [None, Some(watch::channel(false).0)] {
        let outlasts_app = quits.is_some();
        let mut bench = bench_of("android", opened_with(quits)).await;
        let kept = bench.home.path().join(Launch::FILE);
        bench.host.state.run(|_| Ok(())).await.unwrap();
        assert!(!kept.exists(), "no app has begun");
        bench.app.result("run.begin", json!({})).await;
        assert_eq!(kept.exists(), outlasts_app);
        if outlasts_app {
            let text = fs::read(&kept).unwrap();
            let held: Json = serde_json::from_slice(&text).unwrap();
            let names: Vec<_> = held.as_object().unwrap().keys().collect();
            assert_eq!(names, ["version", "home", "device"]);
            let launch: Launch = serde_json::from_slice(&text).unwrap();
            assert_eq!((&*launch.version, &*launch.device.os), ("1", "android"));
            bench.host.erase().await.unwrap();
            assert!(!kept.exists());
        }
    }
}

#[tokio::test]
async fn the_app_shows_the_hostname_the_host_makes_of_the_device_names() {
    let mut bench = bench_of("android", opened()).await;
    let shown = bench
        .app
        .result("tailnet.default_hostname", json!({}))
        .await;
    assert_eq!(shown["result"], "phone");
}

#[tokio::test]
async fn whoever_starts_a_run_is_asked_for_the_password_until_an_app_begins() {
    let mut bench = bench_of("android", opened_with(Some(watch::channel(false).0))).await;
    let mut cli = App::greeted(&bench.host).await;
    for begins in [false, true] {
        if begins {
            bench.app.result("run.begin", json!({})).await;
        }
        cli.result("run.start", json!({})).await;
        let passwords = bench.host.passwords().clone();
        let asking = tokio::spawn(async move { passwords.ask().await });
        let asked = match begins {
            true => &mut bench.app,
            false => &mut cli,
        };
        let client = asked.result("host.hello", hello()).await["client"].take();
        let mut question = Json::Null;
        while question.is_null() {
            sleep(Duration::from_millis(5)).await;
            let shown = asked.result("state.watch", json!({"credit": 0})).await;
            question = shown["snapshot"]["topics"]["password"].clone();
        }
        assert_eq!(question["client"], client, "an app has begun: {begins}");
        asking.abort();
        let _ = asking.await;
    }
}

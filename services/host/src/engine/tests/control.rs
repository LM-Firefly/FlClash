use std::fs;
use std::path::Path;
use std::pin::pin;
use std::sync::atomic::Ordering;
use std::sync::{mpsc, Arc};
use std::time::Duration;

use concord_proto::ApiError;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use sha2::{Digest, Sha256};
use tokio::task::{yield_now, JoinHandle};
use tokio::time::{sleep, timeout};

use super::handed::Hold;
use super::sources::{bench_of, rows, Bench, SERVED};
use crate::engine::control::{find, Answer, Engine, Starts};
use crate::engine::served::Served;
use crate::files::{hex, FINAL_CONFIG};
use crate::run::status::{Applied, CoreState, Requests, Status};
use crate::run::tests::core::{attach, general, led_to, until, Answer as Reply, Script};
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::tests::fetch::profile;
use crate::tests::golden;

const SOON: Duration = Duration::from_secs(10);

/// Longer than a changed setting waits for the next one.
pub(super) const PATCHED: Duration = Duration::from_millis(900);

pub(super) struct App {
    pub base: Bench,
    pub engine: Arc<Engine>,
    pub core: Arc<Script>,
    pub web: u16,
    pub _serving: JoinHandle<()>,
}

async fn app(developer_build: bool, wait: impl FnOnce() + Send + 'static) -> App {
    app_with(&rows(), developer_build, wait).await
}

pub(super) async fn app_with(
    rows: &Json,
    developer_build: bool,
    wait: impl FnOnce() + Send + 'static,
) -> App {
    app_on("android", rows, developer_build, wait).await
}

pub(super) async fn app_on(
    os: &str,
    rows: &Json,
    developer_build: bool,
    wait: impl FnOnce() + Send + 'static,
) -> App {
    app_of(os, rows, developer_build, wait, |served| Box::new(served)).await
}

pub(super) async fn app_of(
    os: &str,
    rows: &Json,
    developer_build: bool,
    wait: impl FnOnce() + Send + 'static,
    starts: impl FnOnce(Served) -> Box<dyn Starts>,
) -> App {
    let core = Arc::<Script>::default();
    let web = core.web();
    let mut base = bench_of(os, developer_build, &led_to(web, rows), wait);
    // The VPN options would take what a test has the Core answer next.
    let edits = Edits::default().set("/networkProps/bypassPrivateRoute", false);
    drop(base.app.state.run(|state| state.edit(edits)));
    let (sources, topics) = (base.sources.clone(), base.app.topics.clone());
    let updates = sources.host.home.join("update");
    let engine = Engine::start(sources, topics, updates, |sources, topics, service| {
        let log = Box::new(|_: &str| ());
        starts(Served::start_worker(sources, topics, service, log, None))
    });
    App {
        _serving: attach(&mut base.ports[0], &core).await,
        engine,
        core,
        web,
        base,
    }
}

impl App {
    pub fn setting(&self, path: &str) -> Json {
        let shown = self.base.sources.settings.borrow();
        let (settings, _) = shown.as_ref().unwrap();
        settings.json().pointer(path).cloned().unwrap_or_default()
    }

    pub fn ask(&self, name: &str, params: Json) -> Answer {
        let params = RawValue::from_string(params.to_string()).unwrap();
        find(name).unwrap()(&self.engine, Some(params))
    }

    pub async fn answer(&self, name: &str, params: Json) -> Result<Json, ApiError> {
        let done = timeout(SOON, self.ask(name, params)).await;
        let mut done: Json = serde_json::from_slice(&done.expect("in time")?).unwrap();
        assert!(done["rev"].is_u64(), "{done}");
        Ok(done["result"].take())
    }

    pub async fn call(&self, name: &str, params: Json) -> Result<(), ApiError> {
        let result = self.answer(name, params).await?;
        assert_eq!(result, Json::Null);
        Ok(())
    }

    pub async fn edit(&self, path: &str, value: Json) {
        let edits = json!({"set": {path: value}});
        self.call("settings.edit", edits).await.unwrap();
    }

    pub async fn seen_to(&self, last: &str) -> Vec<String> {
        self.core.seen_to(last).await
    }

    /// Once the apply that was seen has ended.
    pub async fn applied(&self) {
        until(|| !self.status().applying).await;
    }

    /// So that requests are for a Core that is not there.
    pub async fn lose_core_of_a_run(&self) {
        self.core.end();
        let sources = &self.engine.sources;
        until(|| sources.relay.caller().is_none() && sources.shown().is_ok()).await;
        sources.status.get().unwrap().edit(|status| {
            status.running = true;
            status.applied = Applied::Unknown;
        });
        assert_ne!(self.status().requests, Requests::Direct);
    }

    pub fn status(&self) -> Status {
        self.base.sources.status.get().unwrap().status()
    }

    pub async fn picks(&self) -> Json {
        let mut rows = self.base.app.rows(&PROFILES).await;
        rows[0]["selected_map"].take()
    }

    async fn group(&self) -> Json {
        let mut rows = self.base.app.rows(&PROFILES).await;
        rows[0]["current_group_name"].take()
    }
}

/// Empty when the Core was not asked for it.
pub(super) fn call_in<'a>(seen: &'a [String], method: &str) -> &'a str {
    let call = seen.iter().find(|call| call.starts_with(method));
    call.map_or("", String::as_str)
}

/// The text of the file that a `config.apply` has the Core run.
pub(crate) fn config_in(call: &str, home: &Path) -> String {
    let (_, params) = call.split_at(call.find('{').expect("a config is sent"));
    let params: Json = serde_json::from_str(params).unwrap();
    let whole = &params["source"]["whole"];
    let file = home.join(FINAL_CONFIG);
    assert_eq!(whole["path"], json!(file), "{call}");
    let text = fs::read_to_string(file).unwrap();
    assert_eq!(whole["sha256"], hex(&Sha256::digest(&text)));
    text
}

impl App {
    pub fn config_in(&self, seen: &[String]) -> String {
        config_in(call_in(seen, "config.apply"), self.base.app.home.path())
    }

    pub fn write_profile(&self, id: i64, text: &str) {
        let file = format!("profiles/{id}.yaml");
        fs::write(self.base.app.home.path().join(file), text).unwrap();
    }
}

#[tokio::test]
async fn the_app_begins_as_its_settings_say_or_the_last_host_ran() {
    for (auto_run, resumes) in [(true, false), (false, false), (false, true)] {
        let app = app(true, || {}).await;
        app.engine.resumes.store(resumes, Ordering::Relaxed);
        app.edit("/appSettingProps/autoRun", auto_run.into()).await;
        app.edit("/currentProfileId", json!(1)).await;
        sleep(PATCHED).await;
        assert_eq!(app.core.seen(), [""; 0], "it has not begun");
        app.call("run.begin", json!({})).await.unwrap();
        let seen = app.seen_to("config.apply").await;
        assert!(app.config_in(&seen).contains("First"));
        sleep(PATCHED).await;
        assert_eq!(app.status().running, auto_run || resumes);

        app.call("run.stop", json!({})).await.unwrap();
        sleep(PATCHED).await;
        app.core.seen();
        app.call("run.begin", json!({})).await.unwrap();
        sleep(PATCHED).await;
        assert_eq!(app.core.seen(), [""; 0], "from a client that came back");
        assert!(!app.status().running, "the user stopped it");
    }
}

#[tokio::test]
async fn a_start_downloads_a_missing_profile_without_the_rules_it_lacks() {
    let app = app(true, || {}).await;
    let home = app.base.app.home.path();
    fs::remove_file(home.join("profiles/1.yaml")).unwrap();
    app.core.serve(SERVED);
    app.edit("/appSettingProps/autoRun", json!(true)).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    let download = call_in(&seen, "web.get");
    assert!(download.contains(r#""proxied":false"#), "{seen:?}");
    assert!(app.config_in(&seen).contains("Served"));
    assert!(home.join("profiles/1.yaml").exists());
}

#[tokio::test]
async fn a_profile_picked_during_the_first_config_is_the_next() {
    let mut second = profile("http://sub.example.org/");
    second["id"] = 2.into();
    let mut rows = rows();
    rows["profiles"].as_array_mut().unwrap().push(second);
    let app = app_with(&rows, true, || {}).await;
    app.write_profile(2, "proxies: [{name: Second, type: direct}]\n");
    app.edit("/currentProfileId", json!(1)).await;
    app.core.next("config.apply", Reply::Withheld);
    app.call("run.begin", json!({})).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("First"));
    app.edit("/currentProfileId", json!(2)).await;
    sleep(Duration::from_millis(50)).await;
    assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
    let applied = json!({"warnings": []});
    app.core.release("config.apply", Reply::Result(applied));
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("Second"));
}

#[tokio::test]
async fn an_app_that_did_not_end_well_runs_no_config_until_asked() {
    let asks = [
        ("run.start", json!({})),
        ("run.apply", json!({})),
        ("settings.edit", json!({"set": {"/currentProfileId": 1}})),
    ];
    for (name, params) in asks {
        let app = app(true, || {}).await;
        app.edit("/appSettingProps/autoRun", json!(true)).await;
        app.core.serve("proxies: []\n");
        app.call("run.begin", json!({"after_crash": true}))
            .await
            .unwrap();
        let mut seen = app.seen_to("core.init").await;
        let of = json!({"kind": "profile", "id": 1});
        app.call("resources.update", of).await.unwrap();
        sleep(PATCHED).await;
        seen.extend(app.core.seen());
        assert!(!call_in(&seen, "web.get").is_empty(), "{seen:?}");
        for method in ["config.apply", "engine.start"] {
            assert_eq!(call_in(&seen, method), "", "{name}");
        }
        app.call(name, params).await.unwrap();
        app.seen_to("config.apply").await;
    }
}

#[tokio::test]
async fn a_begin_waits_for_the_settings() {
    let (open, wait) = mpsc::channel::<()>();
    let app = app(true, move || wait.recv().unwrap()).await;
    let networks = json!([{"ssid": "Home", "action": "pause"}]);
    let paused = json!({"enable": true, "networks": networks});
    let edit = json!({"set": {"/onDemand": paused, "/appSettingProps/autoRun": true}});
    let edited = app.call("settings.edit", edit);
    let begun = async {
        sleep(Duration::from_millis(50)).await;
        let wifi = app
            .call("run.network", json!({"kind": "wifi", "ssid": "Home"}))
            .await;
        wifi.and(app.call("run.begin", json!({})).await)
    };
    let opened = async {
        sleep(Duration::from_millis(200)).await;
        assert_eq!(app.core.seen(), [""; 0]);
        open.send(()).unwrap();
    };
    let (edited, begun, ()) = tokio::join!(edited, begun, opened);
    edited.and(begun).unwrap();
    app.seen_to("config.apply").await;
    let status = app.status();
    assert!(status.running && status.suspended);
}

#[tokio::test]
async fn two_networks_that_look_alike_are_two_reports() {
    let app = app(true, || {}).await;
    let sample = golden("wire/network");
    let told = || app.call("run.default_network", sample["told"].clone());
    told().await.unwrap();
    let shown = || {
        let (published, _) = app.engine.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"]["network"].clone()
    };
    assert_eq!(shown(), sample["topic"]);
    told().await.unwrap();
    assert_eq!(shown()["number"], 2);
}

#[tokio::test]
async fn an_edit_reaches_the_core() {
    let app = app(true, || {}).await;
    app.call("run.begin", json!({"after_crash": true}))
        .await
        .unwrap();
    app.call("run.apply", json!({})).await.unwrap();
    app.core.seen();

    app.edit("/patchClashConfig/tun/enable", json!(true)).await;
    let seen = app.seen_to("config.patch").await;
    let patch = call_in(&seen, "config.patch");
    assert!(patch.contains(r#""tun":{"#), "{patch}");
    assert!(
        !patch.contains(r#""enable":true"#),
        "not a phone's: {patch}"
    );

    app.edit("/currentProfileId", json!(1)).await;
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("First"));

    app.edit("/themeProps/pureBlack", json!(true)).await;
    sleep(PATCHED).await;
    assert_eq!(app.core.seen(), [""; 0]);

    let refused = app.call("settings.edit", json!({"set": {"/nothing": 1}}));
    assert_eq!(refused.await.unwrap_err().data.kind(), "invalid_params");
}

fn moded(seq: u64, mode: &str) -> Json {
    let mut change = json!(general(seq));
    (change["type"], change["mode"]) = ("general".into(), mode.into());
    json!({"type": "stateChanged", "seq": seq, "origin": "controller", "change": change})
}

#[tokio::test]
async fn a_setting_changed_as_the_core_tells_its_own_stays_changed() {
    let app = app(false, || {}).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    sleep(PATCHED).await;
    let mode = "/patchClashConfig/mode";
    assert_eq!(app.setting(mode), "rule");

    let held = Hold::on(&app.engine.sources.state);
    let edits = json!({"set": {mode: "global"}});
    let edited = app.ask("settings.edit", edits);
    app.core.event("events.watch", moded(9, "direct"));
    sleep(PATCHED).await;
    drop(held);
    edited.await.unwrap();
    app.base.app.rows(&PROFILES).await;
    assert_eq!(app.setting(mode), "global");
}

#[tokio::test]
async fn what_the_last_core_told_does_not_undo_an_edit_as_the_next_opens() {
    let mut app = app(false, || {}).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    sleep(PATCHED).await;
    let all_that_can = async || {
        for _ in 0..200 {
            yield_now().await;
        }
    };

    let mode = "/patchClashConfig/mode";
    let before_edit = Hold::on(&app.engine.sources.state);
    let edited = app.ask("settings.edit", json!({"set": {mode: "global"}}));
    let before_save = Hold::on(&app.engine.sources.state);
    app.core.event("events.watch", moded(9, "direct"));
    all_that_can().await;
    drop(before_edit);
    edited.await.unwrap();
    app.core.end();
    until(|| app.engine.sources.relay.caller().is_none()).await;
    // What the next one tells would hide what the last one's did.
    for _ in 0..4 {
        app.core.next("config.general", Reply::Withheld);
    }
    app._serving = attach(&mut app.base.ports[0], &app.core).await;
    all_that_can().await;
    drop(before_save);
    app.base.app.rows(&PROFILES).await;
    assert_eq!(app.setting(mode), "global");
}

#[tokio::test]
async fn a_start_gives_the_core_no_config_it_runs() {
    let app = app(true, || {}).await;
    app.edit("/appSettingProps/autoRun", json!(false)).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    sleep(PATCHED).await;
    app.core.seen();
    for name in ["run.start", "run.stop", "run.start"] {
        app.call(name, json!({})).await.unwrap();
        sleep(PATCHED).await;
        assert_eq!(call_in(&app.core.seen(), "config.apply"), "", "{name}");
    }
}

#[tokio::test]
async fn global_mode_shows_its_one_group() {
    let app = app(true, || {}).await;
    app.edit("/currentProfileId", json!(1)).await;
    let before = app.group().await;
    app.edit("/patchClashConfig/mode", json!("direct")).await;
    assert_eq!(app.group().await, before);
    app.edit("/patchClashConfig/mode", json!("global")).await;
    assert_eq!(app.group().await, "GLOBAL");
    app.edit("/patchClashConfig/mode", json!("rule")).await;
    assert_eq!(app.group().await, "GLOBAL");
}

#[tokio::test]
async fn the_system_says_whether_its_own_service_runs() {
    let mut app = app_on("ios", &rows(), false, || {}).await;
    let _reader = attach(&mut app.base.ports[1], &Arc::default()).await;
    for name in ["run.start", "run.stop", "run.restart"] {
        let refused = app.call(name, json!({})).await.unwrap_err();
        assert_eq!(refused.data.kind(), "unsupported", "{name}");
    }
    app.call("run.observed", json!({"startedAt": 7}))
        .await
        .unwrap();
    app.edit("/appSettingProps/autoRun", json!(true)).await;
    app.call("run.begin", json!({})).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    let status = app.status();
    assert_eq!((status.running, status.started_at), (true, Some(7)));
    assert_eq!(call_in(&seen, "engine.start"), "");
    app.call("run.observed", json!({"startedAt": null}))
        .await
        .unwrap();
    assert!(!app.status().running);
}

#[tokio::test]
async fn what_was_asked_of_the_system_stays_until_it_says_what_runs() {
    let mut app = app_on("ios", &rows(), false, || {}).await;
    let _reader = attach(&mut app.base.ports[1], &Arc::default()).await;
    let asked = json!({"running": true});
    app.call("run.pending", asked).await.unwrap();
    let status = app.status();
    let facts = (status.running, status.started_at);
    assert_eq!((status.pending_run, facts), (Some(true), (false, None)));
    app.call("run.observed", json!({"startedAt": 7}))
        .await
        .unwrap();
    assert_eq!(app.status().pending_run, None);
}

pub(super) fn running() -> Reply {
    Reply::Result(json!({"sub": 1, "snapshot": {"state": "running"}}))
}

#[tokio::test]
async fn a_core_started_with_the_config_is_not_given_it_again() {
    for (started_with, changes, picks) in [
        (true, false, false),
        (false, false, false),
        (true, true, false),
        (true, false, true),
    ] {
        let app = app(false, || {}).await;
        app.edit("/currentProfileId", json!(1)).await;
        // As the Core says of the config it runs.
        app.edit("/patchClashConfig/log-level", json!("info")).await;
        app.write_profile(
            1,
            "listeners: [{name: L, type: socks, port: 7}]\nproxies: []\n",
        );
        let made = app.answer("run.compose", json!({})).await.unwrap();
        config_in(&made["apply"].to_string(), app.base.app.home.path());
        assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
        if changes {
            app.write_profile(1, "rules: ['MATCH,DIRECT']\n");
        }

        if picks {
            let pick = json!({"profile": 1, "group": "Auto", "proxy": "One"});
            app.call("run.pick", pick).await.unwrap();
        }

        app.core.next("engine.state", running());
        let number = started_with.then_some(&made["number"]);
        let observed = json!({"startedAt": 7, "startedWith": number});
        app.call("run.observed", observed).await.unwrap();
        app.call("run.begin", json!({})).await.unwrap();
        until(|| app.status().applies > 0).await;
        let seen = app.core.seen();
        let is_given = !call_in(&seen, "config.apply").is_empty();
        let expected = !started_with || changes || picks;
        assert_eq!(is_given, expected, "{seen:?}");
        let status = app.status();
        assert!(matches!(status.applied, Applied::Profile { .. }));
        assert_eq!(
            status.left_out.ignored_inbounds,
            if changes { 0 } else { 1 }
        );

        if !changes {
            app.call("run.apply", json!({})).await.unwrap();
            assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
        }
    }
}

#[tokio::test]
async fn a_config_that_cannot_be_made_starts_nothing_and_leaves_a_core_the_empty_one() {
    let app = app(false, || {}).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.write_profile(1, "rules: ['MATCH,gone']\n");
    let refused = app.answer("run.compose", json!({})).await.unwrap_err();
    assert!(refused.message.contains("gone"), "{refused}");
    assert_eq!(refused.data.kind(), "rejected");
    app.core.next("engine.state", running());
    let observed = json!({"startedAt": 7, "startedWith": null});
    app.call("run.observed", observed).await.unwrap();
    app.call("run.begin", json!({})).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    let sent = call_in(&seen, "config.apply");
    assert!(sent.contains(r#"{"source":{"fallback":{"#), "{sent}");
}

#[tokio::test]
async fn a_config_is_made_while_another_waits_for_a_download() {
    let app = app(false, || {}).await;
    let home = app.base.app.home.path();
    app.edit("/currentProfileId", json!(1)).await;
    fs::remove_file(home.join("profiles/1.yaml")).unwrap();
    app.core.serve("proxies: []\n");
    app.core.next("web.get", Reply::Withheld);
    let mut waiting = pin!(app.answer("run.compose", json!({})));
    let waits = timeout(Duration::from_millis(100), &mut waiting).await;
    assert!(waits.is_err());
    app.answer("run.compose", json!({})).await.unwrap();
}

#[tokio::test]
async fn a_core_the_system_started_is_not_given_its_config_again_when_the_app_is_back() {
    let mut app = app_on("ios", &rows(), false, || {}).await;
    let _reader = attach(&mut app.base.ports[1], &Arc::default()).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.edit("/patchClashConfig/log-level", json!("info")).await;
    app.call("run.observed", json!({"startedAt": 7}))
        .await
        .unwrap();
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    sleep(PATCHED).await;
    for (started_at, has_config) in [(7, true), (7, false), (8, true)] {
        let is_given = started_at == 8 || !has_config;
        app.core.end();
        until(|| app.status().core != CoreState::Connected).await;
        app.call("run.observed", json!({"startedAt": started_at}))
            .await
            .unwrap();
        if has_config {
            app.core.next("engine.state", running());
        }
        app.core.seen();
        let applies = app.status().applies;
        app._serving = attach(&mut app.base.ports[0], &app.core).await;
        until(|| app.status().applies > applies).await;
        let seen = app.core.seen();
        assert_eq!(
            !call_in(&seen, "config.apply").is_empty(),
            is_given,
            "{seen:?}"
        );
        assert!(matches!(app.status().applied, Applied::Profile { .. }));
    }
}

#[tokio::test]
async fn a_pause_the_system_holds_is_judged_here_and_can_be_stopped() {
    let mut app = app_on("ios", &rows(), false, || {}).await;
    let _reader = attach(&mut app.base.ports[1], &Arc::default()).await;
    app.edit("/onDemand/enable", json!(true)).await;
    app.edit("/onDemand/wifi", json!("pause")).await;
    let home = json!({"kind": "wifi", "ssid": "home"});
    app.call("run.network", home).await.unwrap();
    let observed = |held: bool| json!({"startedAt": null, "held": held});
    let facts = |status: Status| (status.running, status.suspended, status.resumed);

    app.call("run.observed", observed(true)).await.unwrap();
    assert_eq!(facts(app.status()), (true, true, false));
    app.call("run.resume", json!({"on": true})).await.unwrap();
    assert_eq!(facts(app.status()), (true, true, true), "it is still down");
    let composed = app.answer("run.compose", json!({})).await.unwrap();
    assert_eq!(
        composed["pausesHere"], false,
        "a restart of a resumed run starts it"
    );
    let edits = app.status().config_edits;
    let pick = json!({"profile": 1, "group": "Auto", "proxy": "One"});
    app.call("run.pick", pick).await.unwrap();
    assert!(
        app.status().config_edits > edits,
        "the app leaves the start again"
    );
    let up = json!({"startedAt": 7, "tunnelUp": true, "held": false});
    app.call("run.observed", up).await.unwrap();
    assert_eq!(facts(app.status()), (true, false, true));
    let away = json!({"kind": "cellular", "ssid": null});
    app.call("run.network", away).await.unwrap();
    assert_eq!(facts(app.status()), (true, false, false));
    let back = json!({"kind": "wifi", "ssid": "home"});
    app.call("run.network", back).await.unwrap();
    assert_eq!(facts(app.status()), (true, true, false));

    app.call("run.observed", observed(false)).await.unwrap();
    assert!(!app.status().running);
}

#[tokio::test]
async fn a_system_is_told_what_the_rules_say_while_it_holds_the_run_down() {
    let app = app_on("ios", &rows(), false, || {}).await;
    app.edit("/onDemand/enable", json!(true)).await;
    app.edit("/onDemand/wifi", json!("pause")).await;
    let home = json!({"kind": "wifi", "ssid": "home"});
    app.call("run.network", home.clone()).await.unwrap();
    let held = json!({"startedAt": null, "held": true});
    app.call("run.observed", held).await.unwrap();
    let facts = || {
        let (published, _) = app.engine.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        let told = published["topics"]["on_demand"]["paused"].as_bool();
        let status = app.status();
        assert!(status.running && status.suspended, "it is still down");
        (told, status.can_resume)
    };
    assert_eq!(facts(), (Some(true), true));

    let runs = json!([{"ssid": "home", "action": "run"}]);
    app.edit("/onDemand/networks", runs).await;
    assert_eq!(facts(), (Some(false), false), "the network is to run");
    app.edit("/onDemand/networks", json!([])).await;
    assert_eq!(facts(), (Some(true), true));

    app.call("run.resume", json!({"on": true})).await.unwrap();
    assert_eq!(facts(), (Some(false), false), "it is resumed");
    app.call("run.resume", json!({"on": false})).await.unwrap();
    assert_eq!(facts(), (Some(true), true), "the resume is taken back");

    let cellular = json!({"kind": "cellular", "ssid": null});
    app.call("run.network", cellular).await.unwrap();
    assert_eq!(facts(), (Some(false), false), "another network");
    app.call("run.network", home).await.unwrap();
    assert_eq!(facts(), (Some(true), true));

    app.edit("/onDemand/enable", json!(false)).await;
    assert_eq!(facts(), (None, false), "on demand is off");
}

#[tokio::test]
async fn what_the_system_holds_down_is_paused_in_a_network_without_a_name() {
    let app = app_on("ios", &rows(), false, || {}).await;
    app.edit("/onDemand/enable", json!(true)).await;
    let home = json!([{"ssid": "home", "action": "pause"}]);
    app.edit("/onDemand/networks", home).await;
    let nameless = json!({"kind": "wifi", "ssid": null});
    let observed = |held: bool| json!({"startedAt": null, "held": held});
    let facts = |status: Status| (status.running, status.suspended, status.can_resume);

    app.call("run.observed", observed(true)).await.unwrap();
    assert_eq!(facts(app.status()), (true, true, false));
    app.call("run.network", nameless).await.unwrap();
    assert_eq!(facts(app.status()), (true, true, false));

    app.edit("/onDemand/enable", json!(false)).await;
    app.call("run.observed", observed(false)).await.unwrap();
    assert_eq!(facts(app.status()), (false, false, false));
}

#[tokio::test]
async fn a_port_is_closed_to_the_tailnet_without_a_wait() {
    let app = app(false, || {}).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.edit("/tailscale/enable", json!(true)).await;
    app.edit("/mcp/enable", json!(true)).await;
    app.edit("/mcp/allowTailscale", json!(true)).await;
    app.call("run.begin", json!({})).await.unwrap();
    let table = |seen: &[String]| {
        let (_, sent) = call_in(seen, "config.apply").split_once(' ').unwrap();
        let sent: Json = serde_json::from_str(sent).unwrap();
        sent["source"]["whole"]["tailscaleInbound"]["tcp"].clone()
    };
    assert_eq!(table(&app.seen_to("config.apply").await), json!([9191]));
    for (path, value, tcp) in [
        ("/mcp/allowTailscale", json!(false), json!([])),
        ("/mcp/allowTailscale", json!(true), json!([9191])),
        ("/mcp/port", json!(9292), json!([9292])),
        ("/mcp/enable", json!(false), json!([])),
        ("/mcp/enable", json!(true), json!([9292])),
    ] {
        app.applied().await;
        sleep(PATCHED).await;
        app.core.seen();
        app.edit(path, value).await;
        let seen = timeout(PATCHED, app.seen_to("config.apply")).await;
        assert_eq!(table(&seen.expect(path)), tcp, "{path}");
    }

    app.applied().await;
    sleep(PATCHED).await;
    app.core.seen();
    app.edit("/patchClashConfig/mixed-port", json!(9292)).await;
    let seen = app.seen_to("config.patch").await;
    assert_eq!(table(&seen), json!([]), "ahead of the patch");

    app.applied().await;
    app.core.seen();
    app.edit("/tailscale/hostname", json!("phone")).await;
    sleep(PATCHED).await;
    assert_eq!(call_in(&app.core.seen(), "config.apply"), "", "it waits");
    app.seen_to("config.apply").await;
}

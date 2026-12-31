use std::fs;
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use concord_inbound::{ListenerId, NamedListener};
use concord_proto::ApiError;
use rusqlite::Connection;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::watch;
use tokio::task::JoinHandle;
use tokio::time::sleep;

use super::control::call_in;
use super::host::{device, opened};
use crate::engine::control::Engine;
use crate::engine::ground;
use crate::engine::served::CoreHere;
use crate::relay::CorePort;
use crate::run::status::{Applied, CoreState, Status, SYSTEM_PROXY};
use crate::run::tests::core::{attach, general, until, Answer, Script};
use crate::tests::fetch::profile;
use crate::tests::golden;
use crate::tests::host::App;
use crate::{Device, Host};

const A_WHILE: Duration = Duration::from_millis(150);
const PATCHED: Duration = Duration::from_millis(800);

/// A host on Android, whose service this stands in for.
pub(crate) struct Phone {
    pub home: TempDir,
    host: Arc<Host>,
    pub app: App,
    here: CoreHere,
    pub core: Arc<Script>,
    serving: JoinHandle<()>,
    follows: Option<watch::Receiver<()>>,
}

async fn phone() -> Phone {
    phone_with(opened()).await
}

pub(crate) async fn phone_with(opened: (TempDir, Arc<Host>, CorePort)) -> Phone {
    let device = Device {
        developer_build: false,
        ..device("android")
    };
    phone_as(opened, device).await
}

async fn phone_as((home, host, port): (TempDir, Arc<Host>, CorePort), mut device: Device) -> Phone {
    device.kept_usage = Some(home.path().join("kept"));
    let mut here = host.serve_core(device, port, |_| ());
    let core = Arc::<Script>::default();
    Phone {
        serving: attach(&mut here.port, &core).await,
        app: App::greeted(&host).await,
        follows: host.follow_requests(),
        home,
        host,
        here,
        core,
    }
}

impl Phone {
    pub fn engine(&self) -> &Arc<Engine> {
        self.host.engine.get().unwrap()
    }

    fn status(&self) -> Status {
        self.engine().sources.status.get().unwrap().status()
    }

    fn is_settled(&self) -> bool {
        self.engine().core.run().is_settled()
    }

    pub fn topic(&self, name: &str) -> Json {
        let (published, _) = self.engine().topics.watch();
        let mut published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"][name].take()
    }

    fn is_asked_for(&self) -> bool {
        let ask = &self.topic("ground")["ask"];
        !ask.is_null() && ask != "leave"
    }

    /// Until it is asked to have it `up`, or to take it down.
    pub async fn asked(&self, up: bool) {
        until(|| self.is_asked_for() == up).await;
    }

    fn step(&self) -> u64 {
        self.topic("ground")["id"].as_u64().unwrap()
    }

    async fn answer(&mut self, step: u64, ok: Json) {
        let answer = json!({"tell": "answer", "id": step, "ok": ok});
        self.call("ground.tell", answer).await;
    }

    async fn fail(&mut self, step: u64) {
        let failed = json!({"code": "service", "message": "no"});
        let answer = json!({"tell": "answer", "id": step, "failed": failed});
        self.call("ground.tell", answer).await;
    }

    async fn lost(&mut self, step: u64) {
        let lost = json!({"tell": "lost", "id": step});
        self.call("ground.tell", lost).await;
    }

    /// Allows all the user is asked, up to the service that is to be started.
    async fn establishing(&mut self) -> u64 {
        loop {
            let step = self.step();
            let ok = match self.topic("ground")["ask"].as_str() {
                Some("permission") => json!({"notifications": "GRANTED"}),
                Some("consent") => json!({"vpn": true}),
                _ => return step,
            };
            self.answer(step, ok).await;
        }
    }

    pub async fn up(&mut self) {
        let step = self.establishing().await;
        self.answer(step, json!({})).await;
    }

    pub async fn down(&mut self) {
        let step = self.step();
        self.answer(step, json!({})).await;
    }

    async fn call(&mut self, method: &str, params: Json) {
        self.app.result(method, params).await;
    }

    async fn start(&mut self, trusted_ca: &str) {
        self.call("run.start", json!({"trusted_ca": trusted_ca}))
            .await;
    }

    pub async fn runs(&mut self) {
        self.start("AB").await;
        self.asked(true).await;
        self.up().await;
        until(|| self.status().ready).await;
    }

    async fn stops(&mut self) {
        self.call("run.stop", json!({})).await;
        self.asked(false).await;
        self.down().await;
        until(|| !self.status().ready).await;
    }

    async fn lose_core(&mut self) {
        self.core.end();
        (&mut self.serving).await.unwrap();
    }

    fn notices(&self) -> Vec<Json> {
        let notices = self.topic("notices").as_array().cloned();
        let notices = notices.unwrap_or_default().into_iter();
        notices.map(|mut notice| notice["kind"].take()).collect()
    }
}

#[tokio::test]
async fn each_start_without_the_app_has_its_config_before_the_vpn() {
    let mut phone = phone().await;
    for trusted_ca in ["AB", ""] {
        phone.core.next("config.apply", Answer::Withheld);
        phone.start(trusted_ca).await;
        let seen = phone.core.seen_to("config.apply").await;
        let replay = call_in(&seen, "config.apply").to_owned();
        let trusts = format!(r#""mitmTrustedCa":"{trusted_ca}""#);
        assert!(replay.contains(&trusts), "{replay}");
        sleep(A_WHILE).await;
        assert!(!phone.is_asked_for(), "the config may be the empty one");
        let taken = Answer::Result(json!({"warnings": []}));
        phone.core.release("config.apply", taken);

        phone.asked(true).await;
        sleep(A_WHILE).await;
        assert_eq!(phone.core.count("engine.start"), 0, "there is no VPN yet");
        assert!(!phone.is_settled(), "there is no VPN yet");
        phone.up().await;
        phone.core.seen_to("engine.start").await;
        until(|| phone.is_settled()).await;

        phone.call("run.stop", json!({})).await;
        phone.asked(false).await;
        sleep(A_WHILE).await;
        assert_eq!(phone.core.count("engine.stop"), 0, "the VPN is still up");
        phone.down().await;
        phone.core.seen_to("engine.stop").await;
    }
}

#[tokio::test]
async fn the_empty_config_is_not_started_with() {
    let mut phone = phone().await;
    let mut emptied = general(1);
    emptied.fell_back = true;
    for _ in 0..4 {
        phone
            .core
            .next("config.general", Answer::Result(json!(emptied)));
    }
    phone.start("AB").await;
    until(|| !phone.notices().is_empty()).await;
    assert_eq!(phone.notices(), ["apply_failed"]);
    until(|| !phone.status().running).await;
    sleep(A_WHILE).await;
    assert!(!phone.is_asked_for());
}

#[tokio::test]
async fn the_last_of_quick_starts_and_stops_holds() {
    let mut phone = phone().await;
    phone.start("AB").await;
    phone.asked(true).await;
    let stale = phone.establishing().await;
    phone.call("run.stop", json!({})).await;
    phone.asked(false).await;
    phone.start("AB").await;
    phone.answer(stale, json!({})).await;
    phone.down().await;
    phone.asked(true).await;
    let second = phone.establishing().await;
    assert_ne!(stale, second);
    phone.fail(stale).await;
    phone.lost(stale).await;
    phone.answer(second, json!({})).await;
    until(|| phone.status().ready).await;

    phone.lost(second).await;
    phone.asked(false).await;
    assert!(!phone.status().running, "another app took the VPN");
    assert_eq!(phone.notices(), [""; 0]);
    phone.down().await;

    phone.start("AB").await;
    phone.asked(true).await;
    let third = phone.establishing().await;
    phone.fail(third).await;
    phone.asked(false).await;
    phone.down().await;
    until(|| !phone.status().running && phone.is_settled()).await;
    assert_eq!(phone.notices(), ["start_failed"]);
}

#[tokio::test]
async fn a_run_that_ended_as_it_came_up_is_over() {
    let mut phone = phone().await;
    phone.start("AB").await;
    phone.asked(true).await;
    let engine = phone.engine().clone();
    let step = phone.establishing().await;
    let told = [
        json!({"tell": "lost", "id": step}),
        json!({"tell": "answer", "id": step, "ok": {}}),
    ];
    let told = told.map(|params| {
        let params = RawValue::from_string(params.to_string()).unwrap();
        ground::find("ground.tell").unwrap()(&engine, Some(params))
    });
    // Both are there before the host looks.
    thread::sleep(A_WHILE);
    for told in told {
        told.await.unwrap();
    }
    phone.asked(false).await;
    phone.down().await;
    until(|| !phone.status().running).await;
}

#[tokio::test]
async fn each_vpn_names_the_address_the_core_is_to_listen_on() {
    let mut phone = phone().await;
    let mut last = Json::Null;
    for _ in 0..2 {
        phone.runs().await;
        let options = phone.topic("ground")["options"].take();
        let access = &options["accessControlProps"];
        assert_eq!(access["acceptList"], json!(["FlClash"]));
        assert_eq!(access["rejectList"], json!([]));
        let (host, port) = (options["proxyHost"].as_str(), &options["proxyPort"]);
        let address = json!(format!("{}:{port}", host.unwrap()));
        let seen = phone.core.seen();
        let started = format!("engine.start {}", json!({"systemProxy": address}));
        assert!(seen.contains(&started), "{address} in {seen:?}");
        assert_eq!(json!(phone.status().system_proxy), address);
        assert_ne!(address, last);
        last = address;
        phone.stops().await;
        assert_eq!(phone.status().system_proxy, None);
    }
}

#[tokio::test]
async fn a_vpn_does_not_stay_up_where_the_core_cannot_listen_for_it() {
    let address = "127.0.0.1:1".parse().unwrap();
    let id = NamedListener::system_proxy(address, 7890).id;
    assert_eq!(id, ListenerId::Default(SYSTEM_PROXY));
    let mut phone = phone().await;
    phone.runs().await;
    let fault = json!({
        "service": "listener", "name": "system-proxy", "reason": "address_in_use", "message": "in use",
    });
    let state = json!({"state": "running", "faults": [fault]});
    phone.core.event("engine.state", state);
    phone.asked(false).await;
    phone.down().await;
    until(|| !phone.status().running).await;
    assert_eq!(phone.notices(), ["tun_failed"]);
}

#[tokio::test]
async fn a_boot_asks_the_user_nothing_and_a_start_of_theirs_may() {
    let mut phone = phone().await;
    phone.call("run.start", json!({"quiet": true})).await;
    phone.asked(true).await;
    assert_eq!(phone.topic("ground")["ask"], "consent");
    assert_eq!(phone.topic("ground")["quiet"], true);
    let step = phone.step();
    phone.answer(step, json!({"vpn": false})).await;
    phone.asked(false).await;
    phone.down().await;
    assert_eq!(phone.notices(), [""; 0]);

    phone.start("AB").await;
    phone.asked(true).await;
    assert_eq!(phone.topic("ground")["ask"], "permission");
}

#[tokio::test]
async fn the_host_judges_what_the_user_granted() {
    let mut phone = phone().await;
    for (notifications, vpn, may, told) in [
        ("GRANTED", true, true, &[][..]),
        ("DENIED", true, true, &[]),
        ("ABANDONED", true, false, &[]),
        ("GRANTED", false, false, &["start_failed"]),
    ] {
        phone.start("AB").await;
        phone.asked(true).await;
        let permission = phone.step();
        let abandoned = json!({"notifications": "ABANDONED"});
        phone.answer(permission - 1, abandoned).await;
        assert_eq!(phone.step(), permission, "it answered the step before");
        let answer = json!({"notifications": notifications});
        phone.answer(permission, answer).await;
        if notifications != "ABANDONED" {
            assert_eq!(phone.topic("ground")["ask"], "consent");
            let consent = phone.step();
            phone.answer(consent, json!({"vpn": vpn})).await;
        }
        if may {
            assert_eq!(phone.topic("ground")["ask"], "establish");
            phone.call("run.stop", json!({})).await;
        }
        phone.asked(false).await;
        phone.down().await;
        until(|| !phone.status().running && phone.is_settled()).await;
        assert_eq!(phone.notices(), told, "{notifications} {vpn}");
    }
}

#[tokio::test]
async fn the_ca_the_phone_trusts_is_the_one_to_decrypt_with() {
    let mut phone = phone().await;
    for fingerprint in [json!("AB"), json!(null)] {
        let found = json!({"fingerprint": fingerprint});
        phone.call("trust.found", found).await;
        let held = phone.topic("patchClashConfig")["mitm"]["trusted-fingerprint"].take();
        assert_eq!(held, fingerprint);
    }
}

#[tokio::test]
async fn the_start_at_boot_is_what_the_setting_says() {
    let mut phone = phone().await;
    until(|| phone.topic("starts_at_boot") == false).await;
    for on in [true, false] {
        let edits = json!({"set": {"/appSettingProps/autoLaunch": on}});
        phone.call("settings.edit", edits).await;
        assert_eq!(phone.topic("starts_at_boot"), on);
    }
}

#[tokio::test]
async fn a_build_to_develop_with_does_not_start_at_boot() {
    for (developer_build, debug) in [(true, false), (false, true)] {
        let device = Device {
            developer_build,
            debug,
            ..device("android")
        };
        let mut phone = phone_as(opened(), device).await;
        until(|| phone.topic("starts_at_boot") == false).await;
        let edits = json!({"set": {"/appSettingProps/autoLaunch": true}});
        phone.call("settings.edit", edits).await;
        assert_eq!(phone.topic("starts_at_boot"), false);
    }
}

/// Android's `SharedStateTest` reads the sample.
#[tokio::test]
async fn the_service_is_told_what_to_show_and_finds_it_with_no_host() {
    let mut phone = phone().await;
    let file = phone.home.path().join("service.json");
    let kept = || serde_json::from_str::<Json>(&fs::read_to_string(&file).unwrap()).unwrap();
    until(|| phone.topic("service_look")["stopText"] == "停止").await;
    assert_eq!(phone.topic("service_look")["currentProfileName"], "");

    let mut row = profile("");
    row["label"] = "Home".into();
    row.as_object_mut().unwrap().remove("extend_type");
    phone.call("profiles.create", json!({"row": row})).await;
    until(|| phone.topic("service_look")["currentProfileName"] == "Home").await;
    let work = json!({"id": 1, "set": {"label": "Work"}});
    phone.call("profiles.update", work).await;
    let set = json!({
        "/appSettingProps/onlyStatisticsProxy": true,
        "/appSettingProps/showNotificationStopAction": false,
        "/patchClashConfig/mitm/enable": true,
    });
    phone.call("settings.edit", json!({"set": set})).await;
    until(|| phone.topic("service_look")["mitm"] == true).await;
    sleep(A_WHILE).await;
    let french = json!({"language": "fr-CA"});
    phone.call("ui.language", french).await;
    let sample = golden("wire/service_look");
    until(|| phone.topic("service_look") == sample).await;
    until(|| kept() == sample).await;

    let set = json!({"/appSettingProps/locale": "en"});
    phone.call("settings.edit", json!({"set": set})).await;
    until(|| kept()["stopText"] == "Stop").await;
}

#[tokio::test]
async fn what_the_service_shows_is_written_as_it_changes_and_goes_with_the_data() {
    let mut phone = phone().await;
    let file = phone.home.path().join("service.json");
    until(|| file.exists()).await;
    let written = || fs::metadata(&file).unwrap().modified().unwrap();
    let first = written();
    sleep(A_WHILE).await;
    let set = json!({"/appSettingProps/hidden": true});
    phone.call("settings.edit", json!({"set": set})).await;
    sleep(A_WHILE).await;
    assert_eq!(written(), first);

    let set = json!({"/appSettingProps/onlyStatisticsProxy": true});
    phone.call("settings.edit", json!({"set": set})).await;
    phone.host.erase().await.unwrap();
    sleep(A_WHILE).await;
    assert!(!file.exists());
}

#[tokio::test]
async fn a_service_that_is_gone_is_not_waited_for() {
    let mut phone = phone().await;
    phone.runs().await;
    phone.follows = None;
    until(|| !phone.status().running).await;
    phone.core.seen_to("engine.stop").await;

    phone.follows = phone.host.follow_requests();
    phone.runs().await;
}

#[tokio::test]
async fn a_core_is_connecting_until_it_is_set_up_or_gone() {
    let mut phone = phone().await;
    phone.lose_core().await;
    phone.call("run.begin", json!({})).await;
    for is_lost in [true, false, true] {
        phone.core = Arc::default();
        phone.core.next("core.init", Answer::Withheld);
        phone.serving = attach(&mut phone.here.port, &phone.core).await;
        phone.core.seen_to("core.init").await;
        assert_eq!(phone.status().core, CoreState::Connecting);
        assert!(!phone.is_settled());
        if !is_lost {
            phone.core.release("core.init", Answer::Result(json!({})));
            until(|| phone.status().core == CoreState::Connected).await;
        }
        phone.lose_core().await;
        until(|| phone.status().core == CoreState::Disconnected).await;
    }
}

#[tokio::test]
async fn a_stop_takes_the_vpn_down_without_a_core() {
    for is_up in [true, false] {
        let mut phone = phone().await;
        phone.start("AB").await;
        phone.asked(true).await;
        if is_up {
            phone.up().await;
            until(|| phone.status().ready).await;
        }
        phone.lose_core().await;
        phone.call("run.stop", json!({})).await;
        phone.asked(false).await;
        phone.down().await;

        phone.core = Arc::default();
        phone.serving = attach(&mut phone.here.port, &phone.core).await;
        sleep(A_WHILE).await;
        assert_eq!(phone.core.count("engine.start"), 0, "nothing is to run");
        assert!(!phone.is_asked_for());
    }
}

#[tokio::test]
async fn a_vpn_that_was_not_taken_down_is_shown_as_on_until_it_is() {
    let mut phone = phone().await;
    phone.runs().await;
    phone.call("run.stop", json!({})).await;
    phone.asked(false).await;
    let left = phone.step();
    phone.fail(left).await;
    until(|| phone.notices() == ["stop_failed"]).await;
    assert!(phone.status().running && phone.status().ready);
    assert!(phone.is_settled());
    assert_eq!(phone.core.count("engine.stop"), 0, "the VPN is still up");

    phone.call("run.toggle", json!({})).await;
    until(|| phone.step() != left).await;
    assert_eq!(phone.topic("ground")["ask"], "leave");
    phone.down().await;
    until(|| !phone.status().ready).await;
    assert!(!phone.status().running);
    assert_eq!(phone.notices(), ["stop_failed"]);
}

#[tokio::test]
async fn a_vpn_taken_down_at_a_later_try_is_shown_as_off() {
    for (has_core, next_core, refuses) in [
        (true, false, false),
        (true, true, false),
        (false, false, false),
        (true, false, true),
    ] {
        let mut phone = phone().await;
        if has_core {
            phone.runs().await;
            phone.call("run.stop", json!({})).await;
        } else {
            phone.core.next("engine.start", Answer::Withheld);
            phone.start("AB").await;
            phone.asked(true).await;
            phone.up().await;
            phone.core.seen_to("engine.start").await;
            phone.lose_core().await;
        }
        let mut left = 0;
        while !phone.notices().contains(&json!("stop_failed")) {
            if phone.topic("ground")["ask"] == "leave" && phone.step() != left {
                left = phone.step();
                phone.fail(left).await;
            }
            sleep(Duration::from_millis(5)).await;
        }
        assert!(phone.status().running);

        if refuses {
            let no = ApiError::internal("no");
            phone.core.next("engine.stop", Answer::Error(no));
        }
        if next_core {
            phone.lose_core().await;
            phone.core = Arc::default();
            phone.serving = attach(&mut phone.here.port, &phone.core).await;
        } else {
            phone.call("run.network", json!({"kind": "cellular"})).await;
        }
        until(|| phone.step() != left).await;
        phone.down().await;
        if refuses {
            until(|| phone.notices().len() == 2 && phone.is_settled()).await;
            assert!(phone.status().running, "the Core listens still");
            assert_eq!(phone.notices(), ["stop_failed"; 2]);
            continue;
        }
        until(|| !phone.status().running && phone.is_settled()).await;
        assert_eq!(phone.status().started_at, None);
        assert_eq!(phone.notices().last().unwrap(), "stop_failed");
    }
}

#[tokio::test]
async fn a_vpn_lost_after_a_failed_stop_is_shown_as_off() {
    let mut phone = phone().await;
    phone.runs().await;
    let established = phone.step();
    phone.call("run.stop", json!({})).await;
    phone.asked(false).await;
    let left = phone.step();
    phone.fail(left).await;
    until(|| phone.notices() == ["stop_failed"]).await;
    assert!(phone.status().running);

    phone.lost(established).await;
    until(|| phone.step() != left).await;
    assert_eq!(phone.topic("ground")["ask"], "leave");
    phone.down().await;
    until(|| !phone.status().running && phone.is_settled()).await;
    assert_eq!(phone.status().started_at, None);
    assert_eq!(phone.notices(), ["stop_failed"]);
}

#[tokio::test]
async fn a_start_after_a_failed_stop_sets_the_vpn_up_anew() {
    let mut phone = phone().await;
    phone.runs().await;
    phone.call("run.stop", json!({})).await;
    phone.asked(false).await;
    let left = phone.step();
    phone.fail(left).await;
    until(|| phone.status().running).await;

    phone.start("AB").await;
    until(|| phone.step() != left).await;
    phone.down().await;
    phone.asked(true).await;
    phone.up().await;
    until(|| phone.status().ready && phone.is_settled()).await;
    assert!(phone.status().running);
}

#[tokio::test]
async fn a_start_ends_with_the_core_it_was_for_and_the_next_core_runs() {
    for has_vpn in [true, false] {
        let mut phone = phone().await;
        let method = if has_vpn {
            "engine.start"
        } else {
            "config.apply"
        };
        phone.core.next(method, Answer::Withheld);
        phone.start("AB").await;
        if has_vpn {
            phone.asked(true).await;
            phone.up().await;
        }
        phone.core.seen_to(method).await;
        phone.lose_core().await;
        until(|| !phone.status().running).await;
        assert_eq!(phone.notices(), ["start_failed"]);
        if has_vpn {
            phone.asked(false).await;
            phone.down().await;
        }
        until(|| phone.is_settled()).await;

        phone.core = Arc::default();
        phone.serving = attach(&mut phone.here.port, &phone.core).await;
        phone.asked(true).await;
        phone.up().await;
        until(|| phone.status().ready).await;
        assert!(phone.status().running, "the user still wants it");
    }
}

/// The app was there once, and has left the Core a config it started again without it.
async fn restarted(trusted_ca: &str) -> Phone {
    let mut phone = phone().await;
    let is_applied = |phone: &Phone| {
        let status = phone.status();
        matches!(status.applied, Applied::Profile { .. }) && !status.applying
    };
    phone.call("run.begin", json!({})).await;
    until(|| is_applied(&phone)).await;
    phone.call("ui.gone", json!({})).await;
    phone.start(trusted_ca).await;
    phone.asked(true).await;
    phone.up().await;
    until(|| phone.status().ready).await;
    phone.core.seen();
    phone
}

#[tokio::test]
async fn an_app_opened_later_sends_only_a_config_that_differs() {
    let mut phone = restarted("AB").await;
    let mut switched = general(2);
    switched.mode = serde_json::from_value("global".into()).unwrap();
    for _ in 0..4 {
        phone
            .core
            .next("config.general", Answer::Result(json!(switched)));
    }
    phone.call("run.begin", json!({})).await;
    until(|| matches!(phone.status().applied, Applied::Profile { .. })).await;
    until(|| phone.topic("patchClashConfig")["mode"] == "global").await;
    assert_eq!(phone.core.count("config.apply"), 0, "it runs already");

    let mut phone = restarted("AB").await;
    let mut picked = general(2);
    picked.selections = [("G".to_owned(), "node".to_owned())].into();
    for _ in 0..4 {
        phone
            .core
            .next("config.general", Answer::Result(json!(picked)));
    }
    phone.call("run.begin", json!({})).await;
    phone.core.seen_to("config.apply").await;

    let mut phone = restarted("").await;
    phone.call("run.begin", json!({})).await;
    phone.core.seen_to("config.apply").await;
}

#[tokio::test]
async fn a_refused_config_leaves_the_replayed_one_to_start_with() {
    let mut phone = restarted("").await;
    let refused = Answer::Error(ApiError::rejected("no", false));
    phone.core.next("config.apply", refused);
    phone.call("run.begin", json!({})).await;
    until(|| phone.notices() == ["apply_failed"]).await;
    phone.stops().await;
    phone.core.seen();
    phone.runs().await;
    assert_eq!(phone.core.count("config.apply"), 0);
}

#[tokio::test]
async fn the_run_goes_on_after_each_exit_of_the_app() {
    let mut phone = phone().await;
    phone.runs().await;
    for _ in 0..2 {
        let host = phone.host.clone();
        let exit = tokio::task::spawn_blocking(move || host.exit());
        sleep(A_WHILE).await;
        assert!(!exit.is_finished(), "the app may still save");
        phone.host.released().await.unwrap();
        exit.await.unwrap();
        phone.call("ui.gone", json!({})).await;
        assert!(phone.host.is_open());
        assert!(phone.status().ready);
    }
}

/// The screen of the last one may be there until after the next has begun.
#[tokio::test]
async fn an_app_opened_as_the_last_one_leaves_begins_anew() {
    let mut phone = phone().await;
    phone.call("run.begin", json!({})).await;
    let edit = json!({"set": {"/appSettingProps/autoRun": true}});
    phone.app.result("settings.edit", edit).await;
    phone.host.released().await.unwrap();
    phone.call("run.begin", json!({})).await;
    phone.asked(true).await;
    phone.up().await;
    let established = phone.step();
    until(|| phone.status().ready && !phone.status().applying).await;
    phone.core.seen();

    phone.host.released().await.unwrap();
    phone.call("run.begin", json!({})).await;
    sleep(A_WHILE).await;
    assert_eq!(phone.step(), established);
    assert!(phone.status().ready);
    let seen = phone.core.seen();
    for method in ["engine.stop", "config.apply"] {
        assert_eq!(call_in(&seen, method), "", "{method}");
    }
}

#[tokio::test]
async fn usage_is_stored_without_the_app_after_what_an_earlier_one_kept() {
    let counted = |id: u64, up: u64| {
        json!({"id": id, "entries": [{
            "slot": 1_772_366_400_000_u64, "app": "browser", "domain": "example.com",
            "host": "a.example.com", "node": "HK", "direct": false, "up": up, "down": 0,
        }]})
    };
    let opened = opened();
    let kept = opened.0.path().join("kept");
    fs::create_dir(&kept).unwrap();
    fs::write(kept.join("5.json"), counted(5, 40).to_string()).unwrap();
    let mut phone = phone_with(opened).await;
    let usage = phone.home.path().join("usage.sqlite");
    let total = move || -> Option<i64> {
        let sum = "SELECT SUM(up) FROM usage_hours";
        let conn = Connection::open(&usage).ok()?;
        conn.query_row(sum, [], |row| row.get(0)).ok()
    };
    until(|| !kept.join("5.json").exists()).await;
    assert_eq!(total(), Some(40));

    phone.runs().await;
    phone.core.next("usage.take", Answer::Result(counted(6, 2)));
    phone.call("ground.screen", json!({"on": false})).await;
    until(|| total() == Some(42)).await;

    phone.core.next("usage.take", Answer::Result(counted(7, 1)));
    phone.call("run.stop", json!({})).await;
    phone.down().await;
    until(|| total() == Some(43)).await;
    let seen = phone.core.seen();
    let asked = seen.iter().find(|call| call.starts_with("usage."));
    assert_eq!(asked.unwrap(), "usage.stop");
}

async fn paused_by_wifi() -> Phone {
    let mut phone = phone().await;
    let rules = json!({"set": {"/onDemand/enable": true, "/onDemand/wifi": "pause"}});
    phone.call("settings.edit", rules).await;
    phone
}

#[tokio::test]
async fn a_paused_run_outlasts_the_app_and_goes_on_in_the_next_network() {
    let mut phone = paused_by_wifi().await;
    phone.call("run.begin", json!({})).await;
    let home = json!({"kind": "wifi", "ssid": "home"});
    phone.call("run.network", home).await;
    phone.start("AB").await;
    phone.asked(true).await;
    let paused = phone.establishing().await;
    assert_eq!(phone.topic("ground")["paused"], true);
    phone.answer(paused, json!({})).await;

    phone.call("ui.gone", json!({})).await;
    assert!(phone.status().running && phone.status().suspended);
    let away = json!({"kind": "cellular", "ssid": null});
    phone.call("run.network", away).await;
    until(|| phone.step() != paused).await;
    phone.asked(true).await;
    phone.up().await;
    until(|| phone.status().ready).await;
}

#[tokio::test]
async fn a_stop_does_not_wait_for_a_pause_without_an_answer() {
    let mut phone = paused_by_wifi().await;
    let home = json!({"kind": "wifi", "ssid": "home"});
    phone.call("run.network", home).await;
    phone.start("AB").await;
    phone.asked(true).await;
    phone.establishing().await;
    assert_eq!(phone.topic("ground")["paused"], true);
    phone.stops().await;
    assert!(!phone.status().running);
    assert_eq!(phone.notices(), [""; 0]);
}

#[tokio::test]
async fn a_config_made_in_a_pause_is_not_what_a_start_without_the_app_runs() {
    let mut phone = phone().await;
    let rules = json!({"set": {"/onDemand/enable": true, "/onDemand/wifi": "pause"}});
    phone.call("settings.edit", rules).await;
    phone.call("run.begin", json!({})).await;
    phone.runs().await;
    let engine = phone.engine().clone();
    let kept = phone.home.path().join("replayed");
    until(|| kept.exists()).await;

    let run = engine.core.run();
    run.listening().stays_up(true);
    let home = json!({"kind": "wifi", "ssid": "home"});
    phone.call("run.network", home).await;
    until(|| phone.status().direct).await;
    run.apply(true).await.unwrap();
    assert!(!kept.exists());
    phone.call("run.network", json!({"kind": "cellular"})).await;
    until(|| !phone.status().direct).await;
    run.apply(true).await.unwrap();
    assert!(kept.exists());
}

/// The Core saves the mode it was given, which may be that of a pause.
#[tokio::test]
async fn a_core_started_without_the_app_has_the_mode_before_it_listens() {
    for (kind, saved, mode) in [("wifi", "rule", "direct"), ("cellular", "direct", "rule")] {
        let mut phone = paused_by_wifi().await;
        let mut general = json!(general(2));
        general["mode"] = saved.into();
        phone.core.always("config.general", general);
        phone.call("ground.always_on", json!({"on": true})).await;
        let network = json!({"kind": kind, "ssid": null});
        phone.call("run.network", network).await;
        phone.start("AB").await;
        phone.asked(true).await;
        phone.up().await;
        let seen = phone.core.seen_to("engine.start").await;

        let place = |method: &str| seen.iter().position(|call| call.starts_with(method));
        let patched = place("config.patch").expect("the mode is another");
        assert!(patched < place("engine.start").unwrap(), "{seen:?}");
        assert!(seen[patched].contains(&format!(r#""mode":"{mode}""#)));
        sleep(PATCHED).await;
        assert_eq!(phone.core.count("connection.close"), 0);
    }
}

#[tokio::test]
async fn a_core_that_refuses_the_mode_is_started_all_the_same() {
    let mut phone = paused_by_wifi().await;
    phone.call("ground.always_on", json!({"on": true})).await;
    let network = json!({"kind": "wifi", "ssid": "home"});
    phone.call("run.network", network).await;
    let refused = Answer::Error(ApiError::internal("no"));
    phone.core.next("config.patch", refused);
    phone.runs().await;
    assert_eq!(phone.notices(), ["settings_failed"]);
}

#[tokio::test]
async fn a_resumed_run_is_paused_again_once_its_network_was_set_to_run_and_back() {
    let mut phone = paused_by_wifi().await;
    let home = json!({"kind": "wifi", "ssid": "home"});
    phone.call("run.network", home).await;
    phone.start("AB").await;
    phone.asked(true).await;
    phone.up().await;
    let paused = phone.step();
    phone.call("run.resume", json!({"on": true})).await;
    until(|| phone.step() != paused).await;
    phone.asked(true).await;
    phone.up().await;
    let resumed = phone.step();
    until(|| phone.status().ready).await;

    let set = |path: &str, action: &str| json!({"set": {path: action}});
    phone
        .call("settings.edit", set("/onDemand/cellular", "pause"))
        .await;
    assert!(phone.status().resumed, "that is of another network");
    phone
        .call("settings.edit", set("/onDemand/wifi", "run"))
        .await;
    until(|| !phone.status().resumed).await;
    sleep(PATCHED).await;
    assert_eq!(phone.step(), resumed, "the VPN stays as it is");
    phone
        .call("settings.edit", set("/onDemand/wifi", "pause"))
        .await;
    until(|| phone.step() != resumed).await;
    phone.establishing().await;
    assert_eq!(phone.topic("ground")["paused"], true);
}

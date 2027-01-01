use std::fs;
use std::path::PathBuf;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::{oneshot, watch};
use tokio::task::{spawn_blocking, JoinHandle};
use tokio::time::{sleep, timeout};

use super::lifecycle::{cores, Cores, Launcher, Manner};
use super::{helper, places, quiet, shared, Fake};
use crate::desktop::lifecycle::Timeouts;
use crate::desktop::platform::Means;
use crate::desktop::proxy::ProxyFailure;
use crate::desktop::run::{Desktop, Parts};
use crate::engine::control::{find, Engine};
use crate::engine::desktop::Computer;
use crate::engine::sources::Sources;
use crate::engine::tests::host::{device, opened, opened_at, opened_with};
use crate::engine::tests::sources::{bench_of, rows};
use crate::engine::tests::system_proxy::follows;
use crate::relay::{CorePort, Relay};
use crate::run::status::{CoreState, Status, Takeover};
use crate::run::tests::core::{led_to, until, Answer, Script};
use crate::run::tests::Settings;
use crate::run::Inputs;
use crate::tests::host::{hello, App};
use crate::topics::Topics;
use crate::{Device, Host};

pub(super) struct Bench {
    pub desktop: Desktop<Settings, Fake>,
    pub cores: Arc<Cores>,
    pub inputs: Arc<Settings>,
    topics: Arc<Topics>,
    base: helper::Bench,
}

fn desktop<I: Inputs>(
    base: &helper::Bench,
    inputs: Arc<I>,
    topics: Arc<Topics>,
    (relay, port): (Relay, CorePort),
) -> (Desktop<I, Fake>, Arc<Cores>) {
    let cores = cores(base.platform.clone(), Manner::Proper);
    let desktop = Desktop::start_worker(Parts {
        inputs,
        topics,
        platform: base.platform.clone(),
        places: places(base.home.path()),
        helper: base.helper.clone(),
        launch: Launcher(cores.clone()),
        relay,
        port,
        address: "core".into(),
        hello: "{}".into(),
        check_pid: true,
        timeouts: Timeouts::default(),
    });
    (desktop, cores)
}

fn computer(core: Desktop<Sources, Fake>, platform: Arc<Fake>) -> Computer<Fake> {
    Computer {
        core,
        proxy: None,
        platform,
        replacer: None,
        programs: PathBuf::new(),
    }
}

pub(super) fn bench(platform: Fake, settings: Settings) -> Bench {
    let base = helper::bench(platform);
    let topics = Arc::<Topics>::default();
    let settings = shared(settings);
    let (desktop, cores) = desktop(&base, settings.clone(), topics.clone(), Relay::open());
    Bench {
        desktop,
        cores,
        inputs: settings,
        topics,
        base,
    }
}

fn wants_tun() -> Settings {
    Settings {
        wants_tun: true.into(),
        ..Settings::default()
    }
}

/// A Mac whose Core has the rights a TUN needs after so many looks.
pub(super) fn mac(looks: usize, agrees: bool) -> Fake {
    let mut mac = Fake::default();
    for _ in 0..looks {
        mac = mac.answers("stat", 0, "me:staff -rwxr-xr-x");
    }
    mac.answers("stat", 0, "root:admin -rwsr-x---")
        .answers("stat", 0, "root:admin -rwsr-x---")
        .answers("id", 0, "staff admin")
        .answers("osascript", i32::from(!agrees), "")
}

impl Bench {
    fn status(&self) -> Status {
        self.desktop.run().shown().status()
    }

    fn started(&self) -> usize {
        self.cores.started.load(Ordering::Relaxed)
    }

    async fn turns_tun(&self, on: bool) {
        self.inputs.wants_tun.store(on, Ordering::Relaxed);
        match on {
            true => self.desktop.tun_turned_on(),
            false => self.desktop.run().edited(),
        }
        sleep(Duration::from_secs(1)).await;
    }

    fn seen(&self) -> Vec<String> {
        let mut seen = self.cores.script.seen();
        seen.retain(|call| !call.starts_with("core.init"));
        seen
    }

    fn notices(&self) -> Vec<(String, Json)> {
        let (published, _) = self.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        let notices = published["topics"]["notices"].as_array().cloned();
        let notices = notices.unwrap_or_default().into_iter();
        let notice = |notice: Json| {
            let kind = notice["kind"].as_str().unwrap().to_owned();
            let detail = &notice["detail"];
            let detail = if detail["data"].is_object() {
                &detail["message"]
            } else {
                detail.get("code").unwrap_or(detail)
            };
            (kind, detail.clone())
        };
        notices.map(notice).collect()
    }
}

fn notice(kind: &str, detail: &str) -> (String, Json) {
    (kind.into(), detail.into())
}

fn config(tun: bool) -> String {
    format!(r#"config.apply {{"config":1,"tun":{tun}}}"#)
}

#[tokio::test(start_paused = true)]
async fn a_start_without_a_core_starts_one() {
    let bench = bench(Fake::default(), Settings::default());
    bench.desktop.connect();
    bench.desktop.start();
    bench.desktop.start();
    assert!(bench.status().running);
    quiet().await;
    assert_eq!(bench.started(), 1);
    assert_eq!(bench.seen(), [config(false), "engine.start".into()]);
    let status = bench.status();
    assert_eq!((status.core, status.session), (CoreState::Connected, 1));
    bench.desktop.stop();
    bench.desktop.start();
    quiet().await;
    assert_eq!((bench.started(), bench.status().running), (1, true));
}

#[tokio::test(start_paused = true)]
async fn a_restart_during_another_is_the_same_one() {
    let bench = bench(Fake::default(), Settings::default());
    bench.desktop.start();
    quiet().await;
    bench.seen();
    bench.cores.held.send_replace(true);
    let first = bench.desktop.restart();
    quiet().await;
    let second = bench.desktop.restart();
    quiet().await;
    let status = bench.status();
    assert_eq!((status.core, status.running), (CoreState::Connecting, true));
    bench.cores.held.send_replace(false);
    assert_eq!(tokio::join!(first, second), (Ok(()), Ok(())));
    quiet().await;
    let again = r#"config.apply {"config":2,"tun":false}"#;
    assert_eq!(bench.seen(), [again, "engine.start"]);
    assert_eq!((bench.started(), bench.status().session), (2, 2));
}

#[tokio::test(start_paused = true)]
async fn a_restart_nobody_waits_for_is_done() {
    let bench = bench(Fake::default(), Settings::default());
    bench.desktop.start();
    quiet().await;
    for launching in [false, true] {
        bench.seen();
        bench.cores.held.send_replace(launching);
        let restart = bench.desktop.restart();
        if launching {
            quiet().await;
        }
        drop(restart);
        bench.cores.held.send_replace(false);
        quiet().await;
        assert_eq!(bench.seen().len(), 2, "a config, and it listens");
        let status = bench.status();
        assert_eq!((status.core, status.running), (CoreState::Connected, true));
    }
}

#[tokio::test(start_paused = true)]
async fn a_restart_that_a_grant_overtakes_answers_how_that_ended() {
    for starts in [true, false] {
        let bench = bench(mac(2, true), wants_tun());
        if !starts {
            bench.cores.behave(Manner::Single);
        }
        let composing = &bench.desktop.run().inputs().held;
        composing.send_replace(true);
        let restart = bench.desktop.restart();
        quiet().await;
        composing.send_replace(false);
        assert_eq!(restart.await.is_ok(), starts);
        assert_eq!(bench.started(), 2);
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_cannot_start_ends_the_run() {
    let bench = bench(Fake::default(), Settings::default());
    bench.cores.behave(Manner::Missing);
    bench.desktop.start();
    bench.desktop.start();
    quiet().await;
    let status = bench.status();
    assert_eq!(
        (status.core, status.running),
        (CoreState::Disconnected, false)
    );
    let why = status.stopped_by.unwrap();
    assert_eq!(
        (why.code.as_deref(), why.policy_error),
        (Some("start_failed"), None)
    );
    assert_eq!(bench.notices(), [notice("core_failed", "start_failed")]);
    assert!(bench.desktop.restart().await.is_err());

    bench.cores.behave(Manner::Proper);
    bench.desktop.restart().await.unwrap();
    quiet().await;
    assert_eq!(bench.seen(), [config(false)], "it was not asked to listen");
    assert_eq!(bench.status().stopped_by, None);
}

#[tokio::test(start_paused = true)]
async fn a_core_that_cannot_be_set_up_is_replaced_by_the_next_start() {
    let bench = bench(Fake::default(), Settings::default());
    let broken = ApiError::internal("no home");
    bench.cores.script.next("core.init", Answer::Error(broken));
    bench.desktop.start();
    quiet().await;
    let status = bench.status();
    assert_eq!(
        (status.core, status.running),
        (CoreState::Disconnected, false)
    );
    assert_eq!(bench.notices(), [notice("core_failed", "not_set_up")]);
    assert_eq!(bench.seen(), [""; 0]);

    bench.desktop.start();
    quiet().await;
    assert_eq!(bench.seen(), [config(false), "engine.start".into()]);
    let status = bench.status();
    assert_eq!((bench.started(), status.running), (2, true));
    assert_eq!(status.stopped_by, None);
}

#[tokio::test(start_paused = true)]
async fn a_failure_that_a_later_command_replaced_is_not_shown() {
    let bench = bench(Fake::default(), Settings::default());
    bench.cores.behave(Manner::Late);
    bench.cores.held.send_replace(true);
    bench.desktop.start();
    quiet().await;
    let look = async {
        quiet().await;
        bench.cores.held.send_replace(false);
    };
    assert_eq!(tokio::join!(bench.desktop.restart(), look).0, Ok(()));
    quiet().await;
    assert_eq!((bench.started(), bench.notices()), (2, vec![]));
    assert!(bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn a_lost_core_listens_again_once_restarted() {
    let bench = bench(Fake::default(), Settings::default());
    bench.desktop.start();
    quiet().await;
    bench.cores.crash.notify_one();
    quiet().await;
    let status = bench.status();
    assert_eq!(
        (status.core, status.running),
        (CoreState::Disconnected, false)
    );
    let why = status.stopped_by.unwrap();
    assert_eq!(why.code.as_deref(), Some("unexpected_disconnect"));
    assert_eq!(
        bench.notices(),
        [notice("core_lost", "unexpected_disconnect")]
    );
    bench.seen();
    bench.desktop.restart().await.unwrap();
    quiet().await;
    assert_eq!(bench.seen().len(), 2);
    assert!(bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn a_restart_gives_a_config_to_an_app_that_did_not_end_well() {
    for is_up in [true, false] {
        let bench = bench(Fake::default(), Settings::default());
        bench.desktop.run().hold();
        if is_up {
            bench.desktop.connect();
            quiet().await;
            assert_eq!(bench.status().core, CoreState::Connected);
        }
        assert_eq!(bench.seen(), [""; 0]);
        bench.desktop.restart().await.unwrap();
        assert_eq!(bench.seen(), [config(false)], "{is_up}");
    }
}

#[tokio::test(start_paused = true)]
async fn nothing_starts_once_the_app_exits() {
    let bench = bench(Fake::default(), Settings::default());
    bench.cores.script.next("config.apply", Answer::Withheld);
    bench.desktop.start();
    let restart = bench.desktop.restart();
    quiet().await;
    let closed = timeout(Duration::from_secs(1), bench.desktop.close()).await;
    assert!(closed.is_ok() && restart.await.is_err());
    bench.desktop.start();
    quiet().await;
    assert_eq!((bench.started(), bench.status().running), (1, false));
}

#[tokio::test(start_paused = true)]
async fn a_first_config_that_is_refused_ends_the_run() {
    for refusal in [
        ApiError::rejected("no", true),
        ApiError::conflict("not_ready", "no"),
    ] {
        let bench = bench(Fake::default(), Settings::default());
        bench
            .cores
            .script
            .next("config.apply", Answer::Error(refusal));
        bench.desktop.start();
        quiet().await;
        let status = bench.status();
        assert_eq!((status.core, status.running), (CoreState::Connected, false));
        assert_eq!(bench.notices(), [notice("apply_failed", "no")]);
        assert_eq!(
            bench.seen()[1..],
            ["engine.start", "engine.stop", "traffic.reset"]
        );
        bench.desktop.start();
        sleep(Duration::from_secs(3)).await;
        let again = r#"config.apply {"config":2,"tun":false}"#;
        assert_eq!(bench.seen(), ["engine.start", again]);
        bench.desktop.start();
        sleep(Duration::from_secs(3)).await;
        assert_eq!(bench.seen(), [""; 0]);
    }
}

#[tokio::test(start_paused = true)]
async fn what_is_asked_during_a_restart_holds_after_it() {
    for during in ["launch", "init", "config", "apply"] {
        for (ran, asked) in [
            (true, &[false][..]),
            (false, &[true]),
            (true, &[false, true]),
        ] {
            let bench = bench(Fake::default(), Settings::default());
            let desktop = &bench.desktop;
            let ask = |run| match run {
                true => desktop.start(),
                false => desktop.stop(),
            };
            desktop.connect();
            ask(ran);
            quiet().await;
            bench.seen();
            let (script, making) = (&bench.cores.script, &desktop.run().inputs().held);
            match during {
                "launch" => drop(bench.cores.held.send_replace(true)),
                "init" => script.next("core.init", Answer::Withheld),
                "config" => drop(making.send_replace(true)),
                _ => script.next("config.apply", Answer::Withheld),
            }
            let restart = desktop.restart();
            quiet().await;
            asked.iter().for_each(|run| ask(*run));
            quiet().await;
            match during {
                "launch" => drop(bench.cores.held.send_replace(false)),
                "init" => script.release("core.init", Answer::Result(json!({}))),
                "config" => drop(making.send_replace(false)),
                _ => {
                    let taken = json!({"warnings": []});
                    script.release("config.apply", Answer::Result(taken));
                }
            }
            restart.await.unwrap();
            quiet().await;
            let runs = asked.ends_with(&[true]);
            let seen = bench.seen();
            let last = seen.iter().rfind(|call| call.starts_with("engine."));
            let listens = last.is_some_and(|call| call == "engine.start");
            let status = (bench.started(), bench.status().running, listens);
            assert_eq!(status, (2, runs, runs), "{during}: {asked:?}");
            assert_eq!(bench.notices(), []);
        }
    }
}

#[tokio::test(start_paused = true)]
async fn a_restart_that_fails_ends_the_run() {
    for starts in [false, true] {
        let bench = bench(Fake::default(), Settings::default());
        bench.desktop.start();
        quiet().await;
        let (core, told) = if starts {
            let refused = Answer::Error(ApiError::rejected("no", true));
            bench.cores.script.next("config.apply", refused);
            (CoreState::Connected, notice("apply_failed", "no"))
        } else {
            bench.cores.behave(Manner::Missing);
            let told = notice("core_failed", "start_failed");
            (CoreState::Disconnected, told)
        };
        assert!(bench.desktop.restart().await.is_err());
        quiet().await;
        let status = bench.status();
        assert_eq!((status.core, status.running), (core, false));
        assert_eq!(bench.notices(), [told]);

        bench.cores.behave(Manner::Proper);
        bench.seen();
        bench.desktop.restart().await.unwrap();
        quiet().await;
        assert_eq!(bench.seen().len(), 1, "a config, and it does not listen");
        assert!(!bench.status().running);
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_may_have_a_tun_has_it_from_its_first_config() {
    let bench = bench(mac(0, false), wants_tun());
    bench.desktop.start();
    quiet().await;
    assert_eq!(bench.seen()[0], config(true));
    assert_eq!(bench.started(), 1);
}

#[tokio::test(start_paused = true)]
async fn asking_for_a_tun_holds_nothing_up_and_a_grant_restarts_the_core() {
    let bench = bench(mac(2, true), wants_tun());
    bench.desktop.start();
    quiet().await;
    assert_eq!(bench.started(), 2);
    let again = r#"config.apply {"config":2,"tun":true}"#;
    let seen = bench.seen();
    assert_eq!(seen[0], config(false));
    assert_eq!(seen[seen.len() - 2..], [again, "engine.start"]);
    assert_eq!(bench.notices(), []);
}

#[tokio::test(start_paused = true)]
async fn a_core_the_ready_helper_did_not_start_is_restarted_for_a_tun() {
    let platform = Fake {
        means: Some(Means::Helper),
        ..Fake::default()
    };
    let bench = bench(platform, wants_tun());
    let own = bench.base.home.path().join("helper");
    bench.base.answer(200, own.display());
    bench.desktop.start();
    quiet().await;
    let seen = bench.seen();
    let again = r#"config.apply {"config":2,"tun":true}"#;
    assert_eq!((&seen[0], &seen[2]), (&config(false), &again.to_owned()));
    assert_eq!((bench.started(), bench.notices()), (2, vec![]));
}

#[tokio::test(start_paused = true)]
async fn data_of_another_user_has_a_tun_only_where_the_app_is_elevated() {
    for (elevated, notices) in [
        (false, vec![notice("tun_failed", "not_own_data")]),
        (true, vec![]),
    ] {
        let platform = Fake {
            means: Some(Means::Direct { elevated }),
            helper_installed: true,
            ..Fake::default()
        };
        let bench = bench(platform, wants_tun());
        bench.desktop.start();
        quiet().await;
        assert_eq!(bench.status().tun.is_failed(), !elevated);
        assert_eq!((bench.started(), bench.notices()), (1, notices));
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_went_without_the_installed_helper_has_no_tun() {
    let platform = Fake {
        means: Some(Means::Helper),
        helper_installed: true,
        ..Fake::default()
    };
    let bench = bench(platform, wants_tun());
    bench.desktop.start();
    quiet().await;
    assert!(bench.status().tun.is_failed());
    assert_eq!(bench.notices(), [notice("tun_failed", "not_authorized")]);
    assert_eq!(
        (bench.seen()[0].clone(), bench.started()),
        (config(false), 1)
    );
    assert!(
        lock(&bench.base.platform.ran).is_empty(),
        "nobody was asked"
    );
}

#[tokio::test(start_paused = true)]
async fn a_grant_whose_restart_fails_is_taken_back() {
    for starts in [false, true] {
        let bench = bench(mac(2, true), wants_tun());
        let core = if starts {
            let taken = json!({"warnings": []});
            let refused = ApiError::rejected("no", true);
            for answer in [Answer::Result(taken), Answer::Error(refused)] {
                bench.cores.script.next("config.apply", answer);
            }
            CoreState::Connected
        } else {
            bench.cores.behave(Manner::Single);
            CoreState::Disconnected
        };
        bench.desktop.start();
        quiet().await;
        let status = bench.status();
        assert_eq!((bench.started(), status.core), (2, core));
        assert!(!status.running);
        bench.cores.behave(Manner::Proper);
        bench.seen();
        bench.desktop.restart().await.unwrap();
        quiet().await;
        let asked = lock(&bench.base.platform.ran).clone();
        let looks = asked.iter().filter(|line| line.starts_with("stat")).count();
        assert_eq!(looks, 4, "it is asked about again: {asked:?}");
    }
}

#[tokio::test(start_paused = true)]
async fn nobody_is_asked_about_a_tun_nobody_wants() {
    let bench = bench(mac(2, true), Settings::default());
    bench.desktop.start();
    quiet().await;
    bench.desktop.run().apply(true).await.unwrap();
    quiet().await;
    assert!(lock(&bench.base.platform.ran).is_empty());
    assert_eq!((bench.started(), bench.notices()), (1, vec![]));
}

#[tokio::test(start_paused = true)]
async fn a_tun_turned_off_as_a_core_starts_is_not_refused() {
    let platform = Fake {
        means: Some(Means::Helper),
        helper_installed: true,
        ..Fake::default()
    };
    let bench = bench(platform, wants_tun());
    bench.cores.held.send_replace(true);
    bench.desktop.start();
    quiet().await;
    let wanted = &bench.desktop.run().inputs().wants_tun;
    wanted.store(false, Ordering::Relaxed);
    bench.cores.held.send_replace(false);
    quiet().await;
    assert_eq!(bench.seen(), [config(false), "engine.start".into()]);
    assert!(!bench.status().tun.is_failed());
    assert_eq!(bench.notices(), []);
}

#[tokio::test(start_paused = true)]
async fn an_install_without_its_manifest_is_told_and_not_as_a_refusal() {
    let platform = Fake {
        means: Some(Means::Helper),
        ..Fake::default()
    };
    let bench = bench(platform, wants_tun());
    fs::remove_file(places(bench.base.home.path()).core_manifest).unwrap();
    bench.desktop.start();
    quiet().await;
    assert!(bench.status().tun.is_failed());
    assert_eq!(bench.notices(), [notice("tun_failed", "damaged_install")]);
}

#[tokio::test(start_paused = true)]
async fn a_refused_tun_is_asked_about_again_only_when_turned_on() {
    let bench = bench(mac(2, false), wants_tun());
    bench.desktop.start();
    quiet().await;
    assert!(bench.status().tun.is_failed());
    let logged = lock(&bench.base.platform.logged).join("\n");
    assert!(logged.contains("osascript: Some(1)"), "{logged}");
    assert_eq!(bench.notices(), [notice("tun_failed", "not_authorized")]);
    bench.desktop.run().apply(true).await.unwrap();
    quiet().await;
    assert_eq!((bench.notices().len(), bench.started()), (1, 1));
    bench.seen();
    bench.desktop.tun_turned_on();
    assert!(!bench.status().tun.is_failed());
    sleep(Duration::from_secs(1)).await;
    assert_eq!(bench.seen(), [r#"config.patch {"tun":true}"#]);
}

#[tokio::test(start_paused = true)]
async fn an_asking_that_breaks_off_is_told_once_and_done_again_when_asked_for() {
    let bench = bench(Fake::default(), wants_tun());
    bench.desktop.start();
    sleep(Duration::from_secs(5)).await;
    assert!(bench.status().tun.is_failed());
    let told = notice("tun_failed", "not_authorized");
    assert_eq!(bench.notices(), [told]);
    bench.desktop.retry_tun();
    sleep(Duration::from_secs(5)).await;
    assert_eq!(bench.notices().len(), 2);
}

#[tokio::test(start_paused = true)]
async fn a_tun_turned_on_restarts_a_core_that_went_without_the_helper_since() {
    for is_ready in [true, false] {
        let platform = Fake {
            means: Some(Means::Helper),
            ..Fake::default()
        };
        let bench = bench(platform, wants_tun());
        let own = bench.base.home.path().join("helper");
        let ready = || bench.base.answer(200, own.display());
        ready();
        bench.desktop.start();
        quiet().await;
        assert_eq!((bench.status().tun, bench.started()), (Takeover::On, 2));
        bench.turns_tun(true).await;
        assert_eq!((bench.status().tun, bench.started()), (Takeover::On, 2));

        bench.turns_tun(false).await;
        assert_eq!(bench.status().tun, Takeover::Off);
        bench.desktop.restart().await.unwrap();
        if is_ready {
            ready();
        } else {
            bench.turns_tun(true).await;
            assert!(bench.status().tun.is_failed());
            assert_eq!(bench.notices(), [notice("tun_failed", "not_authorized")]);
            assert_eq!(bench.started(), 3);
            ready();
        }
        bench.turns_tun(true).await;
        assert_eq!((bench.status().tun, bench.started()), (Takeover::On, 4));
        assert_eq!(bench.notices().len(), usize::from(!is_ready));
    }
}

#[tokio::test(start_paused = true)]
async fn a_tun_that_failed_is_taken_from_the_core() {
    let bench = bench(mac(0, false), wants_tun());
    bench.desktop.start();
    quiet().await;
    bench.seen();
    let fault = json!({"service": "tun", "reason": "other", "message": "no"});
    let state = json!({"state": "running", "faults": [fault]});
    for _ in 0..2 {
        bench.cores.script.event("engine.state", state.clone());
        quiet().await;
    }
    assert!(bench.status().tun.is_failed());
    assert_eq!(bench.notices(), [notice("tun_failed", "fault")]);
    sleep(Duration::from_secs(1)).await;
    assert_eq!(bench.seen(), [r#"config.patch {"tun":false}"#]);
}

#[tokio::test]
async fn an_engine_knows_how_a_desktops_core_is() {
    let mut rows = rows();
    rows["profiles"][0]["auto_update"] = 1.into();
    let script = Arc::<Script>::default();
    let web = script.web();
    script.serve("proxies: []\n");
    let app = bench_of("macos", true, &led_to(web, &rows), || {});
    app.edit("/currentProfileId", 1).await;
    let base = helper::bench(Fake::default());
    let (sources, topics) = (app.sources.clone(), app.app.topics.clone());
    let ([port, _own], state) = (app.ports, app.app);
    let core = (sources.relay.clone(), port);
    let (desktop, cores) = desktop(&base, sources.clone(), topics.clone(), core);
    cores.script.listens_at(web);
    let shown = desktop.run().shown().clone();
    let settings = sources.clone();
    let updates = sources.host.home.join("update");
    let computer = computer(desktop, base.platform.clone());
    let engine = Engine::start(sources, topics, updates, |_, _, _| Box::new(computer));
    let call = |name, params: &str| {
        let params = RawValue::from_string(params.to_owned()).unwrap();
        find(name).unwrap()(&engine, Some(params))
    };
    let downloads = |proxied: bool| {
        let seen = script.seen();
        let mut downloads = seen.iter().filter(|call| call.starts_with("web.get"));
        downloads.any(|call| call.contains(&format!(r#""proxied":{proxied}"#)))
    };
    for (asks, permission) in [("false", "denied"), ("true", "granted")] {
        let told = call("wifi.permission", &format!(r#"{{"asks": {asks}}}"#)).await;
        let told: Json = serde_json::from_slice(&told.unwrap()).unwrap();
        assert_eq!(told["result"], permission, "asks: {asks}");
    }
    call("run.begin", "{}").await.unwrap();
    until(|| downloads(false)).await;

    call("run.start", "{}").await.unwrap();
    until(|| shown.status().running && !shown.status().applying).await;
    until(|| settings.shown().unwrap().0.patch()["mixed-port"] == web).await;
    state.move_profile("http://sub.example.org/").await;
    let update = call("resources.update", r#"{"kind": "profile", "id": 1}"#);
    update.await.unwrap();
    assert!(downloads(true));
}

pub(super) fn hosted(base: &helper::Bench) -> (TempDir, Arc<Host>, Arc<Cores>) {
    let home = tempfile::tempdir().unwrap();
    let (host, cores) = hosted_at(&home, device("macos"), base);
    (home, host, cores)
}

pub(super) fn hosted_at(
    home: &TempDir,
    device: Device,
    base: &helper::Bench,
) -> (Arc<Host>, Arc<Cores>) {
    let (host, port) = opened_at(home, None);
    let mut cores = None;
    let is_installed = !device.developer_build;
    host.run_with(device, None, Box::new(|_| ()), |sources, topics, _| {
        let core = (sources.relay.clone(), port);
        let (desktop, made) = desktop(base, sources.clone(), topics, core);
        cores = Some(made);
        let shown = desktop.run().shown().clone();
        let proxy = is_installed.then(|| follows(base.platform.clone(), sources, shown));
        Box::new(Computer {
            proxy,
            ..computer(desktop, base.platform.clone())
        })
    });
    (host, cores.unwrap())
}

#[tokio::test]
async fn a_refused_tun_stays_set_and_is_had_once_the_user_agrees() {
    let mac = mac(4, false).answers("id", 0, "staff admin");
    let base = helper::bench(mac.answers("osascript", 0, ""));
    let installed = Device {
        developer_build: false,
        ..device("macos")
    };
    let home = tempfile::tempdir().unwrap();
    let (host, _cores) = hosted_at(&home, installed, &base);
    let mut app = App::greeted(&host).await;
    let set = json!({"set": {"/patchClashConfig/tun/enable": true}});
    app.result("settings.edit", set).await;
    app.result("run.begin", json!({})).await;
    for state in ["failed", "on"] {
        let mut topics = Json::Null;
        for _ in 0..50 {
            let watched = app.result("state.watch", json!({"credit": 0})).await;
            topics = watched["snapshot"]["topics"].clone();
            if topics["run"]["tun"]["state"] == state {
                break;
            }
            sleep(Duration::from_millis(100)).await;
        }
        assert_eq!(topics["run"]["tun"]["state"], state, "{}", topics["run"]);
        assert_eq!(topics["patchClashConfig"]["tun"]["enable"], true);
        app.result("run.retry_tun", json!({})).await;
    }
    host.close().await.unwrap();
}

#[tokio::test]
async fn nothing_is_erased_while_the_core_may_go_on() {
    for manner in [Manner::Proper, Manner::Immortal] {
        let base = helper::bench(Fake::default());
        let (home, host, cores) = hosted(&base);
        let mut app = App::greeted(&host).await;
        let hello = app.result("host.hello", hello()).await;
        assert_eq!(hello["abilities"], json!(["start", "restart"]));
        app.result("run.begin", json!({})).await;
        until(|| cores.script.count("config.apply") > 0).await;

        let written = home.path().join("written.txt");
        *lock(&cores.leaves) = Some(written.clone());
        *lock(&cores.manner) = manner;
        let is_left = manner == Manner::Immortal;
        for _ in 0..=usize::from(is_left) {
            let failed = app.kind("state.erase", json!({})).await;
            assert_eq!(
                failed,
                if is_left {
                    json!("unavailable")
                } else {
                    Json::Null
                }
            );
        }
        assert_eq!(cores.running.load(Ordering::Relaxed), usize::from(is_left));
        assert_eq!(home.path().join("database.sqlite").exists(), is_left);
        assert_eq!(host.is_open(), is_left);
        if is_left {
            assert_eq!(app.kind("run.start", json!({})).await, "unavailable");
            let shown = app.result("state.watch", json!({"credit": 0})).await;
            assert_eq!(shown["snapshot"]["topics"]["run"]["running"], false);
            assert_eq!(app.result("scripts.list", json!({})).await, json!([]));
        }
        assert_eq!(written.exists(), is_left);
        host.close().await.expect("the app is to end anyway");
    }
}

#[tokio::test]
async fn a_host_starts_the_core_beside_the_app() {
    let (home, host, port) = opened();
    host.run_core(device("linux"), port, places(home.path()), Fake::default());
    let mut app = App::greeted(&host).await;
    app.result("run.begin", json!({})).await;
    loop {
        let watched = app.result("state.watch", json!({"credit": 0})).await;
        let why = &watched["snapshot"]["topics"]["run"]["stopped_by"];
        if !why.is_null() {
            assert_eq!(why["code"], "start_failed", "no program is there");
            break;
        }
        sleep(Duration::from_millis(20)).await;
    }
    host.close().await.unwrap();
}

/// An app that is installed, with a Core that runs and the proxy set for it.
async fn installed(changes: Vec<oneshot::Receiver<Result<(), ProxyFailure>>>) -> Installed {
    installed_with(changes, None).await
}

async fn installed_with(
    changes: Vec<oneshot::Receiver<Result<(), ProxyFailure>>>,
    quits: Option<watch::Sender<bool>>,
) -> Installed {
    let (home, host, port) = opened_with(quits);
    let platform = Fake {
        changes: Mutex::new(changes.into()),
        ..Fake::default()
    };
    let base = helper::bench(platform);
    let mut cores = None;
    let log = Box::new(|_: &str| ());
    host.run_with(device("macos"), None, log, |sources, topics, _| {
        let core = (sources.relay.clone(), port);
        let (core, made) = desktop(&base, sources.clone(), topics, core);
        cores = Some(made);
        let shown = core.run().shown().clone();
        let proxy = Some(follows(base.platform.clone(), sources, shown));
        let platform = base.platform.clone();
        Box::new(Computer {
            core,
            proxy,
            platform,
            replacer: None,
            programs: PathBuf::new(),
        })
    });
    let mut app = App::greeted(&host).await;
    app.result("run.begin", json!({})).await;
    app.result("run.start", json!({})).await;
    until(|| lock(&base.platform.proxies).len() == 1).await;
    let cores = cores.unwrap();
    until(|| cores.running.load(Ordering::Relaxed) == 1).await;
    Installed {
        home,
        host,
        base,
        cores,
        app,
    }
}

struct Installed {
    home: TempDir,
    host: Arc<Host>,
    base: helper::Bench,
    cores: Arc<Cores>,
    app: App,
}

/// When it ended.
fn exits(host: &Arc<Host>) -> JoinHandle<Instant> {
    let host = host.clone();
    spawn_blocking(move || {
        host.exit();
        Instant::now()
    })
}

#[tokio::test]
async fn an_exit_clears_the_proxy_and_waits_for_the_app_only_so_long() {
    let mut bench = installed(vec![]).await;
    let since = Instant::now();
    let both = [exits(&bench.host), exits(&bench.host)];
    until(|| lock(&bench.base.platform.proxies).len() == 2).await;
    let edit = json!({"set": {"/patchClashConfig/mixed-port": 7999}});
    bench.app.result("settings.edit", edit).await;
    for method in ["run.stop", "run.start", "run.restart"] {
        bench.app.result(method, json!({})).await;
    }
    let late = Duration::from_secs(3)..Duration::from_secs(9);
    for exit in both {
        let took = exit.await.unwrap() - since;
        assert!(late.contains(&took), "{took:?}");
    }
    bench.host.released().await.unwrap();
    assert_eq!(bench.cores.running.load(Ordering::Relaxed), 0);
    assert_eq!(lock(&bench.base.platform.proxies)[1..], ["cleared"]);

    let bench = installed(vec![]).await;
    let since = Instant::now();
    let exit = exits(&bench.host);
    bench.host.released().await.unwrap();
    assert!(exit.await.unwrap() - since < Duration::from_secs(3));
    assert_eq!(bench.cores.running.load(Ordering::Relaxed), 0);
    assert_eq!(lock(&bench.base.platform.proxies)[1..], ["cleared"]);
}

#[tokio::test]
async fn an_erase_clears_the_proxy_before_the_core_ends_and_goes_on_if_it_fails() {
    let ((set, was_set), (clear, cleared)) = (oneshot::channel(), oneshot::channel());
    set.send(Ok(())).unwrap();
    let mut bench = installed(vec![was_set, cleared]).await;
    let database = bench.home.path().join("database.sqlite");
    bench.app.send(1, "state.erase", json!({}));
    until(|| lock(&bench.base.platform.proxies).len() == 2).await;
    sleep(Duration::from_millis(50)).await;
    assert_eq!(bench.cores.running.load(Ordering::Relaxed), 1);
    assert!(database.exists());
    clear.send(Err("busy".to_owned().into())).unwrap();
    let answer = loop {
        let message = bench.app.next().await;
        if message["id"] == 1 {
            break message;
        }
    };
    assert!(answer["error"].is_null(), "{answer}");
    assert_eq!(bench.cores.running.load(Ordering::Relaxed), 0);
    assert!(!database.exists());
}

#[tokio::test]
async fn only_an_installed_app_sets_the_systems_proxy() {
    for developer_build in [false, true] {
        let (home, host, port) = opened();
        let platform = Fake::default();
        let proxies = platform.proxies.clone();
        let device = Device {
            developer_build,
            ..device("macos")
        };
        host.run_core(device, port, places(home.path()), platform);
        let mut app = App::greeted(&host).await;
        app.result("run.begin", json!({})).await;
        app.result("run.start", json!({})).await;
        sleep(Duration::from_millis(300)).await;
        host.released().await.unwrap();
        assert_eq!(lock(&proxies).is_empty(), developer_build);
    }
}

#[tokio::test]
async fn an_installed_app_has_links_open_it_each_time_it_comes() {
    for developer_build in [false, true] {
        let (home, host, port) = opened();
        let platform = Fake::default();
        let claimed = platform.claimed.clone();
        let device = Device {
            developer_build,
            ..device("macos")
        };
        host.run_core(device, port, places(home.path()), platform);
        let engine = host.engine.get().unwrap().clone();
        let claims = |times: usize| {
            let times = if developer_build { 0 } else { times };
            let claimed = claimed.clone();
            async move {
                sleep(Duration::from_millis(50)).await;
                assert_eq!(*lock(&claimed), times);
            }
        };
        let mut app = App::greeted(&host).await;
        claims(0).await;
        app.result("run.begin", json!({})).await;
        claims(1).await;
        engine.app_left();
        claims(1).await;
        engine.app_left();
        app.result("run.begin", json!({})).await;
        claims(2).await;
        host.released().await.unwrap();
    }
}

#[tokio::test]
async fn only_a_host_that_can_quit_is_asked_to_and_says_whether_it_ran() {
    let mut bench = installed(vec![]).await;
    let refused = bench.app.kind("host.quit", json!({})).await;
    assert_eq!(refused, "unsupported");
    bench.host.released().await.unwrap();

    let (quit, quits) = watch::channel(false);
    let mut bench = installed_with(vec![], Some(quit)).await;
    let answer = bench.app.result("host.quit", json!({})).await;
    assert_eq!(answer["result"], json!({"running": true}));
    assert!(*quits.borrow());
    bench.host.released().await.unwrap();
}

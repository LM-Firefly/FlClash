use std::fs;
use std::path::PathBuf;
use std::sync::{mpsc, Arc, Mutex, OnceLock, Weak};
use std::thread;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::Picks;
use concord_proto::ApiError;
use serde_json::{json, Value as Json};
use tokio::task::JoinHandle;
use tokio::time::sleep;

use super::control::config_in;
use crate::engine::ground::Service;
use crate::engine::records::Records;
use crate::engine::sources::Sources;
use crate::engine::vpn::VpnOptions;
use crate::icon_cache::Icons;
use crate::net::{Net, Site};
use crate::recipe::{Core, HostKind};
use crate::relay::{CorePort, Relay};
use crate::run::applying::Run;
use crate::run::replay::Record;
use crate::run::status::{Applied, CoreState};
use crate::run::tests::core::{attach, until, Answer, Script};
use crate::run::{Inputs, Syncing};
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::tests::at;
use crate::tests::fetch::{profile, App};
use crate::updates::Now;
use crate::usage::Usage;
use crate::worker::Worker;

pub(crate) const SERVED: &str = "proxies: [{name: Served, type: direct}]\n";

pub(crate) struct Bench {
    pub app: App,
    pub logged: Arc<Mutex<Vec<String>>>,
    pub sources: Arc<Sources>,
    /// The one that routes the traffic, and the one inside the app.
    pub ports: [CorePort; 2],
}

fn bench(os: &str, developer_build: bool) -> Bench {
    bench_of(os, developer_build, &rows(), || {})
}

pub(crate) fn rows() -> Json {
    json!({"profiles": [profile("http://sub.example.org/")]})
}

pub(crate) fn bench_of(
    os: &str,
    developer_build: bool,
    rows: &Json,
    wait: impl FnOnce() + Send + 'static,
) -> Bench {
    let app = App::opened_after(rows, wait);
    let file = app.home.path().join("profiles/1.yaml");
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, "proxies: [{name: First, type: direct}]\n").unwrap();
    let logged = Arc::<Mutex<Vec<String>>>::default();
    let log = logged.clone();
    let mut host = app.host.clone();
    (host.os, host.developer_build) = (os.into(), developer_build);
    let is_apart = host.kind() == HostKind::Tunnel;
    let ((relay, port), (reader, own)) = (Relay::open(), Relay::open());
    let usage = Usage::new(&at(app.home.path()), app.topics.clone());
    let usage = Worker::start("usage", || Ok(usage)).unwrap();
    let icons = Icons::new(&at(app.home.path()));
    let icons = Worker::start("icons", || Ok(icons)).unwrap();
    let records = Arc::<Records>::default();
    let said = records.clone();
    let sources = Arc::new_cyclic(|sources: &Weak<Sources>| Sources {
        state: app.state.clone(),
        usage: Arc::new(usage),
        icons: Arc::new(icons),
        net: Net::new(Arc::new(sources.clone()), Arc::default()),
        settings: app.shown.clone(),
        reader: is_apart.then_some(reader),
        host,
        sdk_int: (os == "android").then_some(36),
        starts_itself: !developer_build,
        own_app: "FlClash".into(),
        relay,
        alone: Default::default(),
        record: is_apart.then(|| Record::new(app.home.path().join("replayed"))),
        status: OnceLock::new(),
        last: Default::default(),
        bypasses: Default::default(),
        changes: Default::default(),
        provided: Default::default(),
        language: Default::default(),
        records,
        shared: is_apart.then(|| app.home.path().join("shared/tunnel")),
        log: Box::new(move |line| {
            said.say(line);
            lock(&log).push(line.to_owned());
        }),
    });
    Bench {
        app,
        logged,
        sources,
        ports: [port, own],
    }
}

impl Bench {
    pub async fn edit(&self, path: &str, value: impl Into<Json>) {
        let edits = Edits::default().set(path, value);
        let edited = self.app.state.run(|state| state.edit(edits));
        edited.await.unwrap();
    }

    fn run(&self) -> Run<Sources> {
        let (sources, relay) = (self.sources.clone(), self.sources.relay.clone());
        let topics = self.app.topics.clone();
        let options = Arc::new(VpnOptions::new(sources.clone(), topics.clone()));
        let service = Arc::new(Service::new(options, topics.clone()));
        let log = Box::new(|_: &str| ());
        let run = Run::start_worker(sources, service, (), relay, topics, log);
        let _ = self.sources.status.set(run.shown().clone());
        run
    }
}

#[tokio::test]
async fn a_core_runs_what_the_state_holds() {
    let mut bench = bench("android", true);
    bench.edit("/currentProfileId", 1).await;
    let (run, core) = (bench.run(), Arc::<Script>::default());
    let home = bench.app.home.path();
    let rules = "rules: ['DOMAIN,a.example,DIRECT', 'MATCH,DIRECT']\n";
    fs::write(home.join("profiles/1.yaml"), rules).unwrap();
    let _serving = attach(&mut bench.ports[0], &core).await;
    run.open(run.caller().unwrap()).await.unwrap();
    let seen = core.seen();
    let init = json!({"home": bench.app.host.home, "sdkInt": 36});
    assert!(seen.contains(&format!("core.init {init}")), "{seen:?}");
    let applied = seen.iter().find(|call| call.starts_with("config.apply"));
    assert!(config_in(applied.unwrap(), bench.app.home.path()).contains("a.example"));
    assert!(applied.unwrap().contains(r#""label":"1""#), "{seen:?}");
    let Applied::Profile { id, summary, .. } = run.shown().status().applied else {
        panic!("{seen:?}");
    };
    assert_eq!((id, summary.unwrap().rules), (Some(1), 2));

    let picked = run.pick(1, "Auto".into(), "One".into());
    bench.edit("/patchClashConfig/allow-lan", true).await;
    run.edited();
    picked.await.unwrap();
    let rows = bench.app.rows(&PROFILES).await;
    assert_eq!(rows[0]["selected_map"], json!({"Auto": "One"}));
    sleep(Duration::from_millis(700)).await;
    let seen = core.seen();
    let patched = seen.iter().find(|call| call.starts_with("config.patch"));
    assert!(patched.unwrap().contains(r#""allowLan":true"#));
}

#[tokio::test]
async fn the_system_starts_what_routes_a_phones_traffic() {
    for (os, developer_build, starts_run, may_listen, wants_tun) in [
        ("macos", false, true, true, true),
        ("macos", true, true, false, false),
        ("android", false, true, true, false),
        ("android", true, true, false, false),
        ("ios", false, false, false, false),
    ] {
        let bench = bench(os, developer_build);
        bench.edit("/patchClashConfig/tun/enable", false).await;
        assert!(!bench.sources.wants_tun(), "{os}");
        bench.edit("/patchClashConfig/tun/enable", true).await;
        let sources = &bench.sources;
        let found = (
            sources.starts_run(),
            sources.may_listen(),
            sources.wants_tun(),
        );
        let expected = (starts_run, may_listen, wants_tun);
        assert_eq!(found, expected, "{os} {developer_build}");
    }
}

#[tokio::test]
async fn a_download_goes_by_the_core_that_has_the_rules() {
    let mut bench = bench("ios", false);
    let run = bench.run();
    let [tunnel, own] = [Arc::<Script>::default(), Arc::default()];
    let mut serving = vec![];
    for (port, core) in bench.ports.iter_mut().zip([&tunnel, &own]) {
        serving.push(attach(port, core).await);
    }
    let asks = async |expected: &Arc<Script>| {
        let core = bench.sources.router().unwrap().core;
        Core::call(&core, "asked", json!({})).await.unwrap();
        assert_eq!(expected.seen(), ["asked"]);
    };
    asks(&own).await;
    run.shown().edit(|status| {
        status.running = true;
        status.tunnel_up = Some(true);
    });
    for (applied, expected) in [
        (Applied::Fallback, &tunnel),
        (Applied::Unknown, &tunnel),
        (Applied::Nothing, &own),
    ] {
        run.shown().edit(|status| status.applied = applied);
        asks(expected).await;
    }
}

#[tokio::test]
async fn the_ports_credential_is_for_a_core_known_to_listen() {
    let mut bench = bench("android", true);
    bench.edit("/currentProfileId", 1).await;
    let (run, sources) = (bench.run(), bench.sources.clone());
    let proxy = || {
        let proxy = Arc::downgrade(&sources).terms().unwrap().proxy;
        let kind = |error: ApiError| serde_json::to_value(error.data).unwrap()["kind"].clone();
        proxy.map(|proxy| proxy.is_some()).map_err(kind)
    };
    assert_eq!(proxy(), Ok(false));
    run.shown().edit(|status| {
        status.running = true;
        status.applied = Applied::Unknown;
    });
    assert_eq!(proxy(), Err("rejected".into()));
    run.shown()
        .edit(|status| status.core = CoreState::Connected);
    assert_eq!(proxy(), Err("rejected".into()));
    let core = Arc::<Script>::default();
    let _serving = attach(&mut bench.ports[0], &core).await;
    assert_eq!(proxy(), Ok(true));
    let taken = json!({"service": "mixed", "reason": "address_in_use", "message": "in use"});
    let taken = serde_json::from_value(taken).unwrap();
    run.shown().edit(|status| status.faults = vec![taken]);
    assert_eq!(proxy(), Err("rejected".into()));

    let entry = "127.1.2.3:4567".parse().unwrap();
    run.shown().edit(|status| status.system_proxy = Some(entry));
    let terms = Arc::downgrade(&sources).terms().unwrap();
    assert_eq!(terms.proxy.unwrap().unwrap().address, entry);
    let taken = json!({
        "service": "listener", "name": "system-proxy", "reason": "address_in_use", "message": "in use",
    });
    let taken = serde_json::from_value(taken).unwrap();
    run.shown().edit(|status| status.faults = vec![taken]);
    assert_eq!(proxy(), Err("rejected".into()));
    run.shown()
        .edit(|status| status.applied = Applied::Fallback);
    assert_eq!(proxy(), Err("conflict".into()));
}

/// What a Core has picked in its config of `profile`; an empty node clears the group.
pub(super) fn made_in(profile: i64, picked: &[(&str, &str, u64)]) -> Picks {
    let kept = picked.iter().filter(|(_, proxy, _)| !proxy.is_empty());
    Picks {
        label: Some(profile.to_string()),
        seq: picked.iter().map(|(.., at)| *at).max().unwrap_or_default(),
        selection: kept
            .map(|(group, proxy, _)| ((*group).into(), (*proxy).into()))
            .collect(),
        changed: picked
            .iter()
            .map(|(group, _, at)| ((*group).into(), *at))
            .collect(),
    }
}

/// Whole at once, as the Core does.
pub(super) fn core_saved(bench: &Bench, profile: i64, picked: &[(&str, &str, u64)]) -> PathBuf {
    let path = bench.app.home.path().join("accepted.json");
    let whole = path.with_extension("new");
    fs::write(&whole, json!(made_in(profile, picked)).to_string()).unwrap();
    fs::rename(&whole, &path).unwrap();
    path
}

async fn picks(bench: &Bench, profile: usize) -> Json {
    bench.app.rows(&PROFILES).await[profile - 1]["selected_map"].clone()
}

async fn has_picked(bench: &Bench, proxy: &str) -> bool {
    comes_to(bench, 1, "Auto", json!(proxy)).await
}

async fn comes_to(bench: &Bench, profile: usize, group: &str, proxy: Json) -> bool {
    for _ in 0..400 {
        if picks(bench, profile).await[group] == proxy {
            return true;
        }
        sleep(Duration::from_millis(5)).await;
    }
    false
}

fn applied(core: &Script) -> String {
    applied_in(&core.seen())
}

fn applied_in(seen: &[String]) -> String {
    let applied = seen.iter().rfind(|call| call.starts_with("config.apply"));
    applied.unwrap_or_else(|| panic!("{seen:?}")).clone()
}

#[tokio::test]
async fn what_the_core_saved_goes_with_the_next_config() {
    let mut bench = bench("ios", false);
    let _reading = attach(&mut bench.ports[1], &Arc::<Script>::default()).await;
    bench.edit("/currentProfileId", 1).await;
    let collect = async || bench.sources.collect_but(|_, _| false, true).await;
    collect().await;
    let header = core_saved(&bench, 1, &[("Auto", "Left", 2), ("Other", "Too", 3)]);
    collect().await;
    let expected = json!({"Auto": "Left", "Other": "Too"});
    assert_eq!(picks(&bench, 1).await, expected);
    assert_eq!(*lock(&bench.logged), [""; 0]);
    fs::write(&header, "{").unwrap();
    collect().await;
    fs::remove_file(&header).unwrap();
    fs::create_dir(&header).unwrap();
    collect().await;
    assert_eq!(picks(&bench, 1).await, expected);

    let composed = bench
        .sources
        .compose(false, Syncing::default())
        .await
        .unwrap();
    let sent = composed.apply_params;
    for part in [r#""Auto":"Left""#, r#""selectionSeq":3"#, r#""label":"1""#] {
        assert!(sent.contains(part), "{sent}");
    }
}

#[tokio::test]
async fn what_is_picked_beside_the_app_is_saved() {
    let mut bench = bench("ios", false);
    let _reading = attach(&mut bench.ports[1], &Arc::<Script>::default()).await;
    bench.edit("/currentProfileId", 1).await;
    core_saved(&bench, 1, &[("Auto", "Closed", 1)]);
    let core = Arc::<Script>::default();
    let run = bench.run();
    run.shown().edit(|status| status.started_at = Some(1));
    let serving = attach(&mut bench.ports[0], &core).await;
    run.open(run.caller().unwrap()).await.unwrap();
    assert!(applied(&core).contains(r#""Auto":"Closed""#));

    core.next("proxy.select", Answer::Withheld);
    let picking = run.pick(1, "Auto".into(), "Own".into());
    core.seen_to("proxy.select").await;
    let both = [("Other", "Too", 2), ("Auto", "Theirs", 3)];
    core.event("events.watch", tells(1, &both));
    assert!(comes_to(&bench, 1, "Other", json!("Too")).await);
    assert_eq!(picks(&bench, 1).await["Auto"], "Own");
    core_saved(&bench, 1, &[("Auto", "Own", 4), ("Other", "Too", 2)]);
    let selected = json!({"changed": true, "seq": 3});
    core.release("proxy.select", Answer::Result(selected));
    picking.await.unwrap();
    run.apply(true).await.unwrap();
    let sent = applied(&core);
    assert!(sent.contains(r#""Auto":"Own""#), "{sent}");
    assert!(sent.contains(r#""selectionSeq":4"#), "{sent}");

    core.event("events.watch", tells(1, &[("Auto", "Theirs", 5)]));
    assert!(has_picked(&bench, "Theirs").await);

    core_saved(&bench, 1, &[("Auto", "Last", 6)]);
    serving.abort();
    assert!(has_picked(&bench, "Last").await);

    until(|| run.caller().is_none()).await;
    core_saved(&bench, 1, &[("Auto", "Apart", 7)]);
    let running = json!({"sub": 1, "snapshot": {"state": "running"}});
    core.next("engine.state", Answer::Result(running));
    let file = bench.app.home.path().join("profiles/1.yaml");
    fs::write(file, "proxies: [{name: Second, type: direct}]\n").unwrap();
    let _serving = attach(&mut bench.ports[0], &core).await;
    run.open(run.caller().unwrap()).await.unwrap();
    assert!(applied(&core).contains(r#""Auto":"Apart""#));
}

/// A run whose Core had a pick saved.
async fn told(bench: &mut Bench, core: &Arc<Script>) -> (Run<Sources>, [JoinHandle<()>; 2]) {
    let reading = attach(&mut bench.ports[1], &Arc::default()).await;
    bench.edit("/currentProfileId", 1).await;
    core_saved(bench, 1, &[("Auto", "Before", 1)]);
    let run = bench.run();
    let serving = attach(&mut bench.ports[0], core).await;
    run.open(run.caller().unwrap()).await.unwrap();
    assert!(has_picked(bench, "Before").await);
    (run, [reading, serving])
}

/// Until it is dropped, no config is made of what was read for it.
fn hold_making(bench: &Bench) -> mpsc::Sender<()> {
    let last = bench.sources.last.clone();
    let (until, dropped) = mpsc::channel();
    let (held, is_held) = mpsc::channel();
    thread::spawn(move || {
        let _last = lock(&last);
        held.send(()).unwrap();
        let _ = dropped.recv();
    });
    is_held.recv().unwrap();
    until
}

fn tells(profile: i64, picked: &[(&str, &str, u64)]) -> Json {
    let (group, proxy, at) = picked[picked.len() - 1];
    let picks = made_in(profile, picked);
    let change = json!({"type": "selected", "group": group, "proxy": proxy, "picks": picks});
    json!({"type": "stateChanged", "seq": at, "origin": "controller", "change": change})
}

#[tokio::test]
async fn what_is_picked_as_a_config_is_made_or_given_outlives_it() {
    for is_told in [false, true] {
        for is_made in [false, true] {
            let (mut bench, core) = (bench("ios", false), Arc::<Script>::default());
            let (run, _serving) = told(&mut bench, &core).await;
            core.seen();
            core.next("config.apply", Answer::Withheld);
            let making = (!is_made).then(|| hold_making(&bench));
            let held = Arc::strong_count(&bench.sources.last);
            let applying = run.apply(true);
            let mut sent = None;
            match making {
                Some(_) => until(|| Arc::strong_count(&bench.sources.last) > held).await,
                None => sent = Some(applied_in(&core.seen_to("config.apply").await)),
            }
            let picked = [("Auto", "", 5), ("Other", "Too", 6)];
            if is_told {
                core.event("events.watch", tells(1, &picked));
                assert!(comes_to(&bench, 1, "Auto", Json::Null).await);
            }
            drop(making);
            let sent = match sent {
                Some(sent) => sent,
                None => applied_in(&core.seen_to("config.apply").await),
            };
            // The Core sees by the number that these are later.
            assert!(sent.contains(r#""Auto":"Before""#), "{sent}");
            assert!(sent.contains(r#""selectionSeq":1"#), "{sent}");
            core_saved(&bench, 1, &picked);
            let replaced = made_in(1, &picked);
            let answer = json!({"warnings": [], "replaced": replaced});
            core.release("config.apply", Answer::Result(answer));
            applying.await.unwrap();
            assert_eq!(picks(&bench, 1).await, json!({"Other": "Too"}));
            run.apply(true).await.unwrap();
            let sent = applied(&core);
            assert!(!sent.contains("Before"), "{sent}");
            assert!(sent.contains(r#""selectionSeq":6"#), "{sent}");
        }
    }
}

#[tokio::test]
async fn what_is_picked_as_the_profile_changes_is_of_the_one_the_core_ran() {
    let mut rows = rows();
    let mut other = profile("http://sub.example.org/");
    other["id"] = 2.into();
    other["selected_map"] = json!({"Auto": "Own"});
    rows["profiles"].as_array_mut().unwrap().push(other);
    for refused in [false, true] {
        let mut bench = bench_of("ios", false, &rows, || {});
        let home = bench.app.home.path();
        fs::copy(home.join("profiles/1.yaml"), home.join("profiles/2.yaml")).unwrap();
        let core = Arc::<Script>::default();
        let (run, _serving) = told(&mut bench, &core).await;
        core.seen();
        core.next("config.apply", Answer::Withheld);
        bench.edit("/currentProfileId", 2).await;
        let applying = run.apply(true);
        let sent = applied_in(&core.seen_to("config.apply").await);
        for part in [r#""Auto":"Own""#, r#""label":"2""#, r#""selectionSeq":0"#] {
            assert!(sent.contains(part), "{sent}");
        }
        core.event("events.watch", tells(1, &[("Auto", "Of the last", 5)]));
        assert!(has_picked(&bench, "Of the last").await);
        assert_eq!(picks(&bench, 2).await["Auto"], "Own");
        let runs = if refused {
            core_saved(&bench, 1, &[("Auto", "Of the last", 5)]);
            let refused = ApiError::rejected("no", false);
            core.release("config.apply", Answer::Error(refused));
            assert!(applying.await.is_err());
            1
        } else {
            core_saved(&bench, 2, &[]);
            core.release("config.apply", Answer::Result(json!({"warnings": []})));
            applying.await.unwrap();
            2
        };
        core.event("events.watch", tells(runs, &[("Auto", "Later", 7)]));
        assert!(comes_to(&bench, runs as usize, "Auto", json!("Later")).await);
        let (other, stays) = if refused {
            (2, "Own")
        } else {
            (1, "Of the last")
        };
        assert_eq!(picks(&bench, other).await["Auto"], stays);
    }
}

#[tokio::test]
async fn what_waits_for_a_pick_of_the_app_is_saved_as_its_config_goes() {
    let mut rows = rows();
    let mut other = profile("http://sub.example.org/");
    other["id"] = 2.into();
    rows["profiles"].as_array_mut().unwrap().push(other);
    for switches in [true, false] {
        let mut bench = bench_of("ios", false, &rows, || {});
        let home = bench.app.home.path();
        fs::copy(home.join("profiles/1.yaml"), home.join("profiles/2.yaml")).unwrap();
        let core = Arc::<Script>::default();
        let (run, _serving) = told(&mut bench, &core).await;
        core.next("config.apply", Answer::Withheld);
        if switches {
            bench.edit("/currentProfileId", 2).await;
        }
        let applying = run.apply(true);
        core.seen_to("config.apply").await;
        let picking = run.pick(1, "Auto".into(), "Own".into());
        let picked = [("Auto", "Theirs", 5), ("Other", "Too", 6)];
        core.event("events.watch", tells(1, &picked));
        sleep(Duration::from_millis(100)).await;
        assert_eq!(picks(&bench, 1).await, json!({"Auto": "Own"}));

        let runs = if switches {
            (2, &[][..])
        } else {
            (1, &picked[..])
        };
        core_saved(&bench, runs.0, runs.1);
        core.next("proxy.select", Answer::Withheld);
        let answer = json!({"warnings": [], "replaced": made_in(1, &picked)});
        core.release("config.apply", Answer::Result(answer));
        applying.await.unwrap();
        let both = json!({"Auto": "Own", "Other": "Too"});
        if !switches {
            core.seen_to("proxy.select").await;
            assert_eq!(picks(&bench, 1).await, json!({"Auto": "Own"}), "it waits");
            core_saved(&bench, 1, &[("Auto", "Own", 7), ("Other", "Too", 6)]);
            let selected = json!({"changed": true, "seq": 9});
            core.release("proxy.select", Answer::Result(selected));
            picking.await.unwrap();
            assert!(comes_to(&bench, 1, "Other", json!("Too")).await);
            assert_eq!(picks(&bench, 1).await, both);
            continue;
        }
        assert_eq!(picks(&bench, 1).await, both);
        picking.await.unwrap();
        assert_eq!(core.count("proxy.select"), 0, "the Core runs another");
        bench.edit("/currentProfileId", 1).await;
        run.apply(true).await.unwrap();
        let sent = applied(&core);
        assert!(
            sent.contains(r#""selection":{"Auto":"Own","Other":"Too"}"#),
            "{sent}"
        );
        assert!(sent.contains(r#""selectionSeq":6"#), "{sent}");
    }
}

async fn execute(bench: &Bench, sql: &'static str) {
    let executed = bench.app.state.run(move |state| {
        state.database.conn.execute_batch(sql).unwrap();
        Ok(())
    });
    executed.await.unwrap();
}

#[tokio::test]
async fn a_pick_that_cannot_be_saved_is_taken_the_next_time() {
    let (mut bench, core) = (bench("ios", false), Arc::<Script>::default());
    let (run, _serving) = told(&mut bench, &core).await;
    let fails = "CREATE TRIGGER fails BEFORE UPDATE ON profiles
        BEGIN SELECT RAISE(ABORT, 'full'); END";
    execute(&bench, fails).await;
    core_saved(&bench, 1, &[("Auto", "Left", 2)]);
    run.apply(true).await.unwrap();
    assert_eq!(picks(&bench, 1).await["Auto"], "Before");
    execute(&bench, "DROP TRIGGER fails").await;
    run.apply(true).await.unwrap();
    assert_eq!(picks(&bench, 1).await["Auto"], "Left");
}

#[tokio::test]
async fn a_pick_of_the_app_is_later_than_what_a_core_that_ended_saved() {
    let (mut bench, core) = (bench("ios", false), Arc::<Script>::default());
    let (run, _serving) = told(&mut bench, &core).await;
    core.next("proxy.select", Answer::Withheld);
    let picking = run.pick(1, "Auto".into(), "Own".into());
    core.seen_to("proxy.select").await;
    core_saved(&bench, 1, &[("Auto", "Left", 2), ("Other", "Too", 3)]);
    core.end();
    picking.await.unwrap();
    until(|| run.caller().is_none()).await;
    bench.sources.collect_but(|_, _| false, true).await;
    let expected = json!({"Auto": "Own", "Other": "Too"});
    assert_eq!(picks(&bench, 1).await, expected);

    core_saved(&bench, 1, &[("Auto", "Later", 4)]);
    run.pick(1, "Auto".into(), "Mine".into()).await.unwrap();
    bench.sources.collect_but(|_, _| false, true).await;
    assert_eq!(picks(&bench, 1).await["Auto"], "Mine");
}

#[tokio::test]
async fn what_a_core_picked_in_another_profile_stays_out_of_the_current_one() {
    let mut rows = rows();
    let mut other = profile("http://sub.example.org/");
    other["id"] = 2.into();
    rows["profiles"].as_array_mut().unwrap().push(other);
    let mut bench = bench_of("ios", false, &rows, || {});
    let _reading = attach(&mut bench.ports[1], &Arc::<Script>::default()).await;
    let home = bench.app.home.path();
    fs::copy(home.join("profiles/1.yaml"), home.join("profiles/2.yaml")).unwrap();
    bench.edit("/currentProfileId", 2).await;
    core_saved(&bench, 1, &[("Auto", "Theirs", 1)]);
    let core = Arc::<Script>::default();
    let run = bench.run();
    let _serving = attach(&mut bench.ports[0], &core).await;
    run.open(run.caller().unwrap()).await.unwrap();
    let sent = applied(&core);
    assert!(!sent.contains("Theirs"), "{sent}");
    assert_eq!(picks(&bench, 1).await, json!({"Auto": "Theirs"}));
    assert_eq!(picks(&bench, 2).await, json!({}));
}

use std::sync::atomic::Ordering;

use concord_common::sync::lock;
use concord_proto::types::{GeneralState, Picks, TunnelMode};
use concord_proto::ApiError;
use serde::Deserialize;
use serde_json::{json, Value as Json};

use super::core::{general, Answer};
use super::{after, bench, picks, quiet, warning, Bench, Settings};
use crate::run::status::Applied;

impl Bench {
    pub(super) async fn happens(&self, event: Json) {
        if let Ok(picks) = Picks::deserialize(&event["change"]["picks"]) {
            *lock(&self.inputs.saved) = picks;
        }
        self.core.event("events.watch", event);
        quiet().await;
    }

    fn adopted(&self) -> Vec<TunnelMode> {
        let adopted = std::mem::take(&mut *lock(&self.inputs.adopted));
        adopted.into_iter().map(|general| general.mode).collect()
    }
}

fn mode(seq: u64, mode: &str, origin: &str) -> Json {
    let mut change = json!(general(seq));
    change["type"] = "general".into();
    change["mode"] = mode.into();
    changed(seq, origin, change)
}

pub(super) fn picked(seq: u64, proxy: &str) -> Json {
    let picks = picks(seq, proxy);
    let change = json!({"type": "selected", "group": "G", "proxy": proxy, "picks": picks});
    changed(seq, "controller", change)
}

fn changed(seq: u64, origin: &str, change: Json) -> Json {
    json!({"type": "stateChanged", "seq": seq, "origin": origin, "change": change})
}

#[tokio::test(start_paused = true)]
async fn what_a_dashboard_changes_is_saved() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    assert_eq!(bench.adopted(), [TunnelMode::Rule], "the baseline");
    bench.happens(json!({"type": "of a later Core"})).await;
    bench.happens(mode(2, "global", "controller")).await;
    bench.happens(mode(3, "direct", "host")).await;
    bench.happens(picked(4, "HK")).await;
    assert_eq!(bench.adopted(), [TunnelMode::Global]);
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
    assert_eq!(bench.core.seen(), [""; 0]);
}

#[tokio::test(start_paused = true)]
async fn what_the_core_tells_at_once_is_saved_at_once() {
    let mut bench = bench(Settings::default());
    let state = GeneralState {
        picks: Some(picks(1, "HK")),
        ..general(1)
    };
    let baseline = Answer::Result(json!(state));
    bench.core.next("config.general", Answer::Withheld);
    bench.core.next("config.general", baseline);
    bench.open().await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
    let told = vec![
        picked(2, "JP"),
        mode(3, "global", "controller"),
        picked(4, "US"),
    ];
    bench.core.events("events.watch", told);
    quiet().await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "US");
    assert_eq!(*lock(&bench.inputs.batches), [2, 3]);
}

#[tokio::test(start_paused = true)]
async fn a_pick_of_the_app_is_not_undone_by_an_older_one() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.core.next("proxy.select", Answer::Withheld);
    let pick = bench.run.pick(7, "G".into(), "HK".into());
    after(100).await;
    bench.happens(picked(2, "US")).await;
    after(600).await;
    bench.happens(picked(3, "JP")).await;
    *lock(&bench.inputs.saved) = picks(4, "HK");
    let answer = json!({"changed": true, "seq": 4});
    bench.core.release("proxy.select", Answer::Result(answer));
    pick.await.unwrap();
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
    bench.run.edited();
    bench.happens(mode(5, "global", "controller")).await;
    assert_eq!(bench.adopted(), [TunnelMode::Rule], "the app has its own");
}

#[tokio::test(start_paused = true)]
async fn a_port_that_is_refused_is_taken_back_from_the_core() {
    let mut bench = bench(Settings {
        refuses_port: true,
        ..Settings::default()
    });
    bench.open().await;
    after(1000).await;
    let refused = ("port_refused".to_owned(), json!(7890));
    assert_eq!(bench.notices(), [refused]);
    assert_eq!(bench.core.seen(), [r#"config.patch {"tun":false}"#]);
}

#[tokio::test(start_paused = true)]
async fn a_change_of_the_cores_that_cannot_be_saved_is_told() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.inputs.fails.store(true, Ordering::Relaxed);
    bench.happens(picked(2, "US")).await;
    let failed = ("save_failed".to_owned(), json!("the disk is full"));
    assert_eq!(bench.notices(), [failed]);
}

#[tokio::test(start_paused = true)]
async fn a_stream_that_ends_is_opened_again_from_a_new_baseline() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.adopted();
    bench.core.resync("events.watch");
    bench.core.resync("engine.state");
    after(100).await;
    assert_eq!(bench.core.count("events.watch"), 1);
    assert_eq!(bench.core.count("engine.state"), 1);
    assert_eq!(bench.adopted(), [TunnelMode::Rule]);
    bench.happens(mode(2, "global", "controller")).await;
    assert_eq!(bench.adopted(), [TunnelMode::Global]);

    let refused = Answer::Error(ApiError::internal("no"));
    bench.core.next("events.watch", refused);
    bench.core.resync("events.watch");
    after(200).await;
    bench.happens(mode(3, "direct", "controller")).await;
    assert!(bench.adopted().contains(&TunnelMode::Direct));
}

#[tokio::test(start_paused = true)]
async fn an_apply_is_followed_by_a_baseline_and_the_warnings() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.adopted();
    let warned = || Answer::Result(json!({"warnings": [warning("x")]}));
    bench.core.next("core.lastWarnings", warned());
    bench.run.apply(true).await.unwrap();
    quiet().await;
    assert_eq!(bench.adopted(), [TunnelMode::Rule]);
    assert_eq!(bench.status().warnings, [warning("x")]);

    bench.core.seen();
    let loaded = json!({
        "type": "resourceUpdate",
        "kind": "proxyProvider",
        "name": "p",
        "phase": "updated",
    });
    for _ in 0..3 {
        bench.happens(loaded.clone()).await;
    }
    after(1000).await;
    assert_eq!(bench.core.count("core.lastWarnings"), 1);
    assert!(bench.status().warnings.is_empty());
}

#[tokio::test(start_paused = true)]
async fn warnings_and_ignored_inbounds_are_of_the_last_config() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let refused = |fell_back| Some(Answer::Error(ApiError::rejected("no", fell_back)));
    for (force, refusal, has, reads, warned, ignored) in [
        (true, None, 2, true, "a", 2),
        (false, None, 2, true, "b", 2),
        (true, refused(false), 5, false, "b", 2),
        (true, None, 0, true, "c", 0),
        (true, None, 2, true, "d", 2),
        (true, refused(true), 2, true, "e", 0),
    ] {
        let fails = refusal.is_some();
        bench.inputs.ignored_inbounds.store(has, Ordering::Relaxed);
        if let Some(refusal) = refusal {
            bench.core.next("config.apply", refusal);
        }
        if reads {
            let list = json!({"warnings": [warning(warned)]});
            bench.core.next("core.lastWarnings", Answer::Result(list));
        }
        assert_eq!(bench.run.apply(force).await.is_err(), fails);
        let status = bench.status();
        assert_eq!(status.left_out.ignored_inbounds, ignored);
        assert_eq!(status.warnings, [warning(warned)]);
    }

    bench.core.seen();
    let no = Answer::Error(ApiError::internal("no"));
    bench.core.next("core.lastWarnings", no);
    bench.run.apply(true).await.unwrap();
    let status = bench.status();
    assert!(matches!(status.applied, Applied::Profile { .. }));
    assert_eq!(bench.notices(), []);
}

#[tokio::test(start_paused = true)]
async fn a_tun_that_failed_counts_only_while_one_is_wanted() {
    for wants_tun in [false, true] {
        let mut bench = bench(Settings {
            wants_tun: wants_tun.into(),
            ..Settings::default()
        });
        bench.open().await;
        let fault = json!({"service": "tun", "reason": "permission_denied", "message": "no"});
        let state = json!({"state": "running", "faults": [fault]});
        bench.core.event("engine.state", state);
        quiet().await;
        assert_eq!(bench.status().faults.len(), 1);
        let told = lock(&bench.rights.faults).len();
        assert_eq!(told, usize::from(wants_tun));
    }
}

#[tokio::test(start_paused = true)]
async fn the_rule_sets_are_recorded_as_the_core_comes_and_loads_them() {
    let mut bench = bench(Settings::default());
    let recorded = |bench: &Bench| bench.inputs.recorded.load(Ordering::Relaxed);
    bench.open().await;
    assert_eq!(recorded(&bench), 1);
    for (kind, name) in [("proxyProvider", "a"), ("ruleProvider", "b")] {
        for _ in 0..2 {
            let loaded = json!({
                "type": "resourceUpdate", "kind": kind, "name": name, "phase": "updated",
            });
            bench.happens(loaded).await;
        }
        after(1000).await;
    }
    assert_eq!(recorded(&bench), 2, "those loaded together once");
}

fn failed(name: &str) -> Json {
    json!({
        "type": "resourceUpdate", "kind": "ruleProvider", "name": name, "phase": "failed",
        "error": "no such host",
    })
}

fn updated(name: &str) -> Json {
    json!({"type": "resourceUpdate", "kind": "ruleProvider", "name": name, "phase": "updated"})
}

fn provider(name: &str, count: u64, load_error: Option<&str>) -> Json {
    json!({
        "name": name, "type": "rule", "vehicleType": "HTTP", "count": count, "path": "",
        "loadError": load_error,
    })
}

impl Bench {
    /// What is told once the Core has `providers` and `event` has happened.
    async fn unloaded(&self, providers: Json, event: Json) -> Vec<String> {
        let list = json!({ "providers": providers });
        self.core.always("provider.list", list);
        self.happens(event).await;
        after(1000).await;
        self.status().unloaded_rule_sets.clone()
    }
}

#[tokio::test(start_paused = true)]
async fn a_rule_set_that_never_loaded_is_told_until_it_loads() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let mut of_module = provider("made-up", 0, Some("no such host"));
    of_module["fromModule"] = true.into();
    let listed = json!([
        provider("ads", 0, Some("no such host")),
        provider("on its way", 0, None),
        provider("with rules of its own", 2, Some("no such host")),
        of_module,
    ]);
    assert_eq!(bench.unloaded(listed, failed("ads")).await, ["ads"]);
    let loaded = json!([provider("ads", 3, None)]);
    assert_eq!(bench.unloaded(loaded, updated("ads")).await, [""; 0]);
}

#[tokio::test(start_paused = true)]
async fn an_apply_asks_again_which_rule_sets_did_not_load() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let listed = json!([provider("ads", 0, Some("no such host"))]);
    assert_eq!(bench.unloaded(listed, failed("ads")).await, ["ads"]);
    let on_its_way = json!({"providers": [provider("ads", 0, None)]});
    bench.core.always("provider.list", on_its_way);
    bench.run.apply(true).await.unwrap();
    after(1000).await;
    assert_eq!(bench.status().unloaded_rule_sets, [""; 0]);
}

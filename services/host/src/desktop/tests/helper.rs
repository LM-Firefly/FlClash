use std::collections::VecDeque;
use std::fs;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::io::{AsyncReadExt, AsyncWriteExt, DuplexStream};
use tokio::sync::mpsc;

use super::{places, shared, Fake};
use crate::desktop::authorization::Demand;
use crate::desktop::helper::{Helper, Readiness};
use crate::desktop::launch::Launch;
use crate::desktop::launch::{LaunchError, Launchers, NotStarted, Owner};
use crate::desktop::platform::{Places, Platform};

const PROTOCOL: &str = if cfg!(windows) { "10" } else { "7" };
const SESSION: &str = "0123456789abcdef0123456789abcdef";

/// The protocol, the status and the body.
type Answer = (&'static str, u16, String);

pub(super) struct Bench {
    pub home: TempDir,
    pub platform: Arc<Fake>,
    pub helper: Arc<Helper<Fake>>,
    asked: Arc<Mutex<Vec<String>>>,
    answers: Arc<Mutex<VecDeque<Answer>>>,
}

pub(super) fn bench(platform: Fake) -> Bench {
    let home = tempfile::tempdir().unwrap();
    let manifest = json!({"coreSha256": "a".repeat(64)}).to_string();
    fs::write(home.path().join("manifest.json"), manifest).unwrap();
    let (door, mut calls) = mpsc::unbounded_channel::<DuplexStream>();
    *lock(&platform.helper) = Some(door);
    let platform = shared(platform);
    let asked = Arc::<Mutex<Vec<String>>>::default();
    let answers = Arc::<Mutex<VecDeque<Answer>>>::default();
    let (seen, given) = (asked.clone(), answers.clone());
    tokio::spawn(async move {
        while let Some(mut stream) = calls.recv().await {
            let call = read_call(&mut stream).await;
            lock(&seen).push(call);
            let Some((protocol, status, body)) = lock(&given).pop_front() else {
                continue;
            };
            let head = format!(
                "HTTP/1.1 {status} x\r\nx-flclash-helper-protocol: {protocol}\r\n\
                 content-length: {}\r\n\r\n{body}",
                body.len()
            );
            stream.write_all(head.as_bytes()).await.unwrap();
        }
    });
    Bench {
        helper: shared(Helper::new(platform.clone(), places(home.path()))),
        home,
        platform,
        asked,
        answers,
    }
}

async fn read_call(stream: &mut DuplexStream) -> String {
    let mut read = vec![];
    loop {
        let text = String::from_utf8_lossy(&read).into_owned();
        if let Some((head, body)) = text.split_once("\r\n\r\n") {
            let length = head
                .lines()
                .find_map(|line| line.strip_prefix("content-length: "));
            if body.len() >= length.map_or(0, |length| length.parse().unwrap()) {
                let line = head.lines().next().unwrap();
                return format!("{} {body}", line.trim_end_matches(" HTTP/1.1"));
            }
        }
        assert!(stream.read_buf(&mut read).await.unwrap() > 0, "{text}");
    }
}

impl Bench {
    pub fn answer(&self, status: u16, body: impl ToString) {
        self.answer_as(PROTOCOL, status, body);
    }

    fn answer_as(&self, protocol: &'static str, status: u16, body: impl ToString) {
        lock(&self.answers).push_back((protocol, status, body.to_string()));
    }

    fn launchers(&self) -> Launchers<Fake> {
        Launchers {
            platform: self.platform.clone(),
            helper: self.helper.clone(),
            core: self.home.path().join("no such Core"),
            address: "core".into(),
            by_helper: true,
        }
    }

    fn asked(&self) -> Vec<String> {
        lock(&self.asked).clone()
    }
}

#[tokio::test]
async fn only_the_helper_of_this_build_is_ready() {
    let bench = bench(Fake::default());
    let own = bench.home.path().join("helper").display().to_string();
    for (status, body, expected) in [
        (200, own.clone(), Readiness::Ready),
        (200, format!("{own}/other"), Readiness::NotReady),
        (
            409,
            json!({"code": "coreSha256Mismatch"}).to_string(),
            Readiness::NotReady,
        ),
    ] {
        bench.answer(status, &body);
        assert_eq!(bench.helper.readiness().await, expected, "{status} {body}");
    }
    let ping = format!("GET /ping?coreSha256={} ", "a".repeat(64));
    assert_eq!(bench.asked()[0], ping);
    bench.answer_as("6", 200, &own);
    assert_eq!(bench.helper.readiness().await, Readiness::NotReady);
}

#[tokio::test]
async fn a_copy_of_the_helper_is_ready_only_while_it_is_the_one_packaged() {
    let bench = bench(Fake::default());
    let places = Places {
        packaged_helper: bench.home.path().join("packaged"),
        ..places(bench.home.path())
    };
    let own = places.installed_helper.clone();
    fs::write(&own, "this one").unwrap();
    let helper = Helper::new(bench.platform.clone(), places.clone());
    for (packaged, expected) in [
        ("this one", Readiness::Ready),
        ("that one", Readiness::NotReady),
        ("a longer one", Readiness::NotReady),
    ] {
        fs::write(&places.packaged_helper, packaged).unwrap();
        bench.answer(200, own.display());
        assert_eq!(helper.readiness().await, expected, "{packaged}");
    }
}

#[cfg(unix)]
#[tokio::test(start_paused = true)]
async fn a_helper_is_installed_only_when_it_is_not_ready() {
    use crate::desktop::platform::Means;
    use crate::desktop::privilege::{authorize, Authorized};

    for (ready, installs, expected, ran) in [
        (true, true, Authorized::Already, 0),
        (false, true, Authorized::Now, 1),
        (false, false, Authorized::Refused, 1),
    ] {
        let platform = Fake {
            means: Some(Means::Helper),
            ..Fake::default()
        };
        let bench = bench(platform.answers("pkexec", i32::from(!installs), ""));
        let own = bench.home.path().join("helper");
        if !ready {
            bench.answer(500, "");
        }
        bench.answer(200, own.display());
        let places = places(bench.home.path());
        let asked = authorize(&*bench.platform, &places, &bench.helper).await;
        assert_eq!(asked.unwrap(), expected);
        let line = format!("pkexec {} install", own.display());
        assert_eq!(*lock(&bench.platform.ran), vec![line; ran]);
    }
}

#[tokio::test]
async fn a_build_that_names_no_core_asks_no_helper() {
    let bench = bench(Fake::default());
    for manifest in [
        json!({}),
        json!({"coreSha256": "abc"}),
        json!({"coreSha256": "/".repeat(64)}),
    ] {
        fs::write(
            bench.home.path().join("manifest.json"),
            manifest.to_string(),
        )
        .unwrap();
        assert_eq!(bench.helper.readiness().await, Readiness::NoManifest);
    }
    assert_eq!(bench.asked(), [""; 0]);
}

#[tokio::test(start_paused = true)]
async fn only_a_launch_that_needs_the_helper_waits_for_it() {
    let bench = bench(Fake::default());
    let own = bench.home.path().join("helper");
    for (demand, asked, owner) in [
        (None, 1, Owner::Direct),
        (Some(Demand::Unasked), 3, Owner::Helper),
    ] {
        bench.answer(503, "");
        if demand.is_some() {
            bench.answer(503, "");
            bench.answer(200, own.display());
        }
        lock(&bench.asked).clear();
        assert_eq!(bench.launchers().choose(demand).await, owner);
        assert_eq!(bench.asked().len(), asked);
    }
}

#[tokio::test]
async fn a_core_is_started_directly_only_when_the_helper_started_none() {
    for (status, answer, direct) in [
        (200, json!({"sessionId": SESSION, "pid": 7}), false),
        (
            500,
            json!({"code": "coreVerificationFailed", "message": "x"}),
            true,
        ),
        (
            500,
            json!({"code": "processLaunchFailed", "message": "x"}),
            true,
        ),
        (500, json!({"code": "busy", "message": "x"}), false),
        (200, json!({"sessionId": "other", "pid": 7}), false),
    ] {
        let bench = bench(Fake::default());
        bench.answer(status, &answer);
        let started = bench.launchers().start(Owner::Helper, SESSION.into()).await;
        let asked = bench.asked();
        let call: Json = serde_json::from_str(asked[0].split_once("/start ").unwrap().1).unwrap();
        assert_eq!(call, json!({"address": "core", "sessionId": SESSION}));
        assert_eq!(asked.len(), 1);
        let NotStarted { error, left } = match started {
            Ok(lease) => {
                assert_eq!((lease.owner(), lease.pid()), (Owner::Helper, Some(7)));
                continue;
            }
            Err(failed) => failed,
        };
        let spawned = matches!(error, LaunchError::Spawn { .. });
        assert_eq!((spawned, left.is_none()), (direct, direct), "{error}");
        if let Some(mut left) = left {
            bench.answer(
                200,
                json!({"sessionId": SESSION, "stopped": false, "reason": "notRunning"}),
            );
            assert!(left.stop(Duration::from_secs(1), false).await.unwrap());
        }
    }
}

#[tokio::test(start_paused = true)]
async fn a_helper_that_died_took_its_core_with_it() {
    for alive in [false, true] {
        let bench = bench(Fake {
            alive,
            ..Fake::default()
        });
        bench.answer(200, json!({"sessionId": SESSION, "pid": 7}));
        let mut launchers = bench.launchers();
        let mut lease = launchers
            .start(Owner::Helper, SESSION.into())
            .await
            .ok()
            .unwrap();
        lock(&bench.platform.helper).take();
        let stopped = lease.stop(Duration::from_secs(1), false).await;
        assert_eq!(stopped.is_ok_and(|ended| ended), !alive);
        assert_eq!(bench.platform.is_alive(7).await, alive);
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_of_unknown_id_is_gone_with_its_helper_or_once_that_runs_another() {
    let bench = bench(Fake::default());
    let mut left = bench.launchers().undo(Owner::Helper, SESSION.into());
    let left = left.as_mut().unwrap();
    let busy = json!({"code": "busy", "message": "x"});
    bench.answer(500, busy);
    assert!(left.stop(Duration::from_secs(1), false).await.is_err());

    let another = json!({"sessionId": SESSION, "stopped": false, "reason": "sessionMismatch"});
    bench.answer(409, another);
    assert!(left.stop(Duration::from_secs(1), false).await.unwrap());

    let (silent, _calls) = mpsc::unbounded_channel();
    *lock(&bench.platform.helper) = Some(silent);
    let began = tokio::time::Instant::now();
    assert!(!left.stop(Duration::from_secs(1), false).await.unwrap());
    assert_eq!(began.elapsed(), Duration::from_secs(1));

    lock(&bench.platform.helper).take();
    assert!(left.stop(Duration::from_secs(1), false).await.unwrap());
}

#[tokio::test]
async fn a_policy_that_refused_the_core_is_told_apart() {
    for (details, policy) in [
        (json!({"osError": 1260}), Some(1260)),
        (json!({"osError": 225}), Some(225)),
        (json!({"osError": 2}), None),
        (Json::Null, None),
    ] {
        let bench = bench(Fake::default());
        let refusal =
            json!({"code": "processLaunchFailed", "message": "it failed", "details": details});
        bench.answer(500, refusal);
        let error = bench.helper.start("core", SESSION).await.unwrap_err();
        let error = crate::desktop::launch::LaunchError::Helper(error);
        assert_eq!(error.policy_error(), policy, "{error}");
    }
}

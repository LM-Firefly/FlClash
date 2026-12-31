use std::collections::{BTreeSet, VecDeque};
use std::fs;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use clap::CommandFactory;
use concord_ipc::{respond, Connection, FramedChannel, Token};
use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter};
use door::resident::{own, Door};
use tempfile::TempDir;
use tokio::task::yield_now;
use tokio::time::{pause, resume, Instant};

use super::*;
use crate::args::{Call, Listed};

type Calls = Arc<Mutex<Vec<(String, Json)>>>;

/// A host that answers `query.status` with each of `statuses` in turn, one with
/// `lasts` for so many seconds, and any other query with `answer`.
#[derive(Clone)]
struct Fake {
    statuses: VecDeque<Json>,
    answer: Result<Json, Json>,
    /// The call it never answers, from which on the time is paused.
    silent_at: &'static str,
    calls: Calls,
}

struct Bench {
    home: TempDir,
    calls: Calls,
}

impl Bench {
    fn empty() -> Self {
        Bench {
            home: tempfile::tempdir().unwrap(),
            calls: Calls::default(),
        }
    }

    async fn with(statuses: &[Json], answer: Result<Json, Json>) -> Self {
        Bench::silent_at("", statuses, answer).await
    }

    async fn silent_at(
        silent_at: &'static str,
        statuses: &[Json],
        answer: Result<Json, Json>,
    ) -> Self {
        let bench = Bench::empty();
        #[cfg(unix)]
        let (listener, address) = {
            let at = bench.home.path().join("socket");
            let listener = tokio::net::UnixListener::bind(&at).unwrap();
            (listener, at.display().to_string())
        };
        #[cfg(not(unix))]
        let (listener, address) = {
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let port = listener.local_addr().unwrap().port();
            (listener, port.to_string())
        };
        let door = Door {
            address,
            token: "a".repeat(32),
            build: "another".into(),
            programs: own(bench.home.path()),
            portable: None,
        };
        let at = Door::path(bench.home.path());
        fs::write(at, serde_json::to_vec(&door).unwrap()).unwrap();
        let fake = Fake {
            statuses: statuses.iter().cloned().collect(),
            answer,
            silent_at,
            calls: bench.calls.clone(),
        };
        tokio::spawn(async move {
            while let Ok((peer, _)) = listener.accept().await {
                fake.clone().serve(peer, door.token().unwrap()).await;
            }
        });
        bench
    }

    fn place(&self) -> Place {
        Place {
            programs: self.home.path().into(),
            data: Some(self.home.path().into()),
        }
    }

    async fn run(&self, line: &[&str]) -> Result<Done, Failure> {
        let line = ["flc"].iter().chain(line);
        let args = Args::try_parse_from(line).unwrap_or_else(|error| panic!("{error}"));
        run(args.command, args.json, &self.place()).await
    }

    async fn done(&self, line: &[&str]) -> Done {
        let done = self.run(line).await;
        done.unwrap_or_else(|failure| panic!("{line:?}: {}", failure.message))
    }

    async fn failure(&self, line: &[&str]) -> Failure {
        match self.run(line).await {
            Ok(done) => panic!("{line:?}: {}", done.text),
            Err(failure) => failure,
        }
    }

    fn called(&self) -> Vec<String> {
        let calls = self.calls.lock().unwrap();
        calls.iter().map(|(method, _)| method.clone()).collect()
    }
}

impl Fake {
    async fn serve(mut self, mut peer: impl Connection, token: Token) {
        respond(&mut peer, &token).await.unwrap();
        let (mut reader, mut writer) = FramedChannel::new(peer).split();
        let mut shown_since = None;
        while let Ok(Some(Incoming::Message(call))) = reader.recv().await {
            let call: Json = serde_json::from_slice(&call).unwrap();
            let method = call["method"].as_str().unwrap();
            let entry = (method.to_owned(), call["params"].clone());
            self.calls.lock().unwrap().push(entry);
            if method == self.silent_at {
                pause();
                continue;
            }
            let mut answer = json!({"id": call["id"]});
            match (method, &self.answer) {
                ("host.hello", _) => answer["result"] = json!({"client": 7}),
                ("state.watch", _) => {
                    answer["result"] = json!({"sub": 1, "snapshot": {"topics": {}}});
                }
                ("query.status", _) => {
                    let since = *shown_since.get_or_insert_with(Instant::now);
                    let status = self.statuses[0].clone();
                    let lasts = Duration::from_secs(status["lasts"].as_u64().unwrap_or_default());
                    if self.statuses.len() > 1 && since.elapsed() >= lasts {
                        self.statuses.pop_front();
                        shown_since = None;
                    }
                    answer["result"] = json!({"result": status});
                }
                ("run.start", _) => {}
                (_, Ok(result)) => answer["result"] = json!({"result": result}),
                (_, Err(error)) => answer["error"] = error.clone(),
            }
            if writer.send(answer.to_string().into()).await.is_err() {
                return;
            }
        }
    }
}

fn status(running: bool, ready: bool, tun: &str) -> Json {
    let settled = running == ready && tun != "pending";
    json!({
        "running": running, "ready": ready, "settled": settled,
        "suspended": false, "started_at": 0,
        "profile": {"id": 1, "name": "机场"}, "mode": "rule",
        "node": {"group": "节点选择", "name": "🇭🇰 香港 01"},
        "tun": tun, "tun_error": null, "system_proxy": "on", "error": null,
    })
}

#[tokio::test]
async fn each_command_asks_its_query_and_shows_the_answer() {
    let rule = json!({"index": 11, "type": "DOMAIN-SUFFIX", "payload": "google.com"});
    let groups = json!({"groups": [{
        "name": "节点选择", "type": "Selector", "selected": "香港 01", "nodes": [
            {"name": "香港 01", "delay": 48},
            {"name": "香港 02", "delay": 0},
            {"name": "DIRECT", "delay": null},
        ],
    }]});
    let shown_groups =
        "节点选择 (Selector)\n*    48 ms  香港 01\n    failed  香港 02\n         -  DIRECT";
    let connections = json!({"total": 1, "connections": [{
        "started_at": 0, "closed_at": 9, "host": null, "ip": "1.1.1.1", "port": 53,
        "rule": rule, "chain": ["Auto", "香港 01"], "upload": 1536, "download": 7,
        "error": "refused",
    }]});
    let shown_connections = "closed    1.5 KiB up        7 B down 1.1.1.1:53  \
        DOMAIN-SUFFIX,google.com  Auto → 香港 01  (refused)";
    let listed = json!({"search": "goo", "limit": 5});
    let used = json!({"upload": 0, "download": 1024});
    let cases = [
        (
            "profile",
            "query.profiles",
            json!({}),
            json!({"profiles": [
                {"id": 3, "name": "机场", "type": "url", "current": true, "updated_at": null,
                 "traffic": {"upload": 1024, "download": 1024, "total": 4096}},
            ]}),
            "* never           2.0 KiB of 4.0 KiB       机场",
        ),
        (
            "profile use 机",
            "profiles.use",
            json!({"name": "机"}),
            json!({"id": 3, "name": "机场"}),
            "Now using 机场.",
        ),
        (
            "profile update",
            "profiles.refresh",
            json!({"name": null}),
            json!({"updated": [{"id": 3, "name": "机场"}], "failed": []}),
            "Updated 机场.",
        ),
        (
            "profile show 3",
            "query.profile",
            json!({"name": "3"}),
            json!({"content": "mode: rule\n"}),
            "mode: rule\n",
        ),
        (
            "proxies",
            "query.proxies",
            json!({}),
            groups.clone(),
            shown_groups,
        ),
        (
            "proxy use 01 --group Auto",
            "proxies.pick",
            json!({"name": "01", "group": "Auto"}),
            json!({"group": "Auto", "name": "香港 01"}),
            "Auto → 香港 01",
        ),
        (
            "proxy test",
            "proxies.test",
            json!({"name": null, "group": null}),
            groups,
            shown_groups,
        ),
        (
            "rule -n 5",
            "query.rules",
            json!({"limit": 5}),
            json!({"total": 0, "rules": []}),
            "",
        ),
        (
            "rule search goo -n 5",
            "query.rules",
            listed.clone(),
            json!({"total": 1, "rules": [
                {"index": 11, "type": "DOMAIN-SUFFIX", "payload": "google.com", "target": "Auto"},
            ]}),
            "DOMAIN-SUFFIX,google.com,Auto",
        ),
        (
            "rule match https://google.com/a",
            "query.route",
            json!({"address": "https://google.com/a"}),
            json!({
                "host": "google.com", "port": 443, "rule": rule, "chain": ["Auto", "香港 01"],
                "unknown": [{"index": 2, "type": "PROCESS-NAME", "payload": "curl",
                    "needs": ["process"]}],
            }),
            "Route:  Auto → 香港 01\nLeft out, as only a real connection can tell:\n  \
                 PROCESS-NAME,curl needs the process",
        ),
        (
            "connections --search goo -n 5",
            "query.connections",
            listed.clone(),
            connections.clone(),
            shown_connections,
        ),
        (
            "requests --search goo -n 5",
            "query.requests",
            listed.clone(),
            connections,
            shown_connections,
        ),
        (
            "dns --search goo -n 5",
            "query.dns",
            listed,
            json!({"total": 1, "queries": [
                {"time": 0, "type": "A", "domain": "a.com", "cached": true,
                 "answers": ["1.1.1.1", "1.0.0.1"], "error": null},
            ]}),
            "A     a.com  1.1.1.1, 1.0.0.1  cache",
        ),
        (
            "traffic --days 2 --by app",
            "query.traffic",
            json!({"days": 2, "by": "app"}),
            json!({
                "recorded": true, "from": "2026-12-25", "to": "2026-12-26", "total": used,
                "direct": used, "days": [], "ranking": [{"name": "", "download": 1024}],
            }),
            "0 B up    1.0 KiB down  unknown",
        ),
        (
            "logs -n 5",
            "query.logs",
            json!({"search": null, "limit": 5}),
            json!({"core_logs": true, "total": 1,
            "lines": [{"time": 0, "level": "info", "text": "[APP] ready"}]}),
            "info    [APP] ready",
        ),
    ];
    for (line, method, params, answer, text) in cases {
        let bench = Bench::with(&[], Ok(answer.clone())).await;
        let done = bench.done(&line.split(' ').collect::<Vec<_>>()).await;
        let mut told = answer;
        if method == "query.requests" {
            let requests = told["connections"].take();
            told = json!({"total": told["total"], "requests": requests});
        }
        assert_eq!((done.exit, &done.json), (0, &told), "{line}");
        assert!(done.text.ends_with(text), "{line}:\n{}", done.text);
        let calls = bench.calls.lock().unwrap();
        assert_eq!(calls[1..], [(method.to_owned(), params)], "{line}");
    }
}

#[test]
fn what_is_stored_and_changed_is_shown_in_plain_text() {
    use show::stored::{added_profile, added_rules, changed, items, modules, updated_rule_sets};
    let used = json!(["Home", "Work"]);
    type Show = fn(&Json) -> String;
    let cases: [(Show, Json, &str); 22] = [
        (added_rules, json!({"rules": []}), "There are none."),
        (
            added_rules,
            json!({"rules": [
                {"position": 1, "rule": "MATCH,DIRECT", "off": true},
                {"position": 12, "rule": "DOMAIN,a.test,Auto"},
            ]}),
            "   1 off MATCH,DIRECT\n  12     DOMAIN,a.test,Auto",
        ),
        (
            changed,
            json!({"version": "1", "rule": "MATCH,DIRECT", "off": true}),
            "Off: MATCH,DIRECT",
        ),
        (
            changed,
            json!({"version": "1", "rule": "MATCH,DIRECT", "off": false}),
            "On: MATCH,DIRECT",
        ),
        (
            changed,
            json!({"version": "1", "rule": "MATCH,DIRECT", "was": "MATCH,Auto"}),
            "Changed: MATCH,Auto\nIs now:  MATCH,DIRECT",
        ),
        (
            changed,
            json!({"version": "1", "rule": "MATCH,DIRECT"}),
            "Saved: MATCH,DIRECT",
        ),
        (
            changed,
            json!({"version": "1", "was": "MATCH,DIRECT"}),
            "Deleted: MATCH,DIRECT",
        ),
        (
            changed,
            json!({"version": "1", "name": "One", "was": "Two", "profile": "Home"}),
            "Home now uses One. It was Two.",
        ),
        (
            changed,
            json!({"version": "1", "name": null, "was": null, "profile": "Home"}),
            "Home now uses no script.",
        ),
        (
            changed,
            json!({"version": "1", "name": "One", "checked": false, "affected": []}),
            "Saved: One\nNo profile uses it, so it was not checked.",
        ),
        (
            changed,
            json!({"version": "1", "name": "One", "checked": true, "affected": used}),
            "Saved: One\nUsed by: Home, Work",
        ),
        (
            changed,
            json!({"version": null, "name": "One"}),
            "Deleted: One",
        ),
        (
            changed,
            json!({"version": "1", "name": "Auto", "also_deleted": {
                "groups": ["Only"], "rules": ["MATCH,Auto"], "fronts": ["Tokyo"],
            }}),
            "Deleted: Auto\nAlso deleted: group Only\nAlso deleted: rule MATCH,Auto\n\
             Also deleted: dialer of Tokyo",
        ),
        (
            changed,
            json!({"version": null, "was": "Home", "current": "Work"}),
            "Deleted: Home\nCurrent profile: Work",
        ),
        (
            modules,
            json!({"decryption_on": false, "modules": [
                {"name": "A", "enabled": true, "in_force": false, "problem": "no file"},
                {"name": "B", "enabled": false},
            ]}),
            "on, not in force A  (no file)\noff              B\n\
             HTTPS decryption is off in the app, so no module is in force.",
        ),
        (
            items,
            json!({"kind": "script", "items": [
                {"name": "One", "updated_at": null, "size": 2048, "used_by": used},
            ]}),
            "never              2.0 KiB One  (used by: Home, Work)",
        ),
        (
            items,
            json!({"kind": "profile", "items": [
                {"name": "Home", "type": "url", "current": true, "script": "One",
                 "updated_at": null, "used_by": []},
            ]}),
            "* url    never           Home  (script: One)",
        ),
        (
            items,
            json!({"kind": "group", "items": [{"name": "Auto", "type": "select", "position": 1}]}),
            "   1 select       Auto",
        ),
        (
            items,
            json!({"kind": "rule_set", "items": [{"name": "ads", "id": "1"}, {"name": "own"}]}),
            "of the app     ads\nof the profile own",
        ),
        (
            items,
            json!({"kind": "node", "name": "Tokyo", "used_by": [], "note": "left out"}),
            "name:          Tokyo\nused by:       none",
        ),
        (
            added_profile,
            json!({"name": "Home", "current": true}),
            "Added Home. It is the current profile.",
        ),
        (
            updated_rule_sets,
            json!({"updated": [], "failed": []}),
            "Nothing was updated.",
        ),
    ];
    for (show, answer, text) in cases {
        assert_eq!(show(&answer), text, "{answer}");
    }
}

#[tokio::test]
async fn a_stop_ends_once_it_is_carried_out() {
    let mut stopping = status(false, true, "on");
    stopping["settled"] = json!(false);
    let statuses = [stopping.clone(), stopping, status(false, false, "off")];
    let bench = Bench::with(&statuses, Ok(Json::Null)).await;
    let done = bench.done(&["stop"]).await;
    assert_eq!((done.exit, &*done.text), (0, "Stopped."));
    let asked = bench.called().into_iter();
    assert_eq!(asked.filter(|call| call == "query.status").count(), 3);
    let last = bench.calls.lock().unwrap().last().cloned();
    let closes_all = ("asked.connections.close".into(), json!({"all": true}));
    assert_eq!(last, Some(closes_all));

    let bench = Bench::with(&[status(true, true, "on")], Ok(Json::Null)).await;
    let failure = bench.failure(&["stop"]).await;
    assert_eq!((failure.exit, &*failure.code), (1, "not_stopped"));
}

#[tokio::test]
async fn without_a_host_only_a_stop_succeeds() {
    let bench = Bench::empty();
    let stopped = bench.done(&["stop"]).await;
    assert_eq!((stopped.exit, stopped.json), (0, json!({"running": false})));
    let status = bench.done(&["status", "--json"]).await;
    assert_eq!((status.exit, status.json), (3, json!({"running": false})));
    let failure = bench.failure(&["proxy"]).await;
    assert_eq!((failure.exit, &*failure.code), (3, "never_opened"));
    let failure = bench.failure(&["start"]).await;
    assert_eq!((failure.exit, &*failure.code), (3, "never_opened"));
}

#[tokio::test]
async fn a_refusal_says_what_to_do() {
    let refused = |data: Json| json!({"code": -32000, "message": "2 match", "data": data});
    let candidates = json!([{"path": "3", "message": "香港"}, {"message": "香港 02"}]);
    for (line, data, code, message) in [
        (
            "dns",
            json!({"kind": "unsupported", "method": "query.dns"}),
            "unsupported",
            "another version",
        ),
        (
            "proxy use 香港",
            json!({"kind": "rejected", "reason": "ambiguous_name", "issues": candidates}),
            "ambiguous_name",
            "2 match\n  3  香港\n  香港 02",
        ),
    ] {
        let bench = Bench::with(&[], Err(refused(data))).await;
        let failure = bench.failure(&line.split(' ').collect::<Vec<_>>()).await;
        assert_eq!((failure.exit, &*failure.code), (1, code));
        assert!(failure.message.contains(message), "{}", failure.message);
    }
    let data = json!({"kind": "rejected", "issues": [{"message": "2 match"}]});
    let bench = Bench::with(&[], Err(refused(data))).await;
    assert_eq!(
        bench.failure(&["profile", "update"]).await.message,
        "2 match"
    );
}

#[tokio::test]
async fn an_update_that_fails_for_one_profile_fails() {
    let answer = json!({"updated": [], "failed": [{"id": 1, "name": "机场", "message": "404"}]});
    let bench = Bench::with(&[], Ok(answer)).await;
    let done = bench.done(&["profile", "update"]).await;
    assert_eq!(
        (done.exit, &done.json["error"]["code"]),
        (1, &json!("not_updated"))
    );
    assert_eq!(done.note.as_deref(), Some("Not updated:\n机场: 404"));
}

#[tokio::test]
async fn an_update_that_another_replaced_is_not_said_to_lack_a_subscription() {
    let answer = json!({"updated": [], "failed": []});
    let bench = Bench::with(&[], Ok(answer)).await;
    let done = bench.done(&["profile", "update"]).await;
    assert_eq!((done.exit, done.note), (0, None));
}

#[tokio::test]
async fn a_start_tells_how_it_ended() {
    let stopped = status(false, false, "off");
    let mut broken = stopped.clone();
    broken["error"] = json!({"code": "apply_failed", "message": "line 3: no such group"});
    let mut refused = status(true, true, "failed");
    refused["tun_error"] = json!({"code": "not_authorized", "message": ""});
    let mut faulty = status(true, true, "failed");
    faulty["tun_error"] = json!({"code": "fault", "message": "the device is busy"});
    let starting = [
        stopped,
        status(true, false, "off"),
        status(true, true, "pending"),
    ];
    let begun = |last: Json| [&starting[..], &[last]].concat();

    let bench = Bench::with(&begun(status(true, true, "on")), Ok(Json::Null)).await;
    let done = bench.done(&["start"]).await;
    assert_eq!((done.exit, &done.json["tun"]), (0, &json!("on")));
    assert!(
        done.text.starts_with("Started.\nRunning for"),
        "{}",
        done.text
    );
    let called = bench.called();
    let taken_over = ["host.quit", "run.begin"].map(|method| called.contains(&method.into()));
    assert_eq!(taken_over, [false; 2]);

    let bench = Bench::with(&begun(broken), Ok(Json::Null)).await;
    let failure = bench.failure(&["start"]).await;
    assert_eq!(
        (failure.exit, &*failure.message),
        (1, "line 3: no such group")
    );
    for (last, exit) in [(refused, 4), (faulty, 1)] {
        let bench = Bench::with(&begun(last), Ok(Json::Null)).await;
        let done = bench.done(&["start"]).await;
        assert_eq!((done.exit, &done.json["running"]), (exit, &json!(true)));
        assert!(done.note.unwrap().starts_with("Started, but TUN is off"));
    }

    let mut paused = status(true, false, "off");
    paused["suspended"] = json!(true);
    paused["settled"] = json!(true);
    let bench = Bench::with(&begun(paused), Ok(Json::Null)).await;
    let done = bench.done(&["start"]).await;
    assert!(
        done.text.contains("Paused on this network"),
        "{}",
        done.text
    );

    let bench = Bench::with(&[status(true, true, "on")], Ok(Json::Null)).await;
    let done = bench.done(&["start"]).await;
    assert!(done.text.starts_with("Already running."), "{}", done.text);
    assert!(!bench.called().contains(&"run.start".into()));
}

#[tokio::test]
async fn a_start_right_after_a_stop_does_not_take_the_last_run_for_its_own() {
    let mut stopping = status(false, true, "on");
    stopping["settled"] = json!(false);
    let mut restarting = status(true, true, "on");
    restarting["settled"] = json!(false);
    let mut failed = status(false, false, "off");
    failed["error"] = json!({"code": "start_failed", "message": "the port is taken"});
    let mut misconfigured = status(true, true, "on");
    misconfigured["error"] = json!({"code": "apply_failed", "message": "no such group"});

    let statuses = [stopping.clone(), restarting.clone(), failed];
    let bench = Bench::with(&statuses, Ok(Json::Null)).await;
    let failure = bench.failure(&["start"]).await;
    assert_eq!((failure.exit, &*failure.message), (1, "the port is taken"));

    let statuses = [stopping, restarting.clone(), misconfigured];
    let bench = Bench::with(&statuses, Ok(Json::Null)).await;
    let done = bench.done(&["start"]).await;
    assert_eq!(
        (done.exit, &done.json["error"]["code"]),
        (1, &json!("apply_failed"))
    );

    let bench = Bench::with(&[restarting, status(true, true, "on")], Ok(Json::Null)).await;
    let done = bench.done(&["start"]).await;
    assert!(done.text.starts_with("Started."), "{}", done.text);
}

/// A Unix socket has what was sent at once, so the paused clock leaps over no call.
#[cfg(unix)]
#[tokio::test]
async fn a_start_does_not_count_the_wait_for_the_user() {
    let mut asking = status(true, true, "pending");
    asking["lasts"] = json!(60);
    let statuses = [
        status(false, false, "off"),
        asking,
        status(true, false, "on"),
    ];
    let bench = Bench::with(&statuses, Ok(Json::Null)).await;
    pause();
    let since = Instant::now();
    let failure = bench.failure(&["start"]).await;
    assert_eq!((failure.exit, &*failure.code), (1, "timeout"));
    assert!(since.elapsed().as_secs() >= 85, "{:?}", since.elapsed());
}

#[tokio::test]
async fn a_start_ends_in_time_where_the_host_does_not_answer() {
    let statuses = [status(false, false, "off"), status(true, false, "off")];
    for method in ["host.hello", "state.watch", "query.status", "run.start"] {
        let bench = Bench::silent_at(method, &statuses, Ok(Json::Null)).await;
        let since = Instant::now();
        let failure = bench.failure(&["start"]).await;
        assert_eq!((failure.exit, &*failure.code), (1, "timeout"), "{method}");
        assert_eq!(since.elapsed().as_secs(), 30, "{method}");
        resume();
    }
}

/// The program is a script, which puts up the door of the fake.
#[cfg(unix)]
#[tokio::test]
async fn a_host_that_was_not_there_is_started_and_not_told_an_app_came() {
    use std::os::unix::fs::PermissionsExt;

    let statuses = [status(false, false, "off"), status(true, true, "on")];
    let bench = Bench::with(&statuses, Ok(Json::Null)).await;
    let data = bench.home.path().display().to_string();
    let door = Door::path(bench.home.path());
    fs::rename(&door, door.with_extension("ready")).unwrap();
    let programs = bench.home.path().join("app/MacOS");
    let program = match cfg!(target_os = "macos") {
        true => bench
            .home
            .path()
            .join("app/Library/LoginItems/FlClashHost.app/Contents/MacOS"),
        false => programs.clone(),
    };
    fs::create_dir_all(&program).unwrap();
    let program = program.join("FlClashHost");
    let script = format!("#!/bin/sh\ncat > '{data}/given'\nmv '{data}/host.ready' '{data}/host.json'\nexec sleep 5\n");
    fs::write(&program, script).unwrap();
    fs::set_permissions(&program, fs::Permissions::from_mode(0o755)).unwrap();
    let launch = json!({
        "version": "1.2.3", "home": {"data": data, "files": data, "cache": data},
        "device": {
            "os": "linux", "developer_build": false, "debug": false, "user_agent": "",
            "device_names": [], "language": "en", "system_version": "", "own_app": "", "roots": "",
        },
    });
    fs::write(bench.home.path().join("launch.json"), launch.to_string()).unwrap();

    let place = Place {
        programs,
        ..bench.place()
    };
    let done = run(Command::Start, false, &place).await;
    let done = done.unwrap_or_else(|failure| panic!("{}", failure.message));
    assert!(done.text.starts_with("Started."), "{}", done.text);
    let given: Json =
        serde_json::from_slice(&fs::read(bench.home.path().join("given")).unwrap()).unwrap();
    assert_eq!(given["version"], "1.2.3");
    assert!(bench.called().contains(&"run.start".into()));
    assert!(!bench.called().contains(&"run.begin".into()));
}

#[tokio::test]
async fn a_door_in_the_current_directory_is_not_the_apps() {
    let bench = Bench::with(&[status(true, true, "on")], Ok(Json::Null)).await;
    std::env::set_current_dir(bench.home.path()).unwrap();
    let place = Place {
        programs: bench.home.path().join("bin"),
        data: None,
    };
    let logs = Call::Logs {
        act: None,
        of: Listed {
            search: None,
            lines: 1,
        },
    };
    for command in [Command::Start, Command::Call(logs)] {
        let failure = run(command, false, &place).await.err().unwrap();
        assert_eq!((failure.exit, &*failure.code), (3, "never_opened"));
    }
    assert!(bench.called().is_empty());
}

#[test]
fn a_command_written_wrong_exits_with_2() {
    for line in [
        &["flc", "proxies", "pick"][..],
        &["flc", "traffic", "--days", "0"],
    ] {
        let error = Args::try_parse_from(line).err().unwrap();
        assert_eq!(error.exit_code(), 2, "{line:?}");
    }
}

#[test]
fn what_comes_from_outside_does_not_steer_a_terminal() {
    let name = "a\u{1b}[31mb\r\u{9b}2J\n香港";
    let mut done = Done::new(json!({"name": name}), name.into());
    for to_terminal in [true, false] {
        assert_eq!(printed(&done, false, to_terminal), "a[31mb2J\n香港\n");
        let json = printed(&done, true, to_terminal);
        assert!(!json.contains(['\u{1b}', '\u{9b}']), "{json:?}");
        assert_eq!(serde_json::from_str::<Json>(&json).unwrap(), done.json);
    }
    done.output = Output::Verbatim;
    assert_eq!(printed(&done, false, false), format!("{name}\n"));
    assert_eq!(printed(&done, false, true), "a[31mb2J\n香港\n");
}

#[tokio::test]
async fn a_captured_body_reaches_a_pipe_to_the_byte() {
    let text = "a\r\n\u{1b}[0m\tb";
    let answer = json!({"id": 1, "size": text.len(), "note": "data", "text": text});
    let bench = Bench::with(&[status(true, true, "off")], Ok(answer)).await;
    let done = bench.done(&["capture", "body", "1"]).await;
    assert_eq!(printed(&done, false, false), text);
    assert_eq!(done.note, None);
}

/// Each way to write a command, and what of the host it asks for. FILE is one that is there.
const WRITTEN: &[(&str, &str)] = &[
    ("status", "query.status"),
    ("start", "run.start"),
    ("stop", "run.stop"),
    ("quit", "host.quit"),
    ("mode", "query.status"),
    ("mode rule", "asked.mode.set"),
    ("tun", "query.status"),
    ("tun on", "asked.tun.switch"),
    ("system-proxy", "query.status"),
    ("system-proxy off", "asked.system_proxy.switch"),
    ("profile", "query.profiles"),
    ("profile list", "query.profiles"),
    ("profile use a", "profiles.use"),
    ("profile update", "profiles.refresh"),
    ("profile show", "query.profile"),
    ("profile info", "asked.items.list"),
    ("profile add https://a.test", "asked.profiles.add"),
    ("profile add --file FILE", "asked.profiles.add"),
    ("profile create a", "asked.profiles.create"),
    ("profile edit --file FILE", "asked.profiles.edit"),
    ("profile rename a b", "asked.profiles.rename"),
    ("profile delete a", "asked.profiles.delete"),
    ("proxy", "query.proxies"),
    ("proxy list", "query.proxies"),
    ("proxy use a", "proxies.pick"),
    ("proxy test", "proxies.test"),
    ("rule", "query.rules"),
    ("rule list", "query.rules"),
    ("rule search a", "query.rules"),
    ("rule match a.test", "query.route"),
    ("rule added", "asked.rules.list"),
    ("rule add MATCH,DIRECT", "asked.rules.add"),
    ("rule change 1 MATCH,DIRECT", "asked.rules.change"),
    ("rule move 1 --to 2", "asked.rules.move"),
    ("rule delete 1", "asked.rules.delete"),
    ("rule off 1", "asked.rules.switch"),
    ("rule on 1", "asked.rules.switch"),
    ("rule update", "asked.rule_sets.update"),
    ("rule sets", "asked.items.list"),
    ("rule sets list", "asked.items.list"),
    (
        "rule sets add a https://a.test --behavior domain --format mrs",
        "asked.rule_sets.add",
    ),
    ("module", "asked.modules.list"),
    ("module list", "asked.modules.list"),
    ("module show a", "asked.modules.read"),
    ("module add FILE", "asked.modules.add"),
    ("module edit a --set b=c", "asked.modules.edit"),
    ("module on a", "asked.modules.switch"),
    ("module off a", "asked.modules.switch"),
    ("module delete a", "asked.modules.delete"),
    ("script", "asked.items.list"),
    ("script list", "asked.items.list"),
    ("script show a", "asked.items.list"),
    ("script add a --file FILE", "asked.items.edit"),
    ("script edit a --rename b", "asked.items.edit"),
    ("script delete a", "asked.items.edit"),
    ("script use a", "asked.items.edit"),
    ("script use --none", "asked.items.edit"),
    ("node", "asked.items.list"),
    ("node list", "asked.items.list"),
    ("node show a", "asked.items.list"),
    ("node add --file FILE", "asked.items.edit"),
    ("node edit a --file FILE", "asked.items.edit"),
    ("node delete a", "asked.items.edit"),
    ("group", "asked.items.list"),
    ("group list", "asked.items.list"),
    ("group show a", "asked.items.list"),
    ("group add --file FILE", "asked.items.edit"),
    ("group edit a --file FILE", "asked.items.edit"),
    ("group delete a", "asked.items.edit"),
    ("connections", "query.connections"),
    ("connections list", "query.connections"),
    ("connections close 1", "asked.connections.close"),
    ("connections close --all", "asked.connections.close"),
    ("requests", "query.requests"),
    ("dns", "query.dns"),
    ("dns list", "query.dns"),
    ("dns lookup a.test", "asked.dns.query"),
    ("dns clear", "asked.dns.clear"),
    ("capture", "asked.captures.list"),
    ("capture list", "asked.captures.list"),
    ("capture show 1", "asked.captures.read"),
    ("capture body 1", "asked.captures.read"),
    ("capture on", "asked.captures.switch"),
    ("capture off", "asked.captures.switch"),
    ("ip", "asked.exit_ip"),
    ("tailscale", "asked.tailnet.status"),
    ("traffic", "query.traffic"),
    ("logs", "query.logs"),
    ("logs on", "asked.core_logs.switch"),
    ("logs off", "asked.core_logs.switch"),
];

/// Every command that can be written, those with others below them too.
fn all_commands(of: &clap::Command, path: &str, all: &mut BTreeSet<String>) {
    for command in of.get_subcommands().filter(|of| of.get_name() != "help") {
        let path = format!("{path} {}", command.get_name());
        all_commands(command, &path, all);
        all.insert(path);
    }
}

#[test]
fn every_feature_has_a_way_to_write_it() {
    let file = concat!(env!("CARGO_MANIFEST_DIR"), "/Cargo.toml");
    let (mut written, mut asked) = (BTreeSet::new(), BTreeSet::new());
    for (line, method) in WRITTEN {
        let words = line.split(' ').map(|word| word.replace("FILE", file));
        let words: Vec<_> = ["flc".to_owned()].into_iter().chain(words).collect();
        let matches = Args::command().try_get_matches_from(&words).unwrap();
        let (mut path, mut at) = (String::new(), &matches);
        while let Some((name, below)) = at.subcommand() {
            path = format!("{path} {name}");
            at = below;
        }
        written.insert(path);
        let args = Args::try_parse_from(&words).unwrap();
        let asks = match args.command {
            Command::Start => start::START,
            Command::Stop => start::STOP,
            Command::Quit => "host.quit",
            Command::Call(call) => match commands::asks(call) {
                Ok(asks) => asks.method,
                Err(failure) => panic!("{line}: {}", failure.message),
            },
        };
        assert_eq!(asks, *method, "{line}");
        asked.insert(asks);
    }
    let mut all = BTreeSet::new();
    all_commands(&Args::command(), "", &mut all);
    assert_eq!(written, all);
    let mut offered: BTreeSet<_> = query::offered::OFFERED.iter().map(|of| of.name).collect();
    // An assistant would end its own connection by it.
    assert!(offered.insert("host.quit"));
    assert_eq!(asked, offered);
}

#[test]
fn a_list_takes_no_other_command() {
    for line in [
        "profile list delete Work",
        "connections list close 1",
        "rule list delete 1",
    ] {
        let words = ["flc"].into_iter().chain(line.split(' '));
        let error = Args::try_parse_from(words).err().unwrap();
        assert_eq!(error.exit_code(), i32::from(USAGE), "{line}");
    }
}

#[tokio::test]
async fn a_quit_ends_once_the_host_is_gone() {
    let bench = Bench::with(&[], Ok(json!({"running": true}))).await;
    let goes = async {
        while !bench.called().contains(&"host.quit".into()) {
            yield_now().await;
        }
        fs::remove_file(Door::path(bench.home.path())).unwrap();
    };
    let quit = ["quit"];
    let (done, ()) = tokio::join!(bench.done(&quit), goes);
    assert_eq!((done.exit, &*done.text), (0, "FlClash has quit."));
    assert_eq!(bench.done(&quit).await.text, "FlClash is not running.");
}

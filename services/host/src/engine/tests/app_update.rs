use std::collections::BTreeMap;
use std::env::consts::ARCH;
use std::fs;
use std::path::{Path, PathBuf};
use std::pin::pin;
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use futures_util::future::{ready, BoxFuture, FutureExt};
use futures_util::poll;
use serde_json::{json, Value as Json};
use sha2::{Digest, Sha256};
use tokio::sync::{oneshot, watch};

use super::control::{app_of, app_on, App};
use super::sources::rows;
use crate::engine::app_update::{Replaces, Source, Update};
use crate::engine::control::{Done, Starts};
use crate::engine::served::Served;
use crate::engine::sources::Sources;
use crate::engine::system_work::{self, Outcome};
use crate::files::hex;
use crate::run::applying::Run;
use crate::run::tests::core::until;
use crate::tests::net::{page, serve, Web, OK};

const TAG: &str = "v1.2.3";
const APP: &[u8] = b"the app";

/// The releases, whose requests for a path that is held back wait to be let go.
struct Site {
    port: u16,
    pages: Arc<Mutex<BTreeMap<String, Vec<u8>>>>,
    asked: Arc<Mutex<Vec<String>>>,
    held: Arc<Mutex<BTreeMap<String, Receiver<()>>>>,
}

fn status(status: u16) -> Vec<u8> {
    format!("HTTP/1.1 {status} S\r\nContent-Length: 0\r\n\r\n").into_bytes()
}

fn asset(os: &str) -> String {
    let arch = match ARCH {
        "aarch64" => "arm64",
        _ => "amd64",
    };
    match os {
        "android" => format!("FlClash-1.2.3-android-{arch}.apk"),
        _ => format!("FlClash-1.2.3-{os}-{arch}.dmg"),
    }
}

fn file(name: &str) -> String {
    format!("releases/download/{TAG}/{name}")
}

const SUMS: &str = "releases/download/v1.2.3/FlClash-1.2.3-SHA256SUMS";
const LATEST: &str = "releases/latest";

impl Site {
    /// With one release, whose file for `os` is `APP`.
    fn new(os: &str) -> Self {
        let pages = Arc::<Mutex<BTreeMap<String, Vec<u8>>>>::default();
        let asked = Arc::<Mutex<Vec<String>>>::default();
        let held = Arc::<Mutex<BTreeMap<String, Receiver<()>>>>::default();
        let (answers, seen, holds) = (pages.clone(), asked.clone(), held.clone());
        let port = serve(move |url, _| {
            let path = url.splitn(4, '/').nth(3)?.to_owned();
            lock(&seen).push(path.clone());
            let hold = lock(&holds).remove(&path);
            if let Some(hold) = hold {
                let _ = hold.recv();
            }
            Some(lock(&answers).get(&path).cloned().unwrap_or(status(404)))
        });
        let site = Site {
            port,
            pages,
            asked,
            held,
        };
        let sum = hex(&Sha256::digest(APP));
        site.has(
            LATEST,
            page(&[], br#"{"tag_name":"v1.2.3","body":"notes"}"#),
        );
        site.has(
            SUMS,
            page(&[], format!("{sum}  {}\n", asset(os)).as_bytes()),
        );
        site.has(&file(&asset(os)), page(&[], APP));
        site
    }

    fn has(&self, path: &str, answer: Vec<u8>) {
        lock(&self.pages).insert(path.to_owned(), answer);
    }

    fn holds(&self, path: &str) -> Sender<()> {
        let (lets_go, held) = channel();
        lock(&self.held).insert(path.to_owned(), held);
        lets_go
    }

    fn asked(&self) -> Vec<String> {
        lock(&self.asked).clone()
    }
}

/// Unpacks into a file beside, and installs as it is told to.
#[derive(Default)]
struct Replacer {
    is_fixed: bool,
    broken: bool,
    installs: Mutex<Vec<(PathBuf, u32)>>,
    ends: Mutex<Vec<oneshot::Receiver<bool>>>,
}

impl Replaces for Arc<Replacer> {
    fn can_replace(&self) -> bool {
        !self.is_fixed
    }

    fn unpack(&self, file: PathBuf) -> BoxFuture<'static, Result<PathBuf, String>> {
        let unpacked = file.with_extension("app");
        ready(if self.broken {
            Err("no app in it".into())
        } else {
            fs::rename(file, &unpacked).unwrap();
            Ok(unpacked)
        })
        .boxed()
    }

    fn install(&self, update: Update) -> BoxFuture<'static, Result<(), String>> {
        assert_eq!(update.tag, TAG);
        assert_eq!(update.failure.file_name().unwrap(), "install-failed");
        lock(&self.installs).push((update.file, update.pid));
        let end = lock(&self.ends).pop();
        async move {
            let started = match end {
                Some(end) => end.await.unwrap(),
                None => true,
            };
            started.then_some(()).ok_or("refused".into())
        }
        .boxed()
    }
}

struct Computer {
    served: Served,
    replacer: Arc<Replacer>,
}

impl Starts for Computer {
    fn run(&self) -> &Run<Sources> {
        self.served.run()
    }

    fn abilities(&self) -> &'static [&'static str] {
        self.served.abilities()
    }

    fn connect(&self) {
        self.served.connect();
    }

    fn start(&self) -> Result<(), ApiError> {
        self.served.start()
    }

    fn stop(&self) -> Result<(), ApiError> {
        self.served.stop()
    }

    fn restart(&self) -> Done {
        self.served.restart()
    }

    fn replacer(&self) -> Option<&dyn Replaces> {
        Some(&self.replacer)
    }

    fn collect_usage(&self) {
        self.served.collect_usage();
    }

    fn record_usage(&self, on: bool) {
        self.served.record_usage(on);
    }
}

struct Bench {
    app: App,
    site: Site,
    /// Whether the app is there to ask the system.
    follows: watch::Receiver<()>,
}

async fn computer(replacer: &Arc<Replacer>) -> Bench {
    let replacer = replacer.clone();
    let starts = |served| Box::new(Computer { served, replacer }) as Box<dyn Starts>;
    let app = app_of("macos", &rows(), false, || {}, starts).await;
    Bench::of(app, "macos")
}

async fn phone() -> Bench {
    Bench::of(app_on("android", &rows(), false, || {}).await, "android")
}

impl Bench {
    fn of(app: App, os: &str) -> Self {
        let site = Site::new(os);
        let at = format!("http://127.0.0.1:{}", site.port);
        let source = Source {
            api: at.clone(),
            web: at,
        };
        assert!(app.engine.app_update.source.set(source).is_ok());
        let follows = app.engine.service.followed.subscribe();
        Bench { app, site, follows }
    }

    fn topic(&self, name: &str) -> Json {
        let (published, _) = self.app.engine.topics.watch();
        let mut published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"][name].take()
    }

    fn state(&self) -> String {
        let state = &self.topic("app_update")["state"];
        state.as_str().unwrap().to_owned()
    }

    async fn turns(&self, state: &str) {
        until(|| self.state() == state).await;
    }

    /// Why the last did not end well, once it has.
    async fn failed(&self) -> String {
        let failure = || self.topic("app_update")["failure"].take();
        until(|| !failure().is_null()).await;
        assert_eq!(self.state(), "idle");
        assert_eq!(failure()["tag"], TAG);
        let reason = &failure()["error"]["data"]["reason"];
        reason.as_str().unwrap().to_owned()
    }

    async fn asks(&self, name: &str, params: Json) -> Result<Json, ApiError> {
        self.app.answer(&format!("app_update.{name}"), params).await
    }

    async fn finds(&self) {
        let found = self.asks("check", json!({"installed": "1.2.2"})).await;
        let release = json!({"found": "release", "tag": TAG, "notes": "notes"});
        assert_eq!(found.unwrap(), release);
    }

    async fn begins(&self) {
        self.finds().await;
        let begun = self.asks("download", json!({"tag": TAG})).await;
        begun.unwrap();
    }

    async fn gets(&self) {
        self.begins().await;
        self.turns("ready").await;
    }

    fn updates(&self) -> PathBuf {
        self.app.base.sources.host.home.join("update")
    }

    /// Of downloads; none of one that is gone.
    fn kept(&self) -> usize {
        fs::read_dir(self.updates()).map_or(0, Iterator::count)
    }

    fn work(&self) -> Vec<Json> {
        self.topic("system_work").as_array().unwrap().clone()
    }

    /// Once the system is asked for as many things.
    async fn works(&self, count: usize) -> Json {
        until(|| self.work().len() == count).await;
        self.work().pop().unwrap()
    }

    async fn tells(&self, work: &Json, result: &str, reason: Option<i64>) {
        let done = json!({"id": work["id"], "result": result, "reason": reason, "message": "why"});
        self.app.call("system_work.done", done).await.unwrap();
    }

    /// Has the system download `body`.
    async fn system_gets(&self, body: &[u8]) -> Json {
        self.begins().await;
        let work = self.works(1).await;
        fs::write(work["download"]["path"].as_str().unwrap(), body).unwrap();
        self.tells(&work, "ok", None).await;
        work
    }

    fn installing(&self) -> tokio::task::JoinHandle<Json> {
        let answer = self.app.ask("app_update.install", json!({}));
        tokio::spawn(async move {
            let mut done: Json = serde_json::from_slice(&answer.await.unwrap()).unwrap();
            done["result"].take()
        })
    }
}

fn is_conflict(answer: Result<Json, ApiError>) -> bool {
    let data = answer.unwrap_err().data;
    serde_json::to_value(data).unwrap()["state"] == "app_update"
}

#[tokio::test]
async fn one_that_is_no_newer_is_not_offered_unless_any_is_wanted() {
    let bench = computer(&Arc::default()).await;
    assert_eq!(
        bench.topic("app_update"),
        json!({"state": "idle", "installable": true, "failure": null})
    );
    for installed in ["1.2.3", "1.3.0-pre.1", "v2.0.0"] {
        let found = bench.asks("check", json!({"installed": installed})).await;
        assert_eq!(found.unwrap(), json!({"found": "nothing"}), "{installed}");
    }
    for installed in [json!("v1.2.3-pre.4"), json!("no version"), Json::Null] {
        let found = bench.asks("check", json!({"installed": installed})).await;
        assert_eq!(found.unwrap()["tag"], TAG, "{installed}");
    }
}

fn sample() -> Json {
    serde_json::from_str(include_str!("../../../tests/wire/app_update.json")).unwrap()
}

#[tokio::test]
async fn the_interface_and_the_host_name_the_same() {
    let sample = sample();
    let bench = phone().await;
    let mut told = vec![bench.topic("app_update")];
    let lets_go = bench.site.holds(LATEST);
    let mut found = vec![];
    let check = tokio::spawn(
        bench
            .app
            .ask("app_update.check", json!({"installed": null})),
    );
    bench.turns("checking").await;
    told.push(bench.topic("app_update"));
    lets_go.send(()).unwrap();
    let release: Json = serde_json::from_slice(&check.await.unwrap().unwrap()).unwrap();
    found.push(release["result"].clone());
    let nothing = bench.asks("check", json!({"installed": TAG})).await;
    found.push(nothing.unwrap());
    bench.begins().await;
    let work = bench.works(1).await;
    let moved = json!({"id": work["id"], "received": 500, "total": 1000});
    bench.app.call("system_work.progress", moved).await.unwrap();
    told.push(bench.topic("app_update"));
    fs::write(work["download"]["path"].as_str().unwrap(), APP).unwrap();
    bench.tells(&work, "ok", None).await;
    bench.turns("ready").await;
    told.push(bench.topic("app_update"));
    let downloaded = bench.asks("check", json!({"installed": null})).await;
    found.push(downloaded.unwrap());
    let states = ["idle", "checking", "downloading", "ready"];
    assert_eq!(told, states.map(|state| sample["topics"][state].clone()));
    assert_eq!(json!(found), sample["found"]);

    let installing = bench.installing();
    let install = bench.works(2).await;
    let fields = |work: &Json| -> Vec<String> {
        let keys = |of: &Json| of.as_object().unwrap().keys().cloned().collect::<Vec<_>>();
        [keys(work), work.get("download").map_or(vec![], keys)].concat()
    };
    let named = sample["work"].as_array().unwrap();
    assert_eq!(
        [&work, &install].map(fields),
        [&named[0], &named[1]].map(fields)
    );
    bench.tells(&install, "aborted", None).await;
    installing.await.unwrap();
}

#[tokio::test]
async fn checks_at_once_are_one_and_none_disturbs_a_download() {
    let bench = computer(&Arc::default()).await;
    let lets_go = bench.site.holds(LATEST);
    let checks = ["1.2.2", "1.2.3"].map(|installed| {
        let installed = json!({"installed": installed});
        tokio::spawn(bench.app.ask("app_update.check", installed))
    });
    until(|| bench.site.asked().len() == 1).await;
    assert_eq!(bench.state(), "checking");
    lets_go.send(()).unwrap();
    let mut found = vec![];
    for check in checks {
        let answer = check.await.unwrap().unwrap();
        let answer: Json = serde_json::from_slice(&answer).unwrap();
        found.push(answer["result"]["found"].clone());
    }
    assert_eq!(found, ["release", "nothing"]);
    assert_eq!(bench.site.asked(), [LATEST]);

    bench.gets().await;
    let found = bench.asks("check", json!({"installed": "1.2.2"})).await;
    assert_eq!(found.unwrap(), json!({"found": "downloaded"}));
    assert_eq!(bench.state(), "ready");
}

#[tokio::test]
async fn only_the_release_that_was_found_is_downloaded() {
    let bench = computer(&Arc::default()).await;
    assert!(is_conflict(
        bench.asks("download", json!({"tag": TAG})).await
    ));
    assert!(bench.site.asked().is_empty());
    bench.finds().await;
    for tag in [
        "v1.2.2",
        "v1.2.3/../../../evil",
        "https://example.com/v1.2.3",
        "",
    ] {
        let begun = bench.asks("download", json!({"tag": tag})).await;
        assert!(is_conflict(begun), "{tag}");
    }
    assert_eq!(bench.site.asked(), [LATEST]);
    assert!(is_conflict(bench.asks("install", json!({"pid": 7})).await));

    bench
        .asks("download", json!({"tag": TAG, "url": "http://example.com"}))
        .await
        .unwrap();
    bench.turns("ready").await;
    let downloaded = file(&asset("macos"));
    assert_eq!(bench.site.asked(), [LATEST, SUMS, &downloaded]);
    assert!(is_conflict(
        bench.asks("download", json!({"tag": TAG})).await
    ));
}

#[tokio::test]
async fn a_file_that_is_not_the_released_one_is_deleted_and_never_installed() {
    let replacer = Arc::new(Replacer::default());
    let bench = computer(&replacer).await;
    let name = asset("macos");
    let other = page(&[], b"another app");
    for (path, answer, reason) in [
        (&*file(&name), other.clone(), "update_not_verified"),
        (&*file(&name), status(404), "update_file_missing"),
        (&*file(&name), status(503), "request_bad_response"),
        (SUMS, status(404), "update_file_missing"),
        (SUMS, page(&[], b"none"), "update_file_missing"),
        (SUMS, status(503), "request_bad_response"),
    ] {
        let usual = lock(&bench.site.pages).get(path).cloned().unwrap();
        bench.site.has(path, answer);
        bench.begins().await;
        assert_eq!(bench.failed().await, reason, "{path}");
        assert_eq!(bench.kept(), 0, "{path}");
        let installed = bench.asks("install", json!({"pid": 7})).await;
        assert!(is_conflict(installed), "{path}");
        bench.site.has(path, usual);
    }
    assert!(lock(&replacer.installs).is_empty());
    bench.asks("dismiss", json!({})).await.unwrap();
    assert!(bench.topic("app_update")["failure"].is_null());

    let phone = phone().await;
    let work = phone.system_gets(b"another app").await;
    assert_eq!(phone.failed().await, "update_not_verified");
    assert!(!Path::new(work["download"]["path"].as_str().unwrap()).exists());
    assert_eq!(phone.kept(), 0);
    assert!(phone.work().is_empty());
    assert!(is_conflict(phone.asks("install", json!({})).await));
}

#[tokio::test]
async fn a_cancelled_download_leaves_nothing_and_tells_of_no_failure() {
    let bench = computer(&Arc::default()).await;
    let name = file(&asset("macos"));
    for path in [SUMS, &name] {
        let _held = bench.site.holds(path);
        let before = bench.site.asked().len();
        bench.begins().await;
        until(|| {
            bench.site.asked()[before..]
                .iter()
                .any(|asked| asked == path)
        })
        .await;
        assert_eq!(bench.state(), "downloading");
        bench
            .app
            .call("app_update.cancel", json!({}))
            .await
            .unwrap();
        bench.turns("idle").await;
        assert_eq!(bench.kept(), 0);
        assert!(bench.topic("app_update")["failure"].is_null());
    }
    bench.gets().await;
}

#[tokio::test]
async fn an_app_that_cannot_unpack_it_or_be_replaced_says_so() {
    let broken = Arc::new(Replacer {
        broken: true,
        ..Replacer::default()
    });
    let bench = computer(&broken).await;
    bench.begins().await;
    assert_eq!(bench.failed().await, "update_not_unpacked");
    assert_eq!(bench.kept(), 0);

    let fixed = Arc::new(Replacer {
        is_fixed: true,
        ..Replacer::default()
    });
    let bench = computer(&fixed).await;
    assert_eq!(bench.topic("app_update")["installable"], false);
    bench.finds().await;
    assert!(is_conflict(
        bench.asks("download", json!({"tag": TAG})).await
    ));
    assert_eq!(bench.site.asked(), [LATEST]);
}

#[tokio::test]
async fn a_desktop_is_replaced_once_and_may_try_again() {
    let replacer = Arc::new(Replacer::default());
    let bench = computer(&replacer).await;
    bench.gets().await;
    let (ends, end) = oneshot::channel();
    lock(&replacer.ends).push(end);
    let first = bench.app.ask("app_update.install", json!({"pid": 7}));
    let first = tokio::spawn(first);
    until(|| lock(&replacer.installs).len() == 1).await;
    assert!(is_conflict(bench.asks("install", json!({"pid": 7})).await));
    assert!(is_conflict(bench.asks("dismiss", json!({})).await));
    ends.send(false).unwrap();
    let answer: Json = serde_json::from_slice(&first.await.unwrap().unwrap()).unwrap();
    assert_eq!(answer["result"], "not_started");
    assert_eq!(bench.state(), "ready");
    assert!(
        is_conflict(bench.asks("install", json!({})).await),
        "whom to wait for"
    );
    let started = bench.asks("install", json!({"pid": 8})).await;
    assert_eq!(started.unwrap(), "started");
    let installs = lock(&replacer.installs).clone();
    let pids: Vec<_> = installs.iter().map(|(_, pid)| *pid).collect();
    assert_eq!(pids, [7, 8]);
    assert_eq!(fs::read(&installs[1].0).unwrap(), APP);
    bench.asks("dismiss", json!({})).await.unwrap();
    assert_eq!((&*bench.state(), bench.kept()), ("idle", 0));
}

#[tokio::test]
async fn what_an_earlier_host_left_is_told_of_and_deleted() {
    let home = PathBuf::from("update");
    let replacer = Arc::new(Replacer::default());
    for (left, failure) in [
        (Some("v1.2.0\nmv: refused\n"), json!("v1.2.0")),
        (Some("torn"), Json::Null),
        (None, Json::Null),
    ] {
        let bench = computer(&replacer).await;
        until(|| *bench.app.engine.app_update.swept.borrow()).await;
        let updates = bench.updates();
        assert!(updates.ends_with(&home));
        fs::create_dir_all(updates.join("old-1")).unwrap();
        if let Some(left) = left {
            fs::write(updates.join("install-failed"), left).unwrap();
        }
        bench.app.engine.clone().sweep_updates().await;
        assert!(!updates.exists());
        let topic = bench.topic("app_update");
        assert_eq!(topic["failure"]["tag"], failure);
        if !failure.is_null() {
            assert_eq!(
                topic["failure"]["error"]["data"]["reason"],
                "update_not_installed"
            );
            assert!(!topic.to_string().contains("refused"));
        }
    }
}

#[tokio::test]
async fn nothing_of_an_update_goes_direct_while_the_core_is_away() {
    let web = Web::serving(|_| OK.into()).await;
    let app = app_on("macos", &rows(), false, || {}).await;
    let at = format!("http://localhost:{}/token", web.port);
    let source = Source {
        api: at.clone(),
        web: at,
    };
    assert!(app.engine.app_update.source.set(source).is_ok());
    app.lose_core_of_a_run().await;
    let found = app
        .answer("app_update.check", json!({"installed": "1.0.0"}))
        .await;
    assert!(found.is_err());
    assert_eq!(web.seen(), Vec::<String>::new());
    let logged = lock(&app.base.logged).join("\n");
    let (_, credential) = app.base.sources.settings.borrow().clone().unwrap();
    assert!(
        !credential.is_empty() && !logged.contains(&credential),
        "{logged}"
    );
}

#[tokio::test]
async fn android_is_asked_for_the_download_and_keeps_it_until_it_is_dropped() {
    let bench = phone().await;
    assert!(
        bench.work().is_empty(),
        "so what a former host asked for goes"
    );
    bench.begins().await;
    let work = bench.works(1).await;
    let download = &work["download"];
    let url = format!(
        "http://127.0.0.1:{}/{}",
        bench.site.port,
        file(&asset("android"))
    );
    assert_eq!(download["url"], url);
    let path = PathBuf::from(download["path"].as_str().unwrap());
    assert!(path.starts_with(bench.updates()) && path.ends_with(asset("android")));
    assert!(download["user_agent"]
        .as_str()
        .unwrap()
        .starts_with("Mozilla/"));
    assert_eq!(bench.site.asked(), [LATEST, SUMS]);

    for (id, received, shown) in [
        (&work["id"], 500, 500),
        (&json!("another"), 900, 500),
        (&work["id"], 505, 500),
        (&work["id"], 1000, 1000),
    ] {
        let moved = json!({"id": id, "received": received, "total": 1000});
        bench.app.call("system_work.progress", moved).await.unwrap();
        assert_eq!(bench.topic("app_update")["received"], shown);
    }
    bench.tells(&json!({"id": "another"}), "failed", None).await;
    assert_eq!(bench.state(), "downloading");
    fs::write(&path, APP).unwrap();
    bench.tells(&work, "ok", None).await;
    bench.turns("ready").await;
    assert_eq!(bench.work(), std::slice::from_ref(&work));
    bench.asks("dismiss", json!({})).await.unwrap();
    assert!(bench.work().is_empty() && !path.exists());

    bench.begins().await;
    let again = bench.works(1).await;
    assert_ne!(again["id"], work["id"]);
    bench
        .app
        .call("app_update.cancel", json!({}))
        .await
        .unwrap();
    assert!(bench.work().is_empty());
    bench.turns("idle").await;
    bench.tells(&again, "ok", None).await;
    assert_eq!((&*bench.state(), bench.kept()), ("idle", 0));
}

#[tokio::test]
async fn a_download_of_androids_that_fails_says_why() {
    let bench = phone().await;
    for (reason, error) in [
        (Some(404), "update_file_missing"),
        (Some(1006), "system_download"),
        (None, "system_download"),
    ] {
        bench.begins().await;
        let work = bench.works(1).await;
        bench.tells(&work, "failed", reason).await;
        assert_eq!(bench.failed().await, error);
        assert!(bench.work().is_empty());
    }

    let Bench { app, site, follows } = bench;
    let bench = Bench {
        follows: app.engine.service.followed.subscribe(),
        app,
        site,
    };
    drop(follows);
    bench.begins().await;
    bench.works(1).await;
    let Bench { app, site, follows } = bench;
    drop(follows);
    let alone = Bench {
        follows: watch::channel(()).1,
        app,
        site,
    };
    assert_eq!(alone.failed().await, "system_download");
    alone.begins().await;
    assert_eq!(alone.failed().await, "system_download");
    assert!(alone.work().is_empty());
}

#[tokio::test]
async fn how_androids_installing_ends_decides_what_is_kept() {
    let bench = phone().await;
    let ends = [
        ("needs_permission", "needs_permission", true, false),
        ("no_window", "not_started", true, false),
        ("aborted", "stopped", true, false),
        ("failed", "settled", false, true),
        ("ok", "settled", false, false),
    ];
    let mut results: Vec<_> = ends.iter().map(|(result, ..)| json!(result)).collect();
    let mut named = sample()["results"].as_array().unwrap().clone();
    results.sort_by_key(Json::to_string);
    named.sort_by_key(Json::to_string);
    assert_eq!(results, named);
    for (result, answer, is_kept, is_told) in ends {
        if bench.state() == "idle" {
            bench.system_gets(APP).await;
            bench.turns("ready").await;
        }
        let download = bench.works(1).await;
        let installing = bench.installing();
        let work = bench.works(2).await;
        assert_eq!(work["install"], download["id"]);
        bench.tells(&work, result, None).await;
        assert_eq!(installing.await.unwrap(), answer, "{result}");
        assert_eq!(bench.state() == "ready", is_kept, "{result}");
        assert_eq!(bench.work().len(), usize::from(is_kept), "{result}");
        let failure = bench.topic("app_update")["failure"].take();
        assert_eq!(!failure.is_null(), is_told, "{result}");
        if is_told {
            assert_eq!(failure["error"]["data"]["reason"], "update_not_installed");
        }
        assert_eq!(bench.kept(), usize::from(is_kept), "{result}");
    }
}

#[tokio::test]
async fn another_installing_takes_the_place_of_one_that_was_forgotten() {
    let mut bench = phone().await;
    bench.system_gets(APP).await;
    bench.turns("ready").await;
    let first = bench.installing();
    let old = bench.works(2).await;
    let second = bench.installing();
    assert_eq!(first.await.unwrap(), "stopped");
    let new = bench.works(2).await;
    assert_ne!(old["id"], new["id"]);
    bench.tells(&old, "failed", None).await;
    assert_eq!(bench.state(), "ready");
    bench.follows = watch::channel(()).1;
    assert_eq!(second.await.unwrap(), "not_started");
    assert_eq!(
        bench.work().len(),
        1,
        "the download is kept for another try"
    );
    let alone = bench.asks("install", json!({})).await;
    assert_eq!(alone.unwrap(), "not_started");

    bench.follows = bench.app.engine.service.followed.subscribe();
    let third = bench.installing();
    bench.works(2).await;
    bench.asks("dismiss", json!({})).await.unwrap();
    assert_eq!(third.await.unwrap(), "stopped");
    assert!(bench.work().is_empty());
    tokio::time::sleep(Duration::from_millis(20)).await;
    assert_eq!((&*bench.state(), bench.kept()), ("idle", 0));
}

#[tokio::test]
async fn an_answer_that_another_installing_overtakes_changes_nothing() {
    let bench = phone().await;
    bench.system_gets(APP).await;
    bench.turns("ready").await;
    let first = bench.installing();
    let old = bench.works(2).await;
    let engine = &bench.app.engine;
    engine.app_update.done(system_work::Done {
        id: old["id"].as_str().unwrap().into(),
        result: Outcome::Failed,
        reason: None,
        message: String::new(),
    });
    let mut second = pin!(engine.have_installed());
    assert!(poll!(&mut second).is_pending());
    assert_eq!(first.await.unwrap(), "stopped");
    assert_eq!(bench.state(), "ready");
    assert_eq!((bench.work().len(), bench.kept()), (2, 1));
}

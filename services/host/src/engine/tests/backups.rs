use std::fs;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use serde_json::{json, Value as Json};
use tokio::spawn;

use super::control::{app_with, App};
use super::sources::rows;
use crate::run::tests::core::until;
use crate::schema::PROFILES;
use crate::tests::web_dav::{status, Act, Dav, DIRECTORY};

fn paused_in(ssid: &str) -> Json {
    json!([{"ssid": ssid, "action": "pause"}])
}

fn left_in_temp(app: &App) -> usize {
    let temp = fs::read_dir(app.base.app.home.path().join("temp")).unwrap();
    let names = temp.map(|entry| entry.unwrap().file_name().into_string().unwrap());
    names.filter(|name| name.starts_with("backup")).count()
}

#[tokio::test]
async fn a_backup_goes_to_the_server_and_comes_back() {
    let app = app_with(&rows(), true, || {}).await;
    let dav = Dav::serving(|_| Act::Serve).await;
    app.edit("/davProps", dav.account()).await;
    app.edit("/onDemand/networks", paused_in("home")).await;
    let file = app.base.app.home.path().join("profiles/1.yaml");
    fs::write(&file, "proxies: [] # mine\n").unwrap();
    app.answer("backup.upload", json!({})).await.unwrap();
    let name = dav.backup();

    app.edit("/onDemand/networks", paused_in("other")).await;
    fs::write(&file, "").unwrap();
    let taken = json!({"name": name, "all": true});
    app.answer("backup.download", taken).await.unwrap();
    assert_eq!(app.setting("/onDemand/networks"), paused_in("home"));
    assert_eq!(fs::read_to_string(&file).unwrap(), "proxies: [] # mine\n");
    let seen: Vec<_> = lock(&dav.seen)
        .iter()
        .map(|asked| asked.method.clone())
        .collect();
    let all = ["PROPFIND", "PROPFIND", "MKCOL", "PUT", "MOVE", "GET"];
    assert_eq!(seen, all);
    assert_eq!(left_in_temp(&app), 0);
}

#[tokio::test]
async fn a_download_that_breaks_changes_nothing() {
    let app = app_with(&rows(), true, || {}).await;
    let dav = Dav::serving(|_| Act::Break).await;
    app.edit("/davProps", dav.account()).await;
    app.edit("/onDemand/networks", paused_in("home")).await;
    let before = app.base.app.rows(&PROFILES).await;
    let taken = json!({"name": "backup.zip", "all": true});
    app.answer("backup.download", taken).await.unwrap_err();
    assert_eq!(app.base.app.rows(&PROFILES).await, before);
    assert_eq!(app.setting("/onDemand/networks"), paused_in("home"));
    assert!(app.base.app.home.path().join("profiles/1.yaml").exists());
    assert_eq!(left_in_temp(&app), 0);
}

const OLD: &str = "/base/FlClash/backup.zip";

fn shown(app: &App) -> Json {
    let (published, _) = app.base.app.topics.watch();
    let mut published: Json = serde_json::from_slice(&published).unwrap();
    published["topics"]["web_dav"].take()
}

fn names(shown: &Json) -> Vec<&str> {
    let files = shown["files"].as_array().unwrap().iter();
    files.map(|file| file["name"].as_str().unwrap()).collect()
}

/// A server with one backup, and what it does next.
async fn served() -> (App, Dav, Arc<Mutex<Option<&'static str>>>) {
    let app = app_with(&rows(), true, || {}).await;
    let hangs = Arc::new(Mutex::new(None));
    let on = hangs.clone();
    let dav = Dav::serving(move |asked| match *lock(&on) {
        Some("503") => status("503 Service Unavailable"),
        Some(method) if asked.method == method => Act::Hang,
        _ => Act::Serve,
    })
    .await;
    dav.put(DIRECTORY, "");
    dav.put(OLD, "old");
    app.edit("/davProps", dav.account()).await;
    app.answer("backup.list", json!({})).await.unwrap();
    assert_eq!(names(&shown(&app)), ["backup.zip"]);
    (app, dav, hangs)
}

#[tokio::test]
async fn an_account_is_saved_once_it_works() {
    let app = app_with(&rows(), true, || {}).await;
    let mut answers = vec![Act::Serve, status("401 Unauthorized")];
    let dav = Dav::serving(move |_| answers.pop().unwrap_or(Act::Serve)).await;
    let account = json!({"account": dav.account()});
    let error = app.answer("backup.sign_in", account.clone()).await;
    let error = serde_json::to_value(error.unwrap_err().data).unwrap();
    assert_eq!(error["reason"], "web_dav_login");
    assert_eq!(app.setting("/davProps"), Json::Null);
    app.answer("backup.sign_in", account).await.unwrap();
    assert_eq!(app.setting("/davProps/uri"), dav.account()["uri"]);
    assert_eq!(names(&shown(&app)), [""; 0]);
}

#[tokio::test]
async fn a_password_shaped_like_a_stored_one_is_kept() {
    let app = app_with(&rows(), true, || {}).await;
    let dav = Dav::serving(|_| Act::Serve).await;
    let mut account = dav.account();
    account["password"] = "v1.a.b".into();
    let account = json!({"account": account});
    app.answer("backup.sign_in", account).await.unwrap();
    assert_ne!(app.setting("/davProps/password"), "v1.a.b");
    let (published, _) = app.base.app.topics.watch();
    let published: Json = serde_json::from_slice(&published).unwrap();
    assert_eq!(published["topics"]["davProps"]["password"], "v1.a.b");
}

#[tokio::test]
async fn a_list_that_fails_keeps_the_last() {
    let (app, _dav, does) = served().await;
    *lock(&does) = Some("503");
    app.answer("backup.list", json!({})).await.unwrap();
    let shown = shown(&app);
    assert_eq!(names(&shown), ["backup.zip"]);
    assert_eq!(shown["fault"]["is_upload"], false);
}

#[tokio::test]
async fn a_backup_to_a_file_does_not_wait_for_a_list() {
    let (app, _dav, does) = served().await;
    *lock(&does) = Some("PROPFIND");
    let list = spawn(app.ask("backup.list", json!({})));
    until(|| shown(&app)["is_listing"] == true).await;
    app.answer("backup.pack", json!({})).await.unwrap();
    assert!(!list.is_finished());
    list.abort();
}

#[tokio::test]
async fn nothing_is_packed_or_restored_while_a_backup_goes_on() {
    let (app, _dav, does) = served().await;
    *lock(&does) = Some("PUT");
    let upload = spawn(app.ask("backup.upload", json!({})));
    until(|| shown(&app)["upload"] != Json::Null).await;
    let given = json!({"file": "backup.zip", "all": true});
    for (name, params) in [("backup.pack", json!({})), ("backup.unpack", given)] {
        let refused = app.answer(name, params).await.unwrap_err();
        let refused = serde_json::to_value(refused.data).unwrap();
        assert_eq!(refused["reason"], "backup_busy", "{name}: {refused}");
    }
    assert!(!upload.is_finished());
    upload.abort();
}

#[tokio::test]
async fn a_cancelled_backup_leaves_what_was_there() {
    let (app, dav, does) = served().await;
    *lock(&does) = Some("PUT");
    let upload = spawn(app.ask("backup.upload", json!({})));
    until(|| shown(&app)["upload"]["sent"]["done"].as_u64() > Some(0)).await;
    app.answer("backup.cancel", json!({})).await.unwrap();
    assert_eq!(shown(&app)["upload"], Json::Null);
    upload.await.unwrap().unwrap_err();
    assert_eq!(shown(&app)["fault"], Json::Null);
    assert_eq!(dav.names(), [DIRECTORY, OLD]);

    *lock(&does) = None;
    app.answer("backup.upload", json!({})).await.unwrap();
    let shown = shown(&app);
    let [new, "backup.zip"] = names(&shown)[..] else {
        panic!("{shown}");
    };
    assert!(new.starts_with("FlClash_backup_android_"), "{new}");
}

#[tokio::test]
async fn only_a_listed_backup_is_deleted() {
    let (app, dav, _) = served().await;
    dav.put("/base/FlClash/notes.txt", "mine");
    let others = json!({"names": ["", "..", "notes.txt", "../FlClash", "backup.zip/"]});
    app.answer("backup.delete", others).await.unwrap();
    assert!(!dav.calls().contains(&"DELETE".to_owned()));
    let listed = json!({"names": ["backup.zip"]});
    app.answer("backup.delete", listed).await.unwrap();
    assert_eq!(names(&shown(&app)), [""; 0]);
    assert_eq!(dav.names(), [DIRECTORY, "/base/FlClash/notes.txt"]);
}

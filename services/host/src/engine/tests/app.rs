use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use serde_json::{json, Value as Json};
use tokio::sync::watch;
use tokio::time::{sleep, timeout};

use super::control::{app_with, App};
use super::hotkeys::asked;
use super::sources::rows;
use crate::desktop::tests::Fake;
use crate::engine::app::{Asked, Resident};
use crate::engine::notices;
use crate::run::status::NoticeKind;
use crate::run::tests::core::until;

const A_WHILE: Duration = Duration::from_millis(100);

struct Desk {
    app: App,
    started: Arc<AtomicUsize>,
    quits: watch::Sender<bool>,
}

async fn desk() -> Desk {
    let app = app_with(&rows(), false, || {}).await;
    let (started, quits) = (Arc::<AtomicUsize>::default(), watch::Sender::default());
    let starts = started.clone();
    let resident = Resident {
        quits: quits.clone(),
        start: Box::new(move || {
            starts.fetch_add(1, Ordering::Relaxed);
        }),
    };
    assert!(app.engine.resident.set(resident).is_ok());
    Desk {
        app,
        started,
        quits,
    }
}

impl Desk {
    fn started(&self) -> usize {
        self.started.load(Ordering::Relaxed)
    }

    async fn turn(&self, shown: bool) {
        let shown = json!({"shown": shown});
        self.app.call("ui.shown", shown).await.unwrap();
    }

    async fn keep(&self) -> bool {
        let page = json!({"page": "tools"});
        self.app.call("ui.keep", page).await.is_ok()
    }

    async fn take(&self) -> Json {
        self.app.answer("ui.take", json!({})).await.unwrap()
    }
}

#[tokio::test]
async fn an_app_whose_window_was_asked_for_is_not_let_go() {
    let desk = desk().await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    desk.turn(false).await;
    desk.app.engine.tell_app(Asked::ShowWindow);
    assert_eq!(asked(&mut requests).await, "show_window");
    assert!(!desk.keep().await);
    desk.turn(true).await;
    desk.turn(false).await;
    desk.app.call("ui.open", json!({})).await.unwrap();
    assert!(!desk.keep().await, "another start will show its window");
    desk.turn(true).await;
    desk.turn(false).await;
    assert!(desk.keep().await);
    assert_eq!(desk.started(), 0);
}

#[tokio::test]
async fn what_is_asked_of_an_app_that_leaves_is_for_the_next() {
    let desk = desk().await;
    let (_, requests) = desk.app.engine.open("ui.watch").unwrap();
    assert_eq!(desk.take().await["first"], true);
    assert!(desk.keep().await);
    desk.app.engine.tell_app(Asked::ShowProxies);
    assert_eq!(desk.started(), 0, "it is still there");
    drop(requests);
    assert_eq!(desk.started(), 1);
    let left = json!({
        "page": {"page": "tools"},
        "asked": {"do": "show_proxies"},
        "untold": null,
        "first": false,
    });
    assert_eq!(desk.take().await, left);
    assert_eq!(desk.take().await["page"], Json::Null);

    desk.app.engine.tell_app(Asked::Picked);
    assert_eq!(desk.started(), 1, "it shows nothing");
    desk.app.engine.tell_app(Asked::ToggleWindow);
    assert_eq!(desk.started(), 2);
}

#[tokio::test]
async fn an_app_that_stays_after_all_does_what_was_asked_meanwhile() {
    let desk = desk().await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    assert!(desk.keep().await);
    desk.app.engine.tell_app(Asked::ShowProxies);
    desk.app.call("ui.stay", json!({})).await.unwrap();
    assert_eq!(asked(&mut requests).await, "show_proxies");
    assert_eq!(desk.take().await["page"], Json::Null);
    drop(requests);
    assert_eq!(desk.started(), 0);
}

#[tokio::test]
async fn an_app_that_shows_its_window_is_not_leaving() {
    let desk = desk().await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    assert!(desk.keep().await);
    desk.turn(true).await;
    desk.app.engine.tell_app(Asked::ShowProxies);
    assert_eq!(asked(&mut requests).await, "show_proxies");
    assert_eq!(desk.take().await["page"], Json::Null);
}

#[tokio::test]
async fn another_start_waits_until_the_app_that_leaves_is_gone() {
    let desk = desk().await;
    let (_, requests) = desk.app.engine.open("ui.watch").unwrap();
    assert!(desk.keep().await);
    let mut opened = std::pin::pin!(desk.app.call("ui.open", json!({})));
    assert!(timeout(A_WHILE, &mut opened).await.is_err());
    drop(requests);
    opened.await.unwrap();
    assert_eq!(desk.take().await["page"], json!({"page": "tools"}));
    assert_eq!(desk.started(), 0, "that start is the app now");
}

#[tokio::test]
async fn one_that_asks_to_come_back_is_started_once_it_ended() {
    let desk = desk().await;
    let (_, requests) = desk.app.engine.open("ui.watch").unwrap();
    desk.app.call("ui.again", json!({})).await.unwrap();
    let (_, later) = desk.app.engine.open("ui.watch").unwrap();
    assert_eq!(desk.started(), 0);
    drop((requests, later));
    assert_eq!(desk.started(), 1);
}

#[tokio::test]
async fn an_exit_waits_for_the_app_and_needs_none() {
    let desk = desk().await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    let exits = async {
        desk.app.engine.end_with_app().await;
        assert!(*desk.quits.borrow());
    };
    let app = async {
        assert_eq!(asked(&mut requests).await, "exit");
        sleep(A_WHILE).await;
        assert!(!desk.quits.send_replace(true), "its settings come first");
    };
    tokio::join!(exits, app);
    drop(requests);

    desk.quits.send_replace(false);
    timeout(A_WHILE, desk.app.engine.end_with_app())
        .await
        .unwrap();
    assert!(*desk.quits.borrow());
    desk.app.engine.tell_app(Asked::ShowWindow);
    assert_eq!(desk.started(), 0, "it is about to end");
}

#[tokio::test]
async fn what_goes_wrong_is_notified_in_the_language_of_the_app() {
    let desk = desk().await;
    let system = Arc::<Fake>::default();
    let engine = desk.app.engine.clone();
    engine.spawn(notices::follow(engine.clone(), system.clone()));
    sleep(A_WHILE).await;
    let language = json!({"language": "zh-Hans-CN"});
    desk.app.call("ui.language", language).await.unwrap();
    let shown = desk.app.engine.core.run().shown().clone();
    shown.notice(NoticeKind::ApplyFailed, json!({"message": "no such proxy"}));
    until(|| !lock(&system.notified).is_empty()).await;
    let notified = lock(&system.notified).clone();
    assert_eq!(notified, ["配置未能应用\nno such proxy"]);
}

#[tokio::test]
async fn what_goes_wrong_with_no_window_shown_is_notified_or_kept_to_be_told() {
    for can_notify in [true, false] {
        let desk = desk().await;
        let system = Arc::new(match can_notify {
            true => Fake::default(),
            false => Fake::without_notifications(),
        });
        let engine = desk.app.engine.clone();
        engine.spawn(notices::follow(engine.clone(), system.clone()));
        sleep(A_WHILE).await;
        let (_, requests) = desk.app.engine.open("ui.watch").unwrap();
        desk.turn(true).await;
        let shown = desk.app.engine.core.run().shown().clone();
        shown.notice(NoticeKind::UpdateFailed, json!({"message": "seen"}));
        sleep(A_WHILE).await;
        desk.turn(false).await;
        drop(requests);
        shown.notice(NoticeKind::UpdateFailed, json!({"message": "unseen"}));
        if can_notify {
            until(|| !lock(&system.notified).is_empty()).await;
            let notified = lock(&system.notified).clone();
            assert!(
                notified.len() == 1 && notified[0].ends_with("\nunseen"),
                "{notified:?}"
            );
        }
        sleep(A_WHILE).await;
        let untold = desk.take().await["untold"].clone();
        assert_eq!(untold.is_null(), can_notify, "{untold}");
    }
}

#[tokio::test]
async fn a_lost_core_is_notified_of_unless_the_window_is_in_front() {
    let desk = desk().await;
    let system = Arc::<Fake>::default();
    let engine = desk.app.engine.clone();
    engine.spawn(notices::follow(engine.clone(), system.clone()));
    sleep(A_WHILE).await;
    let (_, _requests) = desk.app.engine.open("ui.watch").unwrap();
    desk.turn(true).await;
    let shown = desk.app.engine.core.run().shown().clone();
    for focused in [true, false] {
        let focused = json!({"focused": focused});
        desk.app.call("ui.focused", focused).await.unwrap();
        shown.notice(
            NoticeKind::CoreLost,
            json!({"code": "unexpected_disconnect"}),
        );
        sleep(A_WHILE).await;
    }
    assert_eq!(lock(&system.notified).len(), 1);
}

use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use serde_json::json;
use tokio::sync::watch;
use tokio::time::sleep;

use super::control::app_with;
use super::sources::rows;
use crate::desktop::tests::Fake;
use crate::desktop::LoginItem;
use crate::engine::autostart::follow;
use crate::run::tests::core::until;

const SETTLED: Duration = Duration::from_millis(900);

#[tokio::test]
async fn the_login_item_is_written_when_it_differs_and_never_on_the_way_out() {
    let app = app_with(&rows(), true, || {}).await;
    let system = Arc::<Fake>::default();
    let starts = || (*lock(&system.login_item), *lock(&system.registered));
    app.edit("/appSettingProps/autoLaunch", json!(false)).await;
    let engine = &app.engine;
    let shows = watch::Sender::new(None);
    engine.spawn(follow(engine.clone(), system.clone(), shows));
    sleep(SETTLED).await;
    assert_eq!(
        starts(),
        (LoginItem::Absent, 0),
        "it is as the setting has it"
    );
    app.edit("/appSettingProps/autoLaunch", json!(true)).await;
    until(|| starts() == (LoginItem::On, 1)).await;
    engine.leave(|| ());
    app.edit("/appSettingProps/autoLaunch", json!(false)).await;
    sleep(SETTLED).await;
    assert_eq!(starts(), (LoginItem::On, 1));
}

#[tokio::test]
async fn one_turned_off_in_the_system_stays_off_until_the_app_turns_it_on() {
    let app = app_with(&rows(), true, || {}).await;
    let system = Arc::<Fake>::default();
    *lock(&system.login_item) = LoginItem::Off;
    app.edit("/appSettingProps/autoLaunch", json!(true)).await;
    let shows = watch::Sender::new(None);
    let shown = shows.subscribe();
    let engine = &app.engine;
    engine.spawn(follow(engine.clone(), system.clone(), shows));
    until(|| *shown.borrow() == Some(false)).await;
    assert_eq!(*lock(&system.registered), 0);
    let enabled = json!({"enabled": true});
    app.call("autostart.set", enabled).await.unwrap();
    until(|| *shown.borrow() == Some(true)).await;
    assert_eq!(*lock(&system.login_item), LoginItem::On);
}

#[tokio::test]
async fn one_that_is_not_there_at_the_start_is_not_made() {
    for (item, wanted, then, written) in [
        (LoginItem::Absent, true, LoginItem::Absent, 0),
        (LoginItem::On, false, LoginItem::Absent, 1),
        (LoginItem::Stale, true, LoginItem::On, 0),
    ] {
        let app = app_with(&rows(), true, || {}).await;
        let system = Arc::<Fake>::default();
        *lock(&system.login_item) = item;
        let edit = |on: bool| app.edit("/appSettingProps/autoLaunch", json!(on));
        edit(wanted).await;
        let shows = watch::Sender::new(None);
        let shown = shows.subscribe();
        let engine = &app.engine;
        engine.spawn(follow(engine.clone(), system.clone(), shows));
        until(|| *shown.borrow() == Some(then == LoginItem::On)).await;
        assert_eq!(*lock(&system.login_item), then, "{item:?}");
        assert_eq!(*lock(&system.registered), written, "{item:?}");
    }
}

#[tokio::test]
async fn one_removed_meanwhile_is_shown_so_to_the_next_app() {
    let app = app_with(&rows(), true, || {}).await;
    let system = Arc::<Fake>::default();
    *lock(&system.login_item) = LoginItem::On;
    app.edit("/appSettingProps/autoLaunch", json!(true)).await;
    let shows = watch::Sender::new(None);
    let shown = shows.subscribe();
    let engine = &app.engine;
    engine.spawn(follow(engine.clone(), system.clone(), shows));
    until(|| *shown.borrow() == Some(true)).await;
    *lock(&system.login_item) = LoginItem::Absent;
    engine.app_came.notify_one();
    until(|| *shown.borrow() == Some(false)).await;
    assert_eq!(*lock(&system.registered), 0);
}

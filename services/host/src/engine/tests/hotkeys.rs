use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use concord_message::Encoded;
use futures_util::stream::BoxStream;
use futures_util::StreamExt;
use serde_json::{json, Value as Json};
use tokio::sync::watch;
use tokio::time::{sleep, timeout};

use super::control::{app_with, App};
use super::sources::rows;
use crate::desktop::hotkey::HotKeyFailure;
use crate::desktop::tests::Fake;
use crate::engine::actions::Action;
use crate::engine::hotkeys::follow;
use crate::run::tests::core::{until, Answer};

const SOON: Duration = Duration::from_secs(5);

pub(super) async fn asked(requests: &mut BoxStream<'static, Encoded>) -> Json {
    let request = timeout(SOON, requests.next()).await.expect("in time");
    let Some(Encoded::Event { data, .. }) = request else {
        panic!("the stream is over");
    };
    let mut request: Json = serde_json::from_slice(&data).unwrap();
    request["do"].take()
}

const ACTIONS: [Action; 12] = [
    Action::Exit,
    Action::CopyEnv,
    Action::UpdateProfiles,
    Action::DelayTest,
    Action::DirectMode,
    Action::GlobalMode,
    Action::RuleMode,
    Action::Tun,
    Action::Proxy,
    Action::Mode,
    Action::View,
    Action::Start,
];

/// With a hotkey for every action.
async fn desk(system: Fake) -> (App, Arc<Fake>) {
    let app = app_with(&rows(), true, || {}).await;
    let bound = ACTIONS.iter().enumerate().map(|(number, action)| {
        json!({"action": action, "key": 0x0007_0004 + number, "modifiers": ["control"]})
    });
    let bound = bound.collect::<Vec<_>>();
    app.edit("/hotKeyActions", bound.into()).await;
    let (engine, system) = (&app.engine, Arc::new(system));
    let (refuses, _) = watch::channel(Default::default());
    engine.spawn(follow(engine.clone(), system.clone(), refuses));
    until(|| lock(&system.bound).len() == ACTIONS.len()).await;
    (app, system)
}

#[tokio::test]
async fn a_hotkey_does_what_it_is_for_without_the_app() {
    let (app, system) = desk(Fake::default()).await;
    let press = |action: Action| system.press(action as u32);
    let mode = "/patchClashConfig/mode";
    for (action, now) in [
        (Action::Mode, "global"),
        (Action::Mode, "direct"),
        (Action::Mode, "rule"),
        (Action::DirectMode, "direct"),
        (Action::GlobalMode, "global"),
        (Action::RuleMode, "rule"),
    ] {
        press(action);
        until(|| app.setting(mode) == now).await;
    }
    for (action, path) in [
        (Action::Tun, "/patchClashConfig/tun/enable"),
        (Action::Proxy, "/networkProps/systemProxy"),
    ] {
        let before = app.setting(path) == true;
        press(action);
        until(|| app.setting(path) == !before).await;
    }
    press(Action::CopyEnv);
    until(|| lock(&system.copied).ends_with("all_proxy=\"http://127.0.0.1:7890\"")).await;
    for runs in [true, false] {
        press(Action::Start);
        until(|| app.status().running == runs).await;
    }
    app.core.serve("proxies: []\n");
    press(Action::UpdateProfiles);
    app.seen_to("web.get").await;
}

#[tokio::test]
async fn the_window_is_asked_of_an_app_that_is_there_and_never_later() {
    let (app, system) = desk(Fake::default()).await;
    system.press(Action::Exit as u32);
    sleep(Duration::from_millis(50)).await;
    let (_, mut requests) = app.engine.open("ui.watch").unwrap();
    system.press(Action::View as u32);
    assert_eq!(asked(&mut requests).await, "toggle_window");
    drop(requests);
    system.press(Action::Exit as u32);
    sleep(Duration::from_millis(50)).await;
    let (_, mut requests) = app.engine.open("ui.watch").unwrap();
    system.press(Action::View as u32);
    assert_eq!(asked(&mut requests).await, "toggle_window");
}

#[tokio::test]
async fn no_hotkey_acts_while_one_is_recorded_or_the_app_exits() {
    let (app, system) = desk(Fake::default()).await;
    let recording = app.engine.open("hotkeys.recording").unwrap();
    until(|| lock(&system.bound).is_empty()).await;
    drop(recording);
    until(|| lock(&system.bound).len() == ACTIONS.len()).await;
    app.engine.leave(|| ());
    system.press(Action::DirectMode as u32);
    sleep(Duration::from_millis(100)).await;
    assert_eq!(app.setting("/patchClashConfig/mode"), "rule");
}

#[tokio::test]
async fn the_app_is_told_which_hotkeys_the_system_refused() {
    let id = Action::View as u32;
    let reason = "taken".to_owned();
    let system = Fake::default();
    lock(&system.unbindable).push(HotKeyFailure { id, reason });
    let (app, _system) = desk(system).await;
    let refused = || {
        let (published, _) = app.base.app.topics.watch();
        let mut published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"]["hotkeys"].take()
    };
    until(|| refused() == json!({"view": "taken"})).await;
}

#[tokio::test]
async fn a_delay_test_reaches_each_node_of_the_shown_groups_once() {
    let (app, system) = desk(Fake::default()).await;
    let group = |name: &str, kind: &str, now: &str, all: Json, url: &str| {
        json!({
            "name": name, "type": kind, "now": now, "all": all, "testUrl": url,
            "hidden": name == "Hidden", "icon": "", "emptyFallback": "",
        })
    };
    let node = |name: &str| json!({"name": name, "type": "ss"});
    let listed = json!({
        "order": ["Proxy", "Auto", "Hidden"],
        "groups": [
            group("Proxy", "Selector", "Auto", json!(["Auto", "One"]), ""),
            group("Auto", "URLTest", "Two", json!(["Two", "One"]), "own"),
            group("Hidden", "Selector", "Three", json!(["Three"]), ""),
        ],
        "nodes": [node("One"), node("Two"), node("Three")],
    });
    app.edit("/patchClashConfig/test-url", json!("usual")).await;
    app.core.next("proxy.groups", Answer::Result(listed));
    system.press(Action::DelayTest as u32);
    until(|| app.core.count("delay.test") == 3).await;
    sleep(Duration::from_millis(50)).await;
    let seen = app.core.seen().into_iter().filter_map(|call| {
        let asked: Json = serde_json::from_str(call.strip_prefix("delay.test ")?).unwrap();
        Some(format!("{} {}", asked["url"], asked["proxy"]))
    });
    let mut seen = seen.collect::<Vec<_>>();
    seen.sort();
    assert_eq!(
        seen,
        [r#""own" "One""#, r#""own" "Two""#, r#""usual" "One""#]
    );
}

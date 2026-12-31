use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use serde_json::json;
use tokio::sync::watch;
use tokio::time::sleep;

use super::control::{app_with, App};
use super::hotkeys::asked;
use super::sources::rows;
use crate::desktop::tests::Fake;
use crate::desktop::tray::{TrayItem, TrayStatus};
use crate::engine::tray::start;
use crate::run::tests::core::until;

struct Desk {
    app: App,
    system: Arc<Fake>,
}

async fn desk(developer_build: bool) -> Desk {
    let app = app_with(&rows(), developer_build, || {}).await;
    app.edit("/patchClashConfig/tun/enable", json!(false)).await;
    let desk = Desk {
        app,
        system: Arc::default(),
    };
    desk.show().await;
    desk
}

fn find(items: &[TrayItem], label: &str) -> Option<TrayItem> {
    let mut all = items
        .iter()
        .flat_map(|item| [item].into_iter().chain(&item.items));
    all.find(|item| item.label == label).cloned()
}

impl Desk {
    async fn show(&self) {
        let (_, refused) = watch::channel(Default::default());
        let (_, at_login) = watch::channel(None);
        let system = self.system.clone();
        start(&self.app.engine, system, "id".into(), refused, at_login);
        until(|| lock(&self.system.tray).is_some()).await;
    }

    fn item(&self, label: &str) -> Option<TrayItem> {
        find(&lock(&self.system.tray).as_ref()?.menu, label)
    }

    fn status(&self) -> Option<TrayStatus> {
        Some(lock(&self.system.tray).as_ref()?.image.status)
    }

    async fn choose(&self, label: &str) {
        until(|| self.item(label).is_some()).await;
        self.system.click(self.item(label).unwrap().id);
    }
}

#[tokio::test]
async fn the_tray_shows_the_run_and_speaks_the_language_of_the_app() {
    let desk = desk(false).await;
    assert_eq!(desk.status(), Some(TrayStatus::Stopped));
    assert!(desk.item("Start").is_some() && desk.item("TUN").is_none());
    let observed = json!({"startedAt": 7});
    desk.app.call("run.observed", observed).await.unwrap();
    until(|| desk.status() == Some(TrayStatus::Running)).await;
    assert!(desk.item("Stop").is_some() && !desk.item("TUN").unwrap().checked);
    desk.app
        .edit("/patchClashConfig/tun/enable", json!(true))
        .await;
    until(|| desk.status() == Some(TrayStatus::Tun)).await;
    assert!(desk.item("TUN").unwrap().checked);

    let system = json!({"language": "zh-Hans-CN"});
    desk.app.call("ui.language", system).await.unwrap();
    until(|| desk.item("停止").is_some()).await;
    desk.app.edit("/appSettingProps/locale", json!("ja")).await;
    until(|| desk.item("終了").is_some()).await;
}

#[tokio::test]
async fn an_item_does_what_it_says() {
    let desk = desk(true).await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    assert_eq!(desk.status(), Some(TrayStatus::Developer));
    desk.choose("Global").await;
    until(|| desk.item("Global").is_some_and(|item| item.checked)).await;
    assert_eq!(desk.app.setting("/patchClashConfig/mode"), "global");
    let of_the_open_menu = desk.item("Auto launch").unwrap();
    desk.choose("Start").await;
    until(|| desk.app.status().running && desk.item("TUN").is_some()).await;
    desk.system.click(of_the_open_menu.id);
    until(|| desk.item("Auto launch").is_some_and(|item| item.checked)).await;
    desk.choose("Show").await;
    assert_eq!(asked(&mut requests).await, "show_window");
    desk.choose("Exit").await;
    assert_eq!(asked(&mut requests).await, "exit");
    assert_eq!(*lock(&desk.system.yielded), 2);
}

#[tokio::test]
async fn a_paused_run_is_told_and_goes_on_from_the_menu() {
    let desk = desk(false).await;
    for (path, value) in [("enable", json!(true)), ("wifi", json!("pause"))] {
        desk.app.edit(&format!("/onDemand/{path}"), value).await;
    }
    let network = |network| desk.app.call("run.network", network);
    network(json!({"kind": "wifi"})).await.unwrap();
    desk.app.call("run.start", json!({})).await.unwrap();
    until(|| desk.item("Paused on Other Wi-Fi").is_some()).await;
    assert!(
        desk.item("Keep running").is_none(),
        "leaving it cannot be told"
    );
    network(json!({"kind": "wifi", "ssid": "home"}))
        .await
        .unwrap();
    until(|| desk.item("Paused on home").is_some()).await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    desk.choose("Paused on home").await;
    assert_eq!(asked(&mut requests).await, "show_window");
    desk.choose("Keep running").await;
    until(|| desk.item("Paused on home").is_none()).await;
    assert!(desk.item("Keep running").is_none() && desk.app.status().resumed);
}

#[tokio::test]
async fn nothing_brings_the_tray_back_once_the_app_exits() {
    let desk = desk(true).await;
    let last = desk.item("Direct").unwrap();
    desk.app.engine.leave(|| ());
    // macOS forgets the place of an item that is removed.
    let stays = cfg!(target_os = "macos");
    until(|| lock(&desk.system.tray).is_some() == stays).await;
    desk.system.click(last.id);
    sleep(Duration::from_millis(100)).await;
    assert_eq!(desk.app.setting("/patchClashConfig/mode"), "rule");
    desk.app
        .edit("/patchClashConfig/mode", json!("global"))
        .await;
    sleep(Duration::from_millis(100)).await;
    assert_eq!(lock(&desk.system.tray).is_some(), stays);
    assert!(!desk.item("Global").is_some_and(|item| item.checked));
}

#[cfg(target_os = "macos")]
#[tokio::test]
async fn a_node_picked_in_the_menu_is_the_one_used() {
    use crate::run::tests::core::Answer;

    let app = app_with(&rows(), true, || {}).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    let group = json!({
        "name": "Proxy", "type": "Selector", "now": "One", "all": ["One", "Two"],
        "testUrl": "", "hidden": false, "icon": "", "emptyFallback": "",
    });
    let nodes = json!([{"name": "One", "type": "ss"}, {"name": "Two", "type": "ss"}]);
    let listed = json!({"order": ["Proxy"], "groups": [group], "nodes": nodes});
    let listed = json!({"sub": 900, "snapshot": listed});
    app.core.next("proxy.watch", Answer::Result(listed));
    let desk = Desk {
        app,
        system: Arc::default(),
    };
    desk.show().await;
    let (_, mut requests) = desk.app.engine.open("ui.watch").unwrap();
    until(|| desk.item("One").is_some_and(|item| item.checked)).await;
    desk.choose("Two").await;
    assert_eq!(asked(&mut requests).await, "picked");
    assert_eq!(desk.app.picks().await, json!({"Proxy": "Two"}));
    let seen = desk.seen_select().await;
    assert!(seen.contains(r#""proxy":"Two""#), "{seen}");
    until(|| desk.item("Two").is_some_and(|item| item.checked)).await;
}

#[cfg(target_os = "macos")]
impl Desk {
    async fn seen_select(&self) -> String {
        let seen = self.app.seen_to("proxy.select").await;
        super::control::call_in(&seen, "proxy.select").to_owned()
    }
}

#[cfg(target_os = "macos")]
#[tokio::test]
async fn the_speeds_are_read_only_while_someone_can_see_them() {
    use crate::run::tests::core::Answer;

    let desk = desk(false).await;
    let (app, system) = (&desk.app, &desk.system);
    let speeds = |up: i64| {
        let traffic = json!({"up": up, "down": 2048, "totalUp": 0, "totalDown": 0});
        let opened = json!({"sub": 900 + up, "snapshot": traffic});
        app.core.next("traffic.watch", Answer::Result(opened));
    };
    let last = || lock(&system.titles).last().cloned().unwrap_or_default();
    app.edit("/appSettingProps/showTrayTitle", json!(true))
        .await;
    until(|| last() == "0 B/s\n0 B/s").await;
    assert_eq!(app.core.count("traffic.watch"), 0, "nothing runs");
    speeds(1);
    let observed = json!({"startedAt": 7});
    app.call("run.observed", observed).await.unwrap();
    until(|| last() == "1 B/s\n2 KB/s").await;
    system.light(false);
    until(|| app.core.count("$/cancel") > 0).await;
    speeds(3);
    sleep(Duration::from_millis(100)).await;
    assert_eq!(last(), "1 B/s\n2 KB/s");
    system.light(true);
    until(|| last() == "3 B/s\n2 KB/s").await;
    app.edit("/appSettingProps/showTrayTitle", json!(false))
        .await;
    until(|| last().is_empty()).await;
}

use std::fs;
use std::sync::Arc;

use serde_json::{json, Value as Json};

use super::control::app_with;
use super::host::device;
use crate::files::{module_entry, resolve};
use crate::host::Host;
use crate::run::tests::core::attach;
use crate::tests::commands::fill;
use crate::tests::fetch::profile;
use crate::tests::host::App;
use crate::tests::{at, deep};
use crate::{Own, SettingsStore};

async fn shown(host: &Arc<Host>) -> Json {
    let mut app = App::greeted(host).await;
    let mut watched = app.result("state.watch", json!({"credit": 1})).await;
    watched["snapshot"]["topics"]["vpn_options"].take()
}

async fn asked(app: &mut App) -> Json {
    app.result("run.compose", json!({})).await["result"]["options"].take()
}

fn enabled_module() -> Json {
    json!({"mitm_modules": [{
        "id": 7, "name": "7", "enabled": 1, "accepted": 1, "scripts": 0, "asks_consent": 0,
        "last_update_time": 1, "arguments": {}, "resources": {},
    }]})
}

#[tokio::test]
async fn a_start_has_the_last_edit_and_the_topic_what_it_was_answered() {
    let home = tempfile::tempdir().unwrap();
    fill(home.path(), &enabled_module());
    let module = resolve(home.path(), &module_entry(7));
    fs::create_dir_all(module.parent().unwrap()).unwrap();
    fs::write(&module, "[General]\ntun-included-routes = 10.0.0.0/8\n").unwrap();
    let store = SettingsStore::from(Own::File(home.path().join("settings.json")));
    let opened = Host::start(&at(home.path()), "1", store, Box::new(|_| ()), None);
    let (host, port) = opened.unwrap();
    let mut here = host.serve_core(device("android"), port, |_| ());
    let _serving = attach(&mut here.port, &Arc::default()).await;
    let mut app = App::greeted(&host).await;
    let edit = json!({"set": {
        "/patchClashConfig/mitm/enable": true,
        "/patchClashConfig/tun/route-address": ["192.168.0.0/16"],
        "/networkProps/bypassPrivateRoute": false,
        "/vpnProps/ipv6": true,
    }});
    app.result("settings.edit", edit).await;
    let routes = json!(["10.0.0.0/8", "192.168.0.0/16", "::/0"]);
    assert_eq!(asked(&mut app).await["tunnel"]["routes"], routes);

    for mtu in [1400, 1500] {
        let edit = json!({"set": {"/patchClashConfig/tun/mtu": mtu}});
        app.result("settings.edit", edit).await;
        let options = asked(&mut app).await;
        assert_eq!(options["tunnel"]["mtu"], mtu);
        assert_eq!(options["tunnel"]["routes"], routes);
    }

    fs::remove_file(&module).unwrap();
    let options = asked(&mut app).await;
    assert_eq!(
        options["tunnel"]["routes"],
        json!(["192.168.0.0/16", "::/0"])
    );
    assert_eq!(shown(&host).await, options);
}

#[tokio::test]
async fn a_start_right_after_another_profile_is_picked_has_its_fake_addresses() {
    let mut profiles = [profile(""), profile("")];
    profiles[1]["id"] = 2.into();
    let app = app_with(&json!({"profiles": profiles}), true, || {}).await;
    app.edit("/networkProps/bypassPrivateRoute", true.into())
        .await;
    app.edit("/vpnProps/ipv6", true.into()).await;
    for (id, range, other) in [(1, "fc00::/8", "fd00::/8"), (2, "fd00::/8", "fc00::/8")] {
        let dns = json!({
            "enable": true, "ipv6": true, "enhanced-mode": "fake-ip",
            "fake-ip-range": "198.18.0.1/16", "fake-ip-range6": range,
            "nameserver": ["192.0.2.1"],
        });
        app.write_profile(id, &json!({"dns": dns}).to_string());
        app.edit("/currentProfileId", id.into()).await;
        let made = app.answer("run.compose", json!({})).await.unwrap();
        let routes = made["options"]["tunnel"]["routes"].as_array().unwrap();
        assert!(routes.contains(&range.into()), "{routes:?}");
        assert!(!routes.contains(&other.into()), "{routes:?}");
    }
}

#[tokio::test]
async fn the_options_of_a_deep_module_are_made_on_a_stack_that_holds_it() {
    let app = app_with(&enabled_module(), true, || {}).await;
    let module = resolve(app.base.app.home.path(), &module_entry(7));
    fs::create_dir_all(module.parent().unwrap()).unwrap();
    fs::write(&module, format!("{}http: {{}}\n", deep(1, 240))).unwrap();
    app.edit("/patchClashConfig/mitm/enable", true.into()).await;
    let made = app.answer("run.compose", json!({})).await.unwrap();
    assert!(made["options"]["tunnel"]["routes"].is_array(), "{made}");
}

#[tokio::test]
async fn the_rules_are_told_before_the_options_are() {
    let home = tempfile::tempdir().unwrap();
    let config = json!({"onDemand": {"enable": true}}).to_string();
    let saved = json!({"flutter.config": config, "flutter.version": 1}).to_string();
    fs::write(home.path().join("settings.json"), saved).unwrap();
    let store = SettingsStore::from(Own::File(home.path().join("settings.json")));
    let opened = Host::start(&at(home.path()), "1", store, Box::new(|_| ()), None);
    let (host, port) = opened.unwrap();
    let mut here = host.serve_core(device("ohos"), port, |_| ());
    let _serving = attach(&mut here.port, &Arc::default()).await;
    let mut app = App::greeted(&host).await;
    asked(&mut app).await;
    let mut watched = app.result("state.watch", json!({"credit": 1})).await;
    let topics = watched["snapshot"]["topics"].take();
    assert!(topics["vpn_options"].is_object(), "{topics}");
    assert!(
        topics["on_demand"]["rules"].is_array(),
        "nothing has begun a run: {topics}"
    );
}

use std::sync::Arc;

use concord_common::sync::lock;
use serde_json::json;

use super::control::app_with;
use super::sources::rows;
use crate::desktop::network::{Egress, NetworkState};
use crate::desktop::tests::Fake;
use crate::engine::network::follow;
use crate::on_demand::{Kind, Network, WifiSsidPermission};
use crate::run::tests::core::until;
use crate::tests::golden;

#[tokio::test]
async fn a_run_pauses_in_a_wifi_once_its_name_may_be_read() {
    let app = app_with(&rows(), false, || {}).await;
    let networks = json!([{"ssid": "Home", "action": "pause"}]);
    let paused = json!({"enable": true, "networks": networks});
    app.edit("/onDemand", paused).await;
    let system = Arc::<Fake>::default();
    app.engine.spawn(follow(app.engine.clone(), system.clone()));
    until(|| system.is_watched()).await;
    app.call("run.start", json!({})).await.unwrap();
    system.join(NetworkState {
        wifi: true,
        vpn: false,
        egress: Some(Egress {
            kind: Kind::Wifi,
            interface: None,
        }),
        uplink: None,
        service: None,
    });
    let wifi = |ssid: Option<&str>| {
        Some(Network {
            kind: Kind::Wifi,
            ssid: ssid.map(str::to_owned),
        })
    };
    until(|| app.status().network == wifi(None)).await;
    assert!(app.status().running && !app.status().suspended);

    *lock(&system.ssid) = Some("Home".into());
    app.call("run.wifi_permission", json!({})).await.unwrap();
    until(|| app.status().network == wifi(Some("Home"))).await;
    until(|| app.status().suspended).await;
}

/// `test/host/wifi_permission_test.dart` reads the same sample.
#[test]
fn a_permission_is_told_as_the_app_reads_it() {
    let all = [
        WifiSsidPermission::Granted,
        WifiSsidPermission::Denied,
        WifiSsidPermission::PermanentlyDenied,
    ];
    assert_eq!(json!(all), golden("wire/wifi_permissions"));
}

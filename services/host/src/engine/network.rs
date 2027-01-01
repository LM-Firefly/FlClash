use std::mem;
use std::sync::Arc;

use futures_util::future::{BoxFuture, FutureExt};
use tokio::sync::mpsc;

use super::control::Engine;
use super::default_network::Told;
use crate::desktop::network::{Egress, NetworkState};
use crate::desktop::Platform;
use crate::on_demand::{Kind, Network};
use crate::settings::Settings;

type Reading = BoxFuture<'static, Result<Option<String>, String>>;

pub(super) async fn follow<P: Platform>(engine: Arc<Engine>, platform: Arc<P>) {
    let (heard, mut reports) = mpsc::unbounded_channel::<NetworkState>();
    platform.watch_network(move |state| drop(heard.send(state)));
    let mut settings = engine.sources.settings.subscribe();
    let mut is_on = is_on_demand(settings.borrow_and_update().as_ref());
    let mut below: Option<Option<Egress>> = None;
    let mut reading: Option<Reading> = None;
    loop {
        let is_stale = tokio::select! {
            Some(NetworkState { wifi, vpn, egress, uplink, service }) = reports.recv() => {
                below = Some(egress);
                engine.core.run().uplink(uplink);
                engine.core.proxy_service(service);
                engine.default_network(Told { wifi, vpn });
                true
            }
            Ok(()) = settings.changed() => {
                let now = is_on_demand(settings.borrow_and_update().as_ref());
                mem::replace(&mut is_on, now) != now
            }
            () = engine.wifi_permission.notified() => true,
            read = read(&mut reading) => {
                reading = None;
                match &read {
                    Ok(ssid) => {
                        let name = ssid.as_deref().unwrap_or("unknown");
                        (engine.sources.log)(&format!("Wi-Fi SSID: {name}"));
                    }
                    Err(error) => {
                        (engine.sources.log)(&format!("the Wi-Fi SSID cannot be read: {error}"));
                    }
                }
                let ssid = read.unwrap_or_default();
                let network = Network { kind: Kind::Wifi, ssid };
                engine.core.run().listening().network(Some(network));
                false
            }
        };
        if !is_stale {
            continue;
        }
        let Some(below) = &below else {
            continue;
        };
        let wifi = below.as_ref().filter(|below| below.kind == Kind::Wifi);
        // It takes a permission, and nothing needs it until the run is on demand.
        reading = match wifi {
            Some(wifi) if is_on && !engine.sources.host.developer_build => {
                let (platform, interface) = (platform.clone(), wifi.interface.clone());
                Some(async move { platform.ssid(interface).await }.boxed())
            }
            _ => {
                let network = below.as_ref().map(|below| Network {
                    kind: below.kind,
                    ssid: None,
                });
                engine.core.run().listening().network(network);
                None
            }
        };
    }
}

fn is_on_demand(shown: Option<&(Settings, String)>) -> bool {
    shown.is_some_and(|(settings, _)| settings.on_demand().enable)
}

async fn read(reading: &mut Option<Reading>) -> Result<Option<String>, String> {
    match reading {
        Some(reading) => reading.await,
        None => std::future::pending().await,
    }
}

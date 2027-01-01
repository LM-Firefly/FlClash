//! Whether the run goes on in the network below any VPN.

use serde::{Deserialize, Serialize};
pub(crate) use tunnel::rules::{Action, Kind, Network, Pausing, Rule};

/// To read the name of the Wi-Fi.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
#[cfg_attr(
    not(desktop),
    expect(dead_code, reason = "elsewhere the app asks for it itself")
)]
pub enum WifiSsidPermission {
    Granted,
    Denied,
    PermanentlyDenied,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub(crate) struct Named {
    pub ssid: String,
    pub action: Action,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Deserialize)]
pub(crate) struct OnDemand {
    pub enable: bool,
    pub networks: Vec<Named>,
    pub wifi: Action,
    pub cellular: Action,
    pub ethernet: Action,
}

/// The first that holds decides. Nothing else orders them: a system or an
/// extension that judges by itself is given these.
pub(crate) fn ordered(settings: &OnDemand, resumed: Option<&Network>) -> Option<Vec<Rule>> {
    if !settings.enable {
        return None;
    }
    let rule = |kind, ssid, action| Rule { kind, ssid, action };
    let resumed = resumed.cloned().into_iter();
    let resumed = resumed.map(|at| rule(Some(at.kind), at.ssid, Action::Run));
    let named = settings.networks.iter();
    let named = named.map(|named| rule(Some(Kind::Wifi), Some(named.ssid.clone()), named.action));
    let rest = [
        rule(Some(Kind::Wifi), None, settings.wifi),
        rule(Some(Kind::Cellular), None, settings.cellular),
        rule(Some(Kind::Ethernet), None, settings.ethernet),
        rule(None, None, Action::Run),
    ];
    Some(resumed.chain(named).chain(rest).collect())
}

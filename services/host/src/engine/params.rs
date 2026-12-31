//! What the Core is told beside a profile.

use concord_proto::types::{
    ApplySource, ConfigApplyParams, ConfigPatchParams, ControllerCorsPatch, HostSettings,
    LegacySetup, Options, PlatformInput, ReplaySource, TailscaleInbound, TunPatch,
};
use serde::de::DeserializeOwned;
use serde_json::Value as Json;

use crate::making::port_of;
use crate::recipe::credentials;
use crate::settings::Settings;

pub(crate) struct Params<'a> {
    pub settings: &'a Settings,
    pub credential: &'a str,
    pub developer_build: bool,
}

fn of<T: DeserializeOwned>(value: &Json) -> Option<T> {
    T::deserialize(value).ok()
}

impl Params<'_> {
    pub fn options(&self) -> Options {
        let patch = self.settings.patch();
        Options {
            test_url: of(&patch["test-url"]).unwrap_or_default(),
            skip_cert_verify: !self.settings.checks_certificates(),
            delay_test_timeout: of(&self.settings.app()["delayTestTimeout"]).unwrap_or_default(),
            mitm_capture: patch.group("mitm")["capture"] == true,
            ..Options::default()
        }
    }

    pub fn host(&self) -> HostSettings {
        let patch = self.settings.patch();
        let secret = of::<String>(&patch["secret"]).unwrap_or_default();
        let controller = if self.developer_build || secret.is_empty() {
            Some(String::new())
        } else {
            of(&patch["external-controller"])
        };
        let is_open = patch["external-controller-cors"] == true;
        HostSettings {
            external_controller: controller,
            secret: Some(secret),
            // Closed names no origin: without the field the Core keeps the last grant.
            external_controller_cors: Some(ControllerCorsPatch {
                allow_origins: Some(is_open.then(|| "*".into()).into_iter().collect()),
                allow_private_network: Some(is_open),
            }),
            host_credential: Some(self.credential.into()),
        }
    }

    pub fn replay(
        &self,
        trusted_ca: Option<String>,
        legacy: Option<LegacySetup>,
    ) -> ConfigApplyParams {
        let platform = PlatformInput {
            host: self.host(),
            mitm_trusted_ca: trusted_ca,
        };
        let source = ApplySource::Replay(ReplaySource { platform, legacy });
        ConfigApplyParams { source }
    }

    fn patched_ports(&self) -> Vec<u16> {
        let controller = self.host().external_controller;
        let controller = controller.as_deref().and_then(port_of);
        let mixed = of(&self.settings.patch()["mixed-port"]);
        mixed.into_iter().chain(controller).collect()
    }

    /// The Core refuses a whole config over a port listed twice or `held` by a listener of its own.
    pub fn tailscale_inbound(&self, held: &[u16]) -> TailscaleInbound {
        if self.developer_build || !self.settings.joins_tailnet() {
            return TailscaleInbound::default();
        }
        let inbound = of(&self.settings.tailscale()["inbound"]);
        let mut inbound: TailscaleInbound = inbound.unwrap_or_default();
        let own = [held, &self.patched_ports()].concat();
        let mcp = self.settings.mcp_on_tailnet();
        let mcp = mcp.filter(|port| !own.contains(port)).map(i64::from);
        let mcp = mcp.filter(|port| !inbound.tcp.contains(port));
        inbound.tcp.extend(mcp);
        inbound
    }

    /// Leaves out a setting the user did not pick to override the profile's with.
    pub fn patch(&self, tun_allowed: bool) -> ConfigPatchParams {
        let patch = self.settings.patch();
        let picked = |key: &str| {
            let is_picked = self.settings.overrides_general(key);
            is_picked.then(|| of(&patch[key])).flatten()
        };
        let tun = patch.group("tun");
        ConfigPatchParams {
            tun: Some(TunPatch {
                enable: self.settings.asks_for_tun() && tun_allowed && !self.developer_build,
                device: of(&tun["device"]),
                auto_route: Some(true),
            }),
            allow_lan: of(&patch["allow-lan"]),
            mixed_port: of(&patch["mixed-port"]),
            find_process_mode: of(&self.settings.process_lookup()),
            mode: of(&patch["mode"]),
            log_level: of(&patch["log-level"]),
            ipv6: picked("ipv6"),
            tcp_concurrent: picked("tcp-concurrent"),
            unified_delay: picked("unified-delay"),
            host: self.host(),
            authentication: Some(credentials(self.settings)),
            geo_auto_update: of(&patch["geo-auto-update"]),
            geo_update_interval: of(&patch["geo-update-interval"]),
            geox_url: of(&patch["geox-url"]).unwrap_or_default(),
            options: Some(self.options()),
            ..ConfigPatchParams::default()
        }
    }

    /// For a Core whose config is not sent again.
    pub fn unchanged(&self) -> ConfigPatchParams {
        ConfigPatchParams {
            host: self.host(),
            options: Some(self.options()),
            ..ConfigPatchParams::default()
        }
    }
}

use std::ops::BitOrAssign;

use serde_json::Value as Json;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Effects {
    pub patch: bool,
    pub apply: bool,
    pub switched: bool,
    pub listening: bool,
}

const PATCHED: &[&str] = &[
    "/appSettingProps/checkCertificate",
    "/appSettingProps/delayTestTimeout",
    "/appSettingProps/trafficStatistics",
    "/networkProps/authentication",
    "/patchClashConfig/allow-lan",
    "/patchClashConfig/external-controller",
    "/patchClashConfig/external-controller-cors",
    "/patchClashConfig/find-process-mode",
    "/patchClashConfig/geo-auto-update",
    "/patchClashConfig/geo-update-interval",
    "/patchClashConfig/geox-url",
    "/patchClashConfig/ipv6",
    "/patchClashConfig/log-level",
    "/patchClashConfig/mitm/capture",
    "/patchClashConfig/mixed-port",
    "/patchClashConfig/mode",
    "/patchClashConfig/secret",
    "/patchClashConfig/tcp-concurrent",
    "/patchClashConfig/test-url",
    "/patchClashConfig/tun/device",
    "/patchClashConfig/tun/enable",
    "/patchClashConfig/unified-delay",
];

pub(crate) const APPLIED: &[&str] = &[
    "/networkProps/appendSystemDns",
    "/patchClashConfig",
    "/tailscale",
];

/// The config takes the rest of the TUN from `tun-override`.
const UNUSED: &str = "/patchClashConfig/tun";
/// Says which of the patched ones are sent and which others are written.
const CHOSEN: &str = "/patchClashConfig/general-override-keys";

impl Effects {
    pub fn between(held: &Json, edited: &Json) -> Self {
        fn visit(path: &str, held: &Json, edited: &Json, effects: &mut Effects) {
            if held == edited {
                return;
            }
            let (Some(before), Some(after)) = (held.as_object(), edited.as_object()) else {
                *effects |= Effects::of(path);
                return;
            };
            let gone = before.keys().filter(|name| !after.contains_key(*name));
            for name in after.keys().chain(gone) {
                let path = format!("{path}/{name}");
                visit(&path, &held[name], &edited[name], effects);
            }
        }
        let mut effects = Effects::default();
        visit("", held, edited, &mut effects);
        effects
    }

    pub fn beside_the_config(self) -> Self {
        Effects {
            apply: false,
            switched: false,
            ..self
        }
    }

    pub fn of(path: &str) -> Self {
        let within = |paths: &[&str]| paths.iter().any(|whole| covers(whole, path));
        let patched = within(PATCHED);
        // Elsewhere the VPN service takes it on its next start instead.
        let routes = cfg!(desktop) && path == "/networkProps/bypassPrivateRoute";
        Effects {
            patch: patched || path == CHOSEN,
            apply: !patched && !covers(UNUSED, path) && (within(APPLIED) || routes),
            switched: path == "/currentProfileId",
            listening: covers("/onDemand", path),
        }
    }
}

fn covers(whole: &str, path: &str) -> bool {
    let rest = path.strip_prefix(whole);
    rest.is_some_and(|rest| rest.is_empty() || rest.starts_with('/'))
}

impl BitOrAssign for Effects {
    fn bitor_assign(&mut self, other: Self) {
        self.patch |= other.patch;
        self.apply |= other.apply;
        self.switched |= other.switched;
        self.listening |= other.listening;
    }
}

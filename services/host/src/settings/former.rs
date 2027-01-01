//! Settings under the names and values earlier versions stored them by. Each
//! former name goes once it is read, or it would be read again at every start.

use serde_json::{json, Map, Value as Json};

use super::app::USER_AGENTS;
use super::{read, GENERAL_KEYS, NORMAL_DNS_KEYS, TEST_URL, TUN};

type Object = Map<String, Json>;

/// All a profile could be overridden in before each could be chosen.
const FIRST_DNS_KEYS: [&str; 20] = [
    "enable",
    "listen",
    "use-hosts",
    "use-system-hosts",
    "ipv6",
    "respect-rules",
    "prefer-h3",
    "enhanced-mode",
    "fake-ip-range",
    "fake-ip-filter",
    "default-nameserver",
    "nameserver-policy",
    "nameserver",
    "fallback",
    "proxy-server-nameserver",
    "fallback-filter.geoip",
    "fallback-filter.geoip-code",
    "fallback-filter.geosite",
    "fallback-filter.ipcidr",
    "fallback-filter.domain",
];

pub(crate) fn renamed(mut config: Object) -> Object {
    if let Some(app) = object(&mut config, "appSettingProps") {
        rename_app(app);
    }
    if let Some(theme) = object(&mut config, "themeProps") {
        rename_theme(theme);
    }
    rename_route_mode(&mut config);
    move_test_url(&mut config);
    if let Some(patch) = object(&mut config, "patchClashConfig") {
        name_overrides(patch);
    }
    name_dns_override(&mut config);
    rename(&mut config, "excludeSSIDs", "onDemand", paused_in);
    config
}

fn object<'a>(config: &'a mut Object, name: &str) -> Option<&'a mut Object> {
    config.get_mut(name)?.as_object_mut()
}

/// Puts what `read` makes of the value of `former` under `name`, unless that is
/// there already.
fn rename(object: &mut Object, former: &str, name: &str, read: impl FnOnce(Json) -> Option<Json>) {
    let Some(value) = object.remove(former) else {
        return;
    };
    if object.contains_key(name) {
        return;
    }
    if let Some(value) = read(value) {
        object.insert(name.into(), value);
    }
}

fn rename_app(app: &mut Object) {
    rename(app, "isAnimateToPage", "tabAnimation", |slides| {
        let slides = slides.as_bool()?;
        Some(if slides { "slide" } else { "fade" }.into())
    });
    rename(app, "showLabel", "sidebarExpanded", Some);
    rename(app, "customUserAgent", "userAgents", |agent| {
        let agent = Json::from(crate::label::trim(agent.as_str()?));
        let mut agents: Vec<Json> = serde_json::from_str(USER_AGENTS).ok()?;
        if agent == "" || agents.contains(&agent) {
            return None;
        }
        agents.push(agent);
        Some(agents.into())
    });
}

fn rename_theme(theme: &mut Object) {
    rename(
        theme,
        "schemeVariant",
        "colorStyle",
        |variant| match variant.as_str()? {
            "monochrome" => Some("monochrome".into()),
            "tonalSpot" | "neutral" => Some("soft".into()),
            _ => None,
        },
    );
    if let Some(glass) = theme.get_mut("liquidGlass") {
        if let Some(on) = glass.as_bool() {
            *glass = if on { "standard" } else { "none" }.into();
        }
    }
}

fn rename_route_mode(config: &mut Object) {
    let Some(network) = object(config, "networkProps") else {
        return;
    };
    let mut bypasses = false;
    rename(network, "routeMode", "bypassPrivateRoute", |mode| {
        bypasses = mode == "bypassPrivate";
        Some(bypasses.into())
    });
    if !bypasses {
        return;
    }
    let patch = object(config, "patchClashConfig");
    if let Some(tun) = patch.and_then(|patch| object(patch, "tun")) {
        tun.insert("route-address".into(), json!([]));
    }
}

fn move_test_url(config: &mut Object) {
    let url = object(config, "appSettingProps").and_then(|app| app.remove("testUrl"));
    let Some(url) = url.filter(|url| url.as_str().is_some_and(|url| !url.is_empty())) else {
        return;
    };
    let patch = config.entry("patchClashConfig").or_insert(Json::Null);
    if patch.is_null() {
        *patch = json!({});
    }
    if let Some(patch) = patch.as_object_mut() {
        patch.entry("test-url").or_insert(url);
    }
}

/// Whatever was set was forced over every profile until each could be chosen.
fn name_overrides(patch: &mut Object) {
    if patch.contains_key("dns") && !patch.contains_key("dns-override-keys") {
        patch.insert("dns-override-keys".into(), json!(FIRST_DNS_KEYS));
    }
    if let (Some(Json::Object(given)), false) =
        (patch.get("tun"), patch.contains_key("tun-override-keys"))
    {
        let [over, keys] = tun_override(given);
        patch.insert("tun-override".into(), over);
        patch.insert("tun-override-keys".into(), keys);
    }
    if !patch.contains_key("general-override-keys") {
        let usual: Json = serde_json::from_str(TEST_URL).expect("a default is JSON");
        let own = patch
            .get("test-url")
            .filter(|url| !url.is_null() && **url != usual);
        let forced = GENERAL_KEYS
            .iter()
            .filter(|key| **key != "test-url" || own.is_some());
        let forced: Json = forced.map(|key| Json::from(*key)).collect();
        patch.insert("general-override-keys".into(), forced);
    }
}

fn tun_override(given: &Object) -> [Json; 2] {
    let usual = read(TUN, &json!({}));
    let mut tun = read(TUN, &Json::Object(given.clone()));
    let strict = Json::from(given.get("strict-route") == Some(&true.into()));
    let names = [
        "mtu",
        "congestion-controller",
        "route-address",
        "route-exclude-address",
    ];
    let mut keys: Vec<Json> = names
        .into_iter()
        .filter(|name| tun[name] != usual[name])
        .map(Json::from)
        .collect();
    if strict == true {
        keys.push("strict-route".into());
    }
    let mut over = json!({"strict-route": strict});
    for name in names {
        over[name] = tun[name].take();
    }
    [over, keys.into()]
}

/// The run was paused in each of `ssids`, and went on in every other network.
fn paused_in(ssids: Json) -> Option<Json> {
    let mut networks: Vec<Json> = vec![];
    let names = ssids.as_array()?.iter().filter_map(Json::as_str);
    for ssid in names.filter(|ssid| !ssid.is_empty()) {
        let network = json!({"ssid": ssid, "action": "pause"});
        if !networks.contains(&network) {
            networks.push(network);
        }
    }
    (!networks.is_empty()).then(|| json!({"enable": true, "networks": networks}))
}

/// An off `overrideDns` left a profile's own DNS section alone.
fn name_dns_override(config: &mut Object) {
    let Some(overrides) = config.remove("overrideDns") else {
        return;
    };
    let Some(patch) = object(config, "patchClashConfig") else {
        return;
    };
    let Some(Json::Array(keys)) = patch.get_mut("dns-override-keys") else {
        return;
    };
    keys.retain(|key| {
        let key = key.as_str().unwrap_or_default();
        overrides == true && NORMAL_DNS_KEYS.contains(&key)
    });
}

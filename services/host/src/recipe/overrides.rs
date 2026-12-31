//! A profile's overrides and the app's as the parts of a config they become.

use std::collections::HashSet;

use concord_config::dns::DnsConfig;
use concord_config::keys::{dns_defaults, overlay, sniffer_defaults};
use concord_config::sniffer::SnifferConfig;
use serde_json::{json, Map, Value as Json};

use super::modules::unique;
use super::source::id;
use crate::references::{server_outbounds, SERVER_LISTS, SERVER_POLICIES};
use crate::settings::{
    read, usual_test_url, Settings, DNS_KEYS, GENERAL_KEYS, GROUP_OPTIONS, LINKS, NORMAL_DNS_KEYS,
    NTP_KEYS, OVERRIDES, REFUSED_EMPTY, SNIFFER_KEYS, TUN_KEYS,
};
use crate::Result;

pub(crate) struct Overrides(Json);

impl Overrides {
    /// A custom profile's, without the app's TUN overrides beneath.
    pub fn own(own: &Json) -> Self {
        let mut own = read(OVERRIDES, own);
        own["dns-override-keys"] = set_keys(&own["dns"], &own["dns-override-keys"]).collect();
        Overrides(own)
    }

    /// A custom profile's own without its DNS while that is off.
    pub fn in_use(own: &Json) -> Self {
        let mut own = Self::own(own);
        if own.dns().get("enable") != Some(&true.into()) {
            own.0["dns-override-keys"] = json!([]);
        }
        own
    }

    /// A custom profile's own over the app's TUN overrides, or the app's for
    /// any other profile.
    pub fn of(own: &Json, custom: bool, settings: &Settings) -> Self {
        let app = settings.patch();
        if !custom {
            let own = read(OVERRIDES, own);
            let mut overrides = read(OVERRIDES, &json!({}));
            let set = set_keys(&app["dns"], &app["dns-override-keys"]);
            let dns_keys = set.filter(|key| NORMAL_DNS_KEYS.contains(key)).collect();
            let links = LINKS.map(|table| (table, &own[table]));
            for (key, value) in [
                ("dns", &app["dns"]),
                ("dns-override-keys", &dns_keys),
                ("tun", &app["tun-override"]),
                ("tun-override-keys", &app["tun-override-keys"]),
                ("tailscale-dialer-proxy", &own["tailscale-dialer-proxy"]),
            ]
            .into_iter()
            .chain(links)
            {
                overrides[key] = value.clone();
            }
            return Overrides(overrides);
        }
        let Overrides(mut own) = Self::in_use(own);
        let mut tun = app["tun-override"].clone();
        let mut keys = texts(&app["tun-override-keys"]).collect::<Vec<_>>();
        for key in texts(&own["tun-override-keys"]) {
            tun[key] = own["tun"][key].clone();
            keys.push(key);
        }
        let keys = json!(keys);
        own["tun"] = tun;
        own["tun-override-keys"] = keys;
        Overrides(own)
    }

    /// The Core goes by the order of a policy map, which a list of pairs keeps.
    pub fn taken(&self) -> Json {
        let mut dns = self.dns();
        for policy in SERVER_POLICIES {
            if let Some(Json::Object(servers)) = dns.get(policy) {
                let servers = servers.iter().map(|pair| json!(pair)).collect();
                dns.insert(policy.into(), servers);
            }
        }
        json!([dns, self.ntp(), self.tun(), self.sniffer()])
    }

    pub fn picks(&self, section: &str, key: &str) -> bool {
        texts(&self.0[format!("{section}-override-keys")]).any(|picked| picked == key)
    }

    pub fn section(&self, section: &str) -> &Json {
        &self.0[section]
    }

    pub fn provider(&self, name: &str) -> Option<&Json> {
        self.0["proxy-providers"].get(name)
    }

    pub fn tailscale_dialer(&self) -> Option<&str> {
        self.0["tailscale-dialer-proxy"].as_str()
    }

    /// Each of the app's own with its definition; none where nothing is linked.
    pub fn chain(&self, proxies: impl FnOnce() -> Result<Vec<Json>>) -> Result<Option<Json>> {
        let mut tables = LINKS.map(|table| self.0[table].clone());
        let links = tables.iter_mut().filter_map(Json::as_object_mut);
        let links: Vec<_> = links.flat_map(|table| table.values_mut()).collect();
        if links.is_empty() {
            return Ok(None);
        }
        let proxies = proxies()?;
        for link in links {
            if let Some(proxy) = link["proxy"].as_i64() {
                let own = proxies.iter().find(|row| id(row) == proxy);
                link["definition"] = own.map_or(Json::Null, |row| row["definition"].clone());
            }
        }
        let [landings, dialers, exits] = tables;
        Ok(Some(
            json!({"landings": landings, "dialers": dialers, "exits": exits}),
        ))
    }

    pub fn links(&self, proxies: &HashSet<i64>) -> bool {
        let tables = LINKS.map(|table| self.0[table].as_object());
        let mut links = tables.into_iter().flatten().flat_map(Map::values);
        links.any(|link| {
            link["proxy"]
                .as_i64()
                .is_some_and(|id| proxies.contains(&id))
        })
    }

    pub fn profile_proxies(&self) -> HashSet<i64> {
        let ids = self.0["profile-proxies"].as_array().into_iter().flatten();
        ids.filter_map(Json::as_i64).collect()
    }

    pub fn ntp_dialer(&self) -> Option<String> {
        let ntp = self.ntp();
        let dialer = ntp.get("dialer-proxy")?.as_str()?;
        (!dialer.is_empty()).then(|| dialer.to_owned())
    }

    pub fn dns_outbounds(&self) -> Vec<String> {
        let servers = self.dns_servers();
        let named = servers.iter().flat_map(|server| server_outbounds(server));
        unique(named.collect())
    }

    pub fn dns_servers(&self) -> Vec<String> {
        let dns = self.dns();
        let servers = SERVER_LISTS.iter().chain(&SERVER_POLICIES);
        let servers = servers.filter_map(|key| dns.get(*key));
        servers.flat_map(nested_texts).map(str::to_owned).collect()
    }

    pub fn dns(&self) -> Map<String, Json> {
        let mut dns = self.0["dns"].clone();
        for policy in SERVER_POLICIES {
            for (_, servers) in dns[policy].as_object_mut().into_iter().flatten() {
                *servers = split(servers.as_str().unwrap_or_default());
            }
        }
        picked(&dns, DNS_KEYS, |key| self.picks("dns", key))
    }

    /// Whether the Core takes them, with the app's IPv6 on and with it off.
    pub fn dns_loads(&self) -> bool {
        let mut dns = self.dns();
        dns.insert("enable".into(), true.into());
        let dns = overlay(&dns_defaults(), dns);
        [true, false].map(|ipv6| DnsConfig::read(&dns, ipv6).is_ok()) == [true, true]
    }

    pub fn sniffer_loads(&self) -> bool {
        SnifferConfig::from_map(&overlay(&sniffer_defaults(), self.sniffer())).is_ok()
    }

    pub fn ntp(&self) -> Map<String, Json> {
        picked(&self.0["ntp"], NTP_KEYS, |key| self.picks("ntp", key))
    }

    pub fn tun(&self) -> Map<String, Json> {
        picked(&self.0["tun"], TUN_KEYS, |key| self.picks("tun", key))
    }

    pub fn sniffer(&self) -> Map<String, Json> {
        let mut sniffer = self.0["sniffer"].clone();
        for key in ["HTTP", "TLS", "QUIC"] {
            let mut config = match sniffer["sniff"].get(key) {
                Some(config) => config.clone(),
                None => json!({"ports": []}),
            };
            if let Json::Object(config) = &mut config {
                config.retain(|_, value| !value.is_null());
            }
            sniffer["sniff"][key] = config;
        }
        picked(&sniffer, SNIFFER_KEYS, |key| self.picks("sniffer", key))
    }
}

/// The test URL is an option of the Core's, not part of a config.
pub(super) fn general(settings: &Settings) -> Map<String, Json> {
    let goes = |key: &str| key != "test-url" && settings.overrides_general(key);
    picked(settings.patch().json(), GENERAL_KEYS, goes)
}

/// The picked keys that are set: a list the Core refuses empty is not while it
/// is empty.
pub(crate) fn set_keys<'a>(dns: &'a Json, picked: &'a Json) -> impl Iterator<Item = &'a str> {
    texts(picked).filter(move |key| !REFUSED_EMPTY.contains(key) || dns[key] != json!([]))
}

/// A picked key goes as it is, empty included, which clears the profile's.
fn picked(section: &Json, known: &[&str], is_picked: impl Fn(&str) -> bool) -> Map<String, Json> {
    let mut fields = Map::new();
    for key in known.iter().copied().filter(|key| is_picked(key)) {
        match key.split_once('.') {
            None => fields.insert(key.into(), section[key].clone()),
            Some((parent, field)) => {
                let nested = fields.entry(parent).or_insert_with(|| json!({}));
                nested[field] = section[parent][field].clone();
                None
            }
        };
    }
    fields
}

fn nested_texts(value: &Json) -> Vec<&str> {
    match value {
        Json::String(text) => vec![text],
        Json::Array(list) => list.iter().flat_map(nested_texts).collect(),
        Json::Object(map) => map.values().flat_map(nested_texts).collect(),
        _ => vec![],
    }
}

pub(crate) fn texts(list: &Json) -> impl Iterator<Item = &str> {
    list.as_array()
        .into_iter()
        .flatten()
        .filter_map(Json::as_str)
}

/// The parts of `text` between commas, spaces and semicolons when there are
/// several.
pub(crate) fn split(text: &str) -> Json {
    let parts = text.split([',', ' ', ';']).filter(|part| !part.is_empty());
    let parts: Vec<_> = parts.collect();
    match parts.len() {
        0 | 1 => text.into(),
        _ => parts.into(),
    }
}

pub(crate) fn group_options(definition: &Json) -> Json {
    let mut options = read(GROUP_OPTIONS, definition);
    if options["include-all"] == true {
        options["include-all-proxies"] = true.into();
        options["include-all-providers"] = true.into();
    }
    options
}

pub(super) fn provider_definition(options: &Json) -> Map<String, Json> {
    let filled = |section: &Json| {
        let mut section = section.as_object().cloned().unwrap_or_default();
        section.retain(|key, value| {
            let text = [
                "url",
                "expected-status",
                "additional-prefix",
                "additional-suffix",
            ];
            !value.is_null() && !(text.contains(&key.as_str()) && value == "")
        });
        section
    };
    let mut definition = Map::new();
    let check = filled(&options["health-check"]);
    if !check.is_empty() {
        let url = check.get("url").cloned();
        let mut sent = Map::from_iter([
            ("enable".to_owned(), true.into()),
            (
                "url".to_owned(),
                url.unwrap_or_else(|| usual_test_url().into()),
            ),
        ]);
        sent.extend(check.into_iter().filter(|(key, _)| key != "url"));
        definition.insert("health-check".into(), sent.into());
    }
    for key in ["filter", "exclude-filter"] {
        if !options[key].is_null() {
            definition.insert(key.into(), options[key].clone());
        }
    }
    let over = filled(&options["override"]);
    if !over.is_empty() {
        definition.insert("override".into(), over.into());
    }
    definition
}

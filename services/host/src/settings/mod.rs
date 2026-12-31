//! The settings and a profile's own, by the names, types and defaults of the
//! models in `lib/models/clash_config.dart` and `lib/models/config.dart`.

mod app;

pub(crate) mod edits;
pub(crate) mod effects;
pub(crate) mod former;
pub(crate) mod held;
pub(crate) mod legacy;
pub(crate) mod password;
pub(crate) mod pending;
pub(crate) mod salvage;
pub(crate) mod store;
pub(crate) mod upgrades;

use std::ops::Index;
use std::sync::{Arc, OnceLock};

use serde::Deserialize;
use serde_json::{json, Map, Value as Json};

use crate::label::trim;
use crate::on_demand::OnDemand;
use salvage::Kind::{self, *};

pub(crate) use salvage::{read, shown, Model};

const CUBIC: &str = "\"cubic\"";
pub(crate) const TEST_URL: &str = "\"https://www.gstatic.com/generate_204\"";
const NULL: &str = "null";
const NONE: &str = "[]";
const EMPTY: &str = "{}";
const BLANK: &str = "\"\"";

const DNS: &Model = &[
    ("enable", Flag, "false"),
    ("listen", Text, BLANK),
    ("listen-routing-mark", Whole, "0"),
    ("prefer-h3", Flag, "false"),
    ("use-hosts", Flag, "true"),
    ("use-system-hosts", Flag, "true"),
    ("respect-rules", Flag, "false"),
    ("ipv6", Flag, "false"),
    ("ipv6-timeout", Whole, "100"),
    ("cache-algorithm", Word(&["lru", "arc"]), "\"lru\""),
    ("cache-max-size", Whole, "4096"),
    (
        "default-nameserver",
        Texts,
        r#"["114.114.114.114", "223.5.5.5", "8.8.8.8", "1.0.0.1"]"#,
    ),
    (
        "enhanced-mode",
        Word(&["normal", "fake-ip", "redir-host", "hosts"]),
        "\"redir-host\"",
    ),
    ("fake-ip-range", Text, "\"198.18.0.1/16\""),
    ("fake-ip-range6", Text, BLANK),
    (
        "fake-ip-filter",
        Texts,
        r#"["dns.msftncsi.com", "www.msftncsi.com", "www.msftconnecttest.com"]"#,
    ),
    (
        "fake-ip-filter-mode",
        Word(&["blacklist", "whitelist", "rule"]),
        "\"blacklist\"",
    ),
    ("fake-ip-ttl", Whole, "1"),
    ("nameserver-policy", TextMap, EMPTY),
    (
        "nameserver",
        Texts,
        r#"["https://doh.pub/dns-query", "tls://223.5.5.5:853"]"#,
    ),
    ("fallback", Texts, NONE),
    ("fallback-lazy-query", Flag, "false"),
    ("proxy-server-nameserver", Texts, NONE),
    ("proxy-server-nameserver-policy", TextMap, EMPTY),
    ("direct-nameserver", Texts, NONE),
    ("direct-nameserver-follow-policy", Flag, "false"),
    (
        "fallback-filter",
        Model(&[
            ("geoip", Flag, "false"),
            ("geoip-code", Text, BLANK),
            ("geosite", Texts, NONE),
            ("ipcidr", Texts, NONE),
            ("domain", Texts, NONE),
        ]),
        EMPTY,
    ),
];

/// `DnsOverrideKey` and the enums beside it, whose order the patch keeps.
pub(crate) const DNS_KEYS: &[&str] = &[
    "enable",
    "listen",
    "listen-routing-mark",
    "use-hosts",
    "use-system-hosts",
    "ipv6",
    "ipv6-timeout",
    "respect-rules",
    "prefer-h3",
    "cache-algorithm",
    "cache-max-size",
    "enhanced-mode",
    "fake-ip-range",
    "fake-ip-range6",
    "fake-ip-filter",
    "fake-ip-filter-mode",
    "fake-ip-ttl",
    "default-nameserver",
    "nameserver-policy",
    "nameserver",
    "fallback",
    "fallback-lazy-query",
    "proxy-server-nameserver",
    "proxy-server-nameserver-policy",
    "direct-nameserver",
    "direct-nameserver-follow-policy",
    "fallback-filter.geoip",
    "fallback-filter.geoip-code",
    "fallback-filter.geosite",
    "fallback-filter.ipcidr",
    "fallback-filter.domain",
];

/// Nothing that names a subscription's groups or rule sets, which change with
/// every update.
pub(crate) const NORMAL_DNS_KEYS: &[&str] = &[
    "listen",
    "use-hosts",
    "use-system-hosts",
    "ipv6",
    "respect-rules",
    "prefer-h3",
    "cache-algorithm",
    "enhanced-mode",
    "fake-ip-filter",
    "fake-ip-filter-mode",
    "default-nameserver",
    "nameserver",
    "fallback",
    "proxy-server-nameserver",
    "direct-nameserver",
];

/// What the Core refuses a config over when it is an empty list.
pub(crate) const REFUSED_EMPTY: &[&str] = &["default-nameserver", "nameserver"];

const NTP: &Model = &[
    ("enable", Flag, "false"),
    ("server", Text, "\"time.apple.com\""),
    ("port", Whole, "123"),
    ("interval", Whole, "30"),
    ("dialer-proxy", Text, BLANK),
    ("write-to-system", Flag, "false"),
];

pub(crate) const NTP_KEYS: &[&str] = &[
    "enable",
    "server",
    "port",
    "interval",
    "dialer-proxy",
    "write-to-system",
];

pub(crate) const SNIFFED: &Model = &[
    ("ports", With(ports), NONE),
    ("override-destination", Flag, NULL),
];

const SNIFFER: &Model = &[
    ("enable", Flag, "false"),
    ("override-destination", Flag, "true"),
    ("force-dns-mapping", Flag, "true"),
    ("parse-pure-ip", Flag, "true"),
    ("force-domain", Texts, NONE),
    ("skip-domain", Texts, NONE),
    ("skip-src-address", Texts, NONE),
    ("skip-dst-address", Texts, NONE),
    ("sniff", ModelMap(SNIFFED), EMPTY),
];

pub(crate) const SNIFFER_KEYS: &[&str] = &[
    "enable",
    "override-destination",
    "force-dns-mapping",
    "parse-pure-ip",
    "force-domain",
    "skip-domain",
    "skip-src-address",
    "skip-dst-address",
    "sniff.HTTP",
    "sniff.TLS",
    "sniff.QUIC",
];

const TUN: &Model = &[
    ("enable", Flag, "false"),
    ("device", Text, "\"FlClash\""),
    ("route-address", Texts, NONE),
    ("mtu", With(mtu), "9000"),
    ("congestion-controller", With(congestion), CUBIC),
    ("route-exclude-address", Texts, NONE),
];

const PROFILE_TUN: &Model = &[
    ("mtu", Whole, "9000"),
    ("congestion-controller", With(congestion), CUBIC),
    ("strict-route", Flag, "false"),
    ("route-address", Texts, NONE),
    ("route-exclude-address", Texts, NONE),
    ("dns-hijack", Texts, r#"["any:53"]"#),
    ("udp-timeout", Whole, "300"),
    ("disable-icmp-forwarding", Flag, "false"),
    ("include-interface", Texts, NONE),
    ("exclude-interface", Texts, NONE),
    ("include-uid", Wholes, NONE),
    ("exclude-uid", Wholes, NONE),
    ("exclude-src-port", Wholes, NONE),
    ("exclude-dst-port", Wholes, NONE),
];

pub(crate) const TUN_KEYS: &[&str] = &[
    "mtu",
    "congestion-controller",
    "strict-route",
    "route-address",
    "route-exclude-address",
    "dns-hijack",
    "udp-timeout",
    "disable-icmp-forwarding",
    "include-interface",
    "exclude-interface",
    "include-uid",
    "exclude-uid",
    "exclude-src-port",
    "exclude-dst-port",
];

pub(crate) const PROVIDER_OPTIONS: &Model = &[
    ("source", Text, NULL),
    (
        "health-check",
        Model(&[
            ("url", Text, NULL),
            ("interval", Whole, NULL),
            ("timeout", Whole, NULL),
            ("lazy", Flag, NULL),
            ("expected-status", Text, NULL),
        ]),
        EMPTY,
    ),
    ("filter", Text, NULL),
    ("exclude-filter", Text, NULL),
    (
        "override",
        Model(&[
            ("additional-prefix", Text, NULL),
            ("additional-suffix", Text, NULL),
            ("udp", Flag, NULL),
            ("skip-cert-verify", Flag, NULL),
            (
                "ip-version",
                Word(&["dual", "ipv4", "ipv6", "ipv4-prefer", "ipv6-prefer"]),
                NULL,
            ),
        ]),
        EMPTY,
    ),
];

/// By group, the proxy its rules go out through; by proxy, the one it is dialed through; by
/// proxy, the one that takes its place and goes out through it.
pub(crate) const LINKS: [&str; 3] = ["landing-proxies", "dialer-proxies", "proxy-exits"];

/// `proxy` is the id of one of the app's own, whose name `name` keeps for once it is gone.
const LINK: &Model = &[("proxy", Whole, NULL), ("name", Text, BLANK)];

pub(crate) const OVERRIDES: &Model = &[
    ("dns", Model(DNS), EMPTY),
    ("dns-override-keys", Picked(DNS_KEYS), NONE),
    ("ntp", Model(NTP), EMPTY),
    ("ntp-override-keys", Picked(NTP_KEYS), NONE),
    ("sniffer", Model(SNIFFER), EMPTY),
    ("sniffer-override-keys", Picked(SNIFFER_KEYS), NONE),
    ("tun", Model(PROFILE_TUN), EMPTY),
    ("tun-override-keys", Picked(TUN_KEYS), NONE),
    ("proxy-providers", ModelMap(PROVIDER_OPTIONS), EMPTY),
    ("tailscale-dialer-proxy", Text, NULL),
    (LINKS[0], ModelMap(LINK), EMPTY),
    (LINKS[1], ModelMap(LINK), EMPTY),
    (LINKS[2], ModelMap(LINK), EMPTY),
    ("profile-proxies", Wholes, NONE),
];

pub(crate) const GENERAL_KEYS: &[&str] = &["test-url", "unified-delay", "tcp-concurrent", "ipv6"];

const PATCH: &Model = &[
    ("mixed-port", With(mixed_port), "7890"),
    ("socks-port", Whole, "0"),
    ("port", Whole, "0"),
    ("redir-port", Whole, "0"),
    ("tproxy-port", Whole, "0"),
    ("mode", Word(&["rule", "global", "direct"]), "\"rule\""),
    ("allow-lan", Flag, "false"),
    (
        "log-level",
        Word(&["debug", "info", "warning", "error", "silent"]),
        "\"error\"",
    ),
    ("ipv6", Flag, "false"),
    (
        "find-process-mode",
        Word(&["always", "strict"]),
        "\"strict\"",
    ),
    (
        "interface-name-mode",
        Word(&["clear", "follow", "custom"]),
        "\"clear\"",
    ),
    ("interface-name", Text, BLANK),
    ("keep-alive-interval", Whole, "30"),
    ("keep-alive-idle", Whole, "15"),
    ("disable-keep-alive", Flag, "false"),
    ("routing-mark", Whole, "0"),
    ("unified-delay", Flag, "true"),
    ("tcp-concurrent", Flag, "true"),
    ("tun", Model(TUN), EMPTY),
    ("dns", Model(DNS), EMPTY),
    ("dns-override-keys", Picked(DNS_KEYS), NONE),
    ("tun-override", Model(PROFILE_TUN), EMPTY),
    ("tun-override-keys", Picked(TUN_KEYS), NONE),
    (
        "geox-url",
        With(geo_urls),
        r#"{
            "mmdb": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb",
            "asn": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb",
            "geosite": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat"
        }"#,
    ),
    ("global-ua", Text, NULL),
    ("external-controller", Word(&["", "127.0.0.1:9090"]), BLANK),
    ("secret", Text, BLANK),
    ("external-controller-cors", Flag, "true"),
    ("hosts", TextMap, EMPTY),
    ("geo-auto-update", Flag, "true"),
    ("geo-update-interval", Whole, "24"),
    ("test-url", Text, TEST_URL),
    ("general-override-keys", Picked(GENERAL_KEYS), NONE),
    (
        "mitm",
        Model(&[
            ("enable", Flag, "false"),
            ("hostname", Texts, NONE),
            ("skip-server-cert-verify", Flag, "false"),
            ("auto-quic-block", Flag, "true"),
            ("h2", Flag, "false"),
            ("decrypt-untrusted", Flag, "false"),
            ("trusted-fingerprint", Text, NULL),
            ("capture", Flag, "false"),
            ("capture-entries", Whole, NULL),
        ]),
        EMPTY,
    ),
];

const ACTION: Kind = Word(&["run", "pause"]);
const RUN: &str = "\"run\"";

pub(crate) const SETTINGS: &Model = &[
    ("currentProfileId", Whole, NULL),
    ("hotKeyActions", Models(app::HOT_KEY), NONE),
    ("appSettingProps", Model(app::APP), EMPTY),
    ("davProps", MaybeModel(app::WEB_DAV), NULL),
    (
        "networkProps",
        Model(&[
            ("systemProxy", Flag, "true"),
            ("bypassDomain", Texts, app::BYPASSED),
            ("pacMode", Flag, "false"),
            ("pacScript", Text, app::PAC_SCRIPT),
            ("bypassPrivateRoute", Flag, "true"),
            ("appendSystemDns", Flag, "false"),
            (
                "authentication",
                Model(&[
                    ("enable", Flag, "false"),
                    ("username", Text, BLANK),
                    ("password", Text, BLANK),
                ]),
                EMPTY,
            ),
        ]),
        EMPTY,
    ),
    ("vpnProps", Model(app::VPN), EMPTY),
    ("themeProps", Mended(app::THEME), app::FIRST_THEME),
    ("proxiesStyleProps", Model(app::PROXIES), EMPTY),
    ("windowGeometry", Model(app::WINDOW), EMPTY),
    ("patchClashConfig", Model(PATCH), EMPTY),
    (
        "onDemand",
        Model(&[
            ("enable", Flag, "false"),
            (
                "networks",
                Models(&[
                    ("ssid", Text, app::REQUIRED),
                    ("action", ACTION, app::REQUIRED),
                ]),
                NONE,
            ),
            ("wifi", ACTION, RUN),
            ("cellular", ACTION, RUN),
            ("ethernet", ACTION, RUN),
        ]),
        EMPTY,
    ),
    (
        "tailscale",
        Model(&[
            ("enable", Flag, "false"),
            ("hostname", Text, BLANK),
            ("authKey", Text, BLANK),
            ("controlUrl", Text, BLANK),
            ("ephemeral", Flag, "false"),
            ("acceptRoutes", Flag, "false"),
            ("exitNode", Text, BLANK),
            (
                "inbound",
                Model(&[("tcp", Wholes, NONE), ("udp", Wholes, NONE)]),
                EMPTY,
            ),
        ]),
        EMPTY,
    ),
    (
        "mcp",
        Model(&[
            ("enable", Flag, "false"),
            ("port", With(mcp_port), "9191"),
            ("allowLan", Flag, "false"),
            ("allowTailscale", Flag, "false"),
            ("token", Text, BLANK),
            ("allowEditing", Flag, "false"),
        ]),
        EMPTY,
    ),
];

/// Dart writes a fraction as it reads it.
fn ports(value: &Json) -> Option<Json> {
    let ports = value.as_array()?.iter().map(shown);
    Some(ports.collect())
}

fn congestion(value: &Json) -> Option<Json> {
    let known = ["cubic", "reno", "bbr"].contains(&value.as_str()?);
    Some(if known { value.clone() } else { "cubic".into() })
}

fn mtu(value: &Json) -> Option<Json> {
    let mtu = salvage::whole(value)?.as_i64()?;
    Some(
        if mtu > 0 {
            mtu.clamp(1280, 65535)
        } else {
            9000
        }
        .into(),
    )
}

fn mixed_port(value: &Json) -> Option<Json> {
    let port = value.as_f64().filter(|port| port.fract() == 0.0);
    let usable = port.filter(|port| (1.0..=65535.0).contains(port));
    Some(usable.map_or(7890, |port| port as i64).into())
}

fn mcp_port(value: &Json) -> Option<Json> {
    let port = salvage::whole(value)?.as_i64()?;
    let is_usable = (1024..=65535).contains(&port);
    Some(if is_usable { port } else { 9191 }.into())
}

fn geo_urls(value: &Json) -> Option<Json> {
    let mut urls = Map::new();
    for (key, url) in value.as_object()? {
        let key = match key.as_str() {
            "geoip" | "geo-ip" => continue,
            "mmdb" | "asn" => key,
            "geosite" | "geo-site" => "geosite",
            _ => return None,
        };
        urls.insert(key.into(), url.as_str()?.into());
    }
    Some(urls.into())
}

/// What the models hold where nothing is stored.
fn defaults() -> &'static Json {
    static DEFAULTS: OnceLock<Json> = OnceLock::new();
    DEFAULTS.get_or_init(|| read(SETTINGS, &json!({})))
}

pub(crate) fn usual_test_url() -> &'static str {
    TEST_URL.trim_matches('"')
}

/// What a new install starts with, which differs by platform.
fn fresh() -> Json {
    let mut settings = defaults().clone();
    let parsed = |text| serde_json::from_str(text).expect("a default is JSON");
    settings["appSettingProps"]["dashboardWidgets"] = parsed(app::OWN_WIDGETS);
    settings["themeProps"]["filledPrefixIcons"] = true.into();
    if cfg!(windows) {
        let bypassed = settings["networkProps"]["bypassDomain"].as_array_mut();
        bypassed.expect("a list").push("<local>".into());
    } else {
        settings["hotKeyActions"] = parsed(app::HOT_KEYS);
    }
    settings
}

/// A group of the settings, of which its model gives each key.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Group<'a>(&'a Json);

impl<'a> Group<'a> {
    pub fn json(self) -> &'a Json {
        self.0
    }

    pub fn group(self, key: &str) -> Self {
        Group(self.get(key))
    }

    /// Empty where there is none.
    pub fn text(self, key: &str) -> &'a str {
        self.get(key).as_str().unwrap_or_default()
    }

    fn get(self, key: &str) -> &'a Json {
        static NOTHING: Json = Json::Null;
        let found = self.0.get(key);
        debug_assert!(found.is_some(), "no setting is called {key}");
        found.unwrap_or(&NOTHING)
    }
}

impl Index<&str> for Group<'_> {
    type Output = Json;

    fn index(&self, key: &str) -> &Json {
        self.get(key)
    }
}

/// Every setting at a value it takes, whatever was stored.
#[derive(Clone, Debug)]
pub(crate) struct Settings(Arc<Json>);

impl Settings {
    /// As the app saves them, `Config.toJson`, after every upgrade.
    pub fn read(config: &Json) -> Self {
        Settings::new(read(SETTINGS, config))
    }

    fn new(settings: Json) -> Self {
        Settings(Arc::new(settings))
    }

    pub fn json(&self) -> &Json {
        &self.0
    }

    fn group(&self, key: &str) -> Group<'_> {
        Group(&self.0).group(key)
    }

    pub fn app(&self) -> Group<'_> {
        self.group("appSettingProps")
    }

    pub fn current_profile(&self) -> Option<i64> {
        Group(&self.0)["currentProfileId"].as_i64()
    }

    pub fn on_demand(&self) -> OnDemand {
        OnDemand::deserialize(self.group("onDemand").json()).expect("the model gives each field")
    }

    /// With everything sent direct, as while a run that listens is paused.
    pub fn sent_direct(mut self) -> Self {
        Arc::make_mut(&mut self.0)["patchClashConfig"]["mode"] = "direct".into();
        self
    }

    pub fn network(&self) -> Group<'_> {
        self.group("networkProps")
    }

    pub fn vpn(&self) -> Group<'_> {
        self.group("vpnProps")
    }

    pub fn patch(&self) -> Group<'_> {
        self.group("patchClashConfig")
    }

    pub fn tailscale(&self) -> Group<'_> {
        self.group("tailscale")
    }

    pub fn mcp(&self) -> Group<'_> {
        self.group("mcp")
    }

    #[cfg(desktop)]
    pub fn proxies_style(&self) -> Group<'_> {
        self.group("proxiesStyleProps")
    }

    #[cfg(desktop)]
    pub fn hot_keys(&self) -> &Json {
        self.group("hotKeyActions").json()
    }

    /// Null without an account.
    pub fn web_dav(&self) -> &Json {
        self.group("davProps").json()
    }

    /// None unless the user set one.
    pub fn user_agent(&self) -> Option<&str> {
        Some(trim(self.patch().text("global-ua"))).filter(|given| !given.is_empty())
    }

    pub fn checks_certificates(&self) -> bool {
        self.app()["checkCertificate"] == true
    }

    pub fn records_usage(&self) -> bool {
        self.app()["trafficStatistics"] == true
    }

    /// Statistics rank by app, which takes a process lookup for every connection.
    pub fn process_lookup(&self) -> Json {
        match self.records_usage() {
            true => "always".into(),
            false => self.patch()["find-process-mode"].clone(),
        }
    }

    /// Whether the user picked it to go before the profile's.
    pub fn overrides_general(&self, key: &str) -> bool {
        let patch = self.patch();
        let picked = patch["general-override-keys"].as_array();
        picked.is_some_and(|keys| keys.iter().any(|picked| picked == key))
    }

    pub fn asks_for_tun(&self) -> bool {
        self.patch().group("tun")["enable"] == true
    }

    pub fn decrypts(&self) -> bool {
        self.patch().group("mitm")["enable"] == true
    }

    pub fn starts_by_itself(&self) -> bool {
        self.app()["autoLaunch"] == true
    }

    pub fn joins_tailnet(&self) -> bool {
        self.tailscale()["enable"] == true
    }

    pub fn mcp_is_on(&self) -> bool {
        self.mcp()["enable"] == true
    }

    /// The port of MCP, while it is on.
    pub fn mcp_port(&self) -> Option<u16> {
        let port = self.mcp()["port"].as_u64().filter(|_| self.mcp_is_on())?;
        port.try_into().ok()
    }

    /// The port of MCP, while tailnet peers may reach it.
    pub fn mcp_on_tailnet(&self) -> Option<u16> {
        let port = self.mcp_port();
        port.filter(|_| self.mcp()["allowTailscale"] == true)
    }
}

pub(crate) const GROUP_OPTIONS: &Model = &[
    ("use-position", WholeMap, NULL),
    ("interval", Whole, NULL),
    ("lazy", Flag, NULL),
    ("disable-udp", Flag, NULL),
    ("url", Text, NULL),
    ("timeout", Whole, NULL),
    ("max-failed-times", Whole, NULL),
    ("filter", Text, NULL),
    ("exclude-filter", Text, NULL),
    ("exclude-type", Text, NULL),
    ("expected-status", Text, NULL),
    ("tolerance", Whole, NULL),
    ("policy-priority", Text, NULL),
    (
        "strategy",
        Word(&["consistent-hashing", "round-robin", "sticky-sessions"]),
        NULL,
    ),
    ("hash-key", Text, NULL),
    ("default-selected", Text, NULL),
    ("empty-fallback", Text, NULL),
    ("include-all", With(|value| Some(value.clone())), NULL),
    ("include-all-proxies", Flag, NULL),
    ("include-all-providers", Flag, NULL),
    ("hidden", Flag, NULL),
    ("icon", Text, NULL),
];

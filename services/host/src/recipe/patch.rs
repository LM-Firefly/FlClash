//! What a recipe writes over its source.

use serde_json::{json, Map, Value as Json};

use super::modules::{routes, unique, Module};
use super::overrides::{general, split, Overrides};
use super::source::{line, matcher, params};
use super::vpn::subtract;
use super::{HostFacts, HostKind};
use crate::settings::Settings;

pub(crate) const TAILSCALE: &str = "TAILSCALE";

const PRIVATE_ROUTES: [&str; 11] = [
    "0.0.0.0/8",
    "10.0.0.0/8",
    "127.0.0.0/8",
    "169.254.0.0/16",
    "172.16.0.0/12",
    "192.168.0.0/16",
    "224.0.0.0/4",
    "255.255.255.255/32",
    "fc00::/7",
    "fe80::/10",
    "ff00::/8",
];

/// The private addresses, but for those of them the Core gives out as fake ones,
/// which only the TUN leads anywhere.
pub(super) fn private_routes(fake_ip: &[String]) -> Vec<String> {
    subtract(&PRIVATE_ROUTES, fake_ip)
}

pub(super) struct Inputs<'a> {
    pub host: &'a HostFacts,
    pub settings: &'a Settings,
    pub overrides: &'a Overrides,
    pub added_rules: Vec<Json>,
    /// What the profile maps the exits of rules and modules to.
    pub exits: &'a Json,
    pub modules: &'a [Module],
    pub tun_allowed: bool,
    pub fake_ip: &'a [String],
}

pub(super) fn patch(inputs: &Inputs) -> Vec<Json> {
    let mut patch = Patch(vec![]);
    let settings = inputs.settings.patch();
    patch.general(inputs);
    patch.tun(inputs);
    patch.section("sniffer", inputs.overrides.sniffer(), "sniff");
    patch.mitm(inputs);
    patch.replace("/profile/store-selected", false);
    patch.replace("/geox-url", settings["geox-url"].clone());
    patch.replace(
        "/global-ua",
        settings["global-ua"]
            .as_str()
            .unwrap_or(&inputs.host.user_agent),
    );
    let hosts = settings["hosts"].as_object().into_iter().flatten();
    let hosts =
        hosts.map(|(host, value)| (host.clone(), split(value.as_str().unwrap_or_default())));
    let hosts: Map<_, _> = hosts.collect();
    if !hosts.is_empty() {
        patch.entry("merge", "/hosts", Some(hosts.into()), None);
    }
    patch.dns(inputs);
    patch.section("ntp", inputs.overrides.ntp(), "");
    patch.rules(inputs);
    patch.mesh(inputs);
    patch.0
}

struct Patch(Vec<Json>);

/// The Core reads a missing value as null.
fn is(path: &str, value: Json) -> Option<Json> {
    Some(json!({"path": path, "is": value}))
}

fn is_not(path: &str, value: Json) -> Option<Json> {
    Some(json!({"path": path, "is-not": value}))
}

impl Patch {
    fn entry(&mut self, op: &str, path: &str, value: Option<Json>, condition: Option<Json>) {
        let mut entry = Map::from_iter([
            ("op".to_owned(), op.into()),
            ("path".to_owned(), path.into()),
        ]);
        entry.extend(value.map(|value| ("value".to_owned(), value)));
        entry.extend(condition.map(|condition| ("if".to_owned(), condition)));
        self.0.push(entry.into());
    }

    fn replace(&mut self, path: &str, value: impl Into<Json>) {
        self.entry("replace", path, Some(value.into()), None);
    }

    /// Each key replaces its value whole, a policy map included, but those of
    /// `nested` are picked one by one, so each replaces only its own.
    fn section(&mut self, section: &str, fields: Map<String, Json>, nested: &str) {
        for (key, value) in fields {
            match value {
                Json::Object(fields) if key == nested => {
                    self.section(&format!("{section}/{key}"), fields, "");
                }
                value => self.replace(&format!("/{section}/{key}"), value),
            }
        }
    }

    fn general(&mut self, inputs: &Inputs) {
        let (host, config) = (inputs.host, inputs.settings.patch());
        // Android shows neither row, yet its Core binds and marks every dial
        // with them, so those of a desktop's backup would fail each dial there.
        let binds = host.kind() == HostKind::Desktop;
        match config.text("interface-name-mode") {
            "custom" if binds => self.replace("/interface-name", config["interface-name"].clone()),
            "follow" if binds => {}
            _ => self.replace("/interface-name", ""),
        }
        for (key, value) in general(inputs.settings) {
            self.replace(&format!("/{key}"), value);
        }
        // redir needs the original destination's lookup, tproxy IP_TRANSPARENT.
        let redir = ["linux", "android", "macos"].contains(&host.os.as_str());
        let tproxy = ["linux", "android"].contains(&host.os.as_str());
        let given = |key: &str| config[key].clone();
        let only = |applies: bool, key: &str| if applies { given(key) } else { 0.into() };
        for (key, value) in [
            ("log-level", given("log-level")),
            ("keep-alive-interval", given("keep-alive-interval")),
            ("keep-alive-idle", given("keep-alive-idle")),
            ("disable-keep-alive", given("disable-keep-alive")),
            ("routing-mark", only(binds, "routing-mark")),
            ("mixed-port", given("mixed-port")),
            ("port", given("port")),
            ("socks-port", given("socks-port")),
            ("redir-port", only(redir, "redir-port")),
            ("tproxy-port", only(tproxy, "tproxy-port")),
            ("allow-lan", given("allow-lan")),
            // A profile's skip-auth-prefixes could exempt loopback from it.
            ("authentication", credentials(inputs.settings).into()),
            ("skip-auth-prefixes", json!([])),
            ("find-process-mode", inputs.settings.process_lookup()),
            ("mode", given("mode")),
            ("geo-auto-update", given("geo-auto-update")),
            ("geo-update-interval", given("geo-update-interval")),
        ] {
            self.replace(&format!("/{key}"), value);
        }
    }

    fn tun(&mut self, inputs: &Inputs) {
        let tun = inputs.settings.patch().group("tun");
        let on =
            inputs.settings.asks_for_tun() && inputs.tun_allowed && !inputs.host.developer_build;
        // With auto-route always on and no auto-detect-interface, only
        // interface-name keeps the Core's own dials out of the TUN. A profile's
        // dns-hijack may leave other resolvers unhijacked.
        self.replace("/tun/dns-hijack", json!(["any:53"]));
        self.section("tun", inputs.overrides.tun(), "");
        self.replace("/tun/enable", on);
        self.replace("/tun/device", tun["device"].clone());
        self.replace("/tun/auto-route", true);
        self.replace("/tun/auto-detect-interface", true);
        if inputs.settings.network()["bypassPrivateRoute"] == true {
            let private = Some(private_routes(inputs.fake_ip).into());
            self.entry("append", "/tun/route-exclude-address", private, None);
        }
    }

    fn mitm(&mut self, inputs: &Inputs) {
        let mitm = inputs.settings.patch().group("mitm");
        let untrusted = mitm["decrypt-untrusted"] == true;
        let trusted = mitm["trusted-fingerprint"].as_str();
        let mut section = Map::new();
        for key in ["enable", "skip-server-cert-verify", "auto-quic-block", "h2"] {
            section.insert(key.into(), mitm[key].clone());
        }
        section.insert("hostname".into(), mitm["hostname"].clone());
        for list in [
            "url-rewrite",
            "header-rewrite",
            "body-rewrite",
            "map-local",
            "request-body-mock",
            "client-source-address",
            "skip-server-cert-verify-hostname",
            "script",
        ] {
            section.insert(list.into(), json!([]));
        }
        let fingerprint = trusted.filter(|_| !untrusted).unwrap_or_default();
        section.insert(
            "decrypt-tls".into(),
            (untrusted || trusted.is_some()).into(),
        );
        section.insert("ca-fingerprint".into(), fingerprint.into());
        if !mitm["capture-entries"].is_null() {
            let limits = json!({"capture-entries": mitm["capture-entries"]});
            section.insert("limits".into(), limits);
        }
        if inputs.settings.decrypts() {
            let modules = inputs.modules.iter().map(Module::definition);
            section.insert("modules".into(), modules.collect());
            let language = inputs.host.language.as_str();
            section.insert("module-language".into(), language.into());
            let version = inputs.host.system_version.as_str();
            section.insert("module-system-version".into(), version.into());
        }
        let policies = inputs.modules.iter().flat_map(Module::policies);
        let policies = policies.map(|policy| {
            let exit = inputs.exits.get(policy).cloned();
            (
                policy.to_owned(),
                exit.unwrap_or_else(|| default_exit(policy).into()),
            )
        });
        let policies: Map<_, _> = policies.collect();
        if !policies.is_empty() {
            section.insert("module-policy".into(), policies.into());
        }
        self.replace("/mitm", section);
        self.module_routes(inputs.modules);
    }

    /// Added to an empty route list, a module's routes would route nothing
    /// else, so they join only a list the TUN already routes.
    fn module_routes(&mut self, modules: &[Module]) {
        const ROUTES: &str = "/tun/route-address";
        const EXCLUDED: &str = "/tun/route-exclude-address";
        let (routes, excluded) = routes(modules);
        if !routes.is_empty() {
            self.entry("delete", ROUTES, None, is(ROUTES, json!([])));
            let routed = is_not(ROUTES, Json::Null);
            self.entry("append", ROUTES, Some(routes.into()), routed);
        }
        let Some(edit) = excluded else {
            return;
        };
        if edit.replace {
            let whole = unique([edit.before, edit.after].concat());
            self.replace(EXCLUDED, whole);
            return;
        }
        for (op, added) in [("prepend", edit.before), ("append", edit.after)] {
            if !added.is_empty() {
                self.entry(op, EXCLUDED, Some(added.into()), None);
            }
        }
    }

    fn dns(&mut self, inputs: &Inputs) {
        const SERVERS: &str = "/dns/nameserver";
        let on = || is("/dns/enable", true.into());
        let mut fields = inputs.overrides.dns();
        if let Some(on) = fields.shift_remove("enable") {
            self.replace("/dns/enable", on);
        }
        let system = inputs.settings.network()["appendSystemDns"] == true;
        let replaces = fields.contains_key("nameserver");
        let append = |patch: &mut Self| {
            patch.entry("append", SERVERS, Some(json!(["system://"])), on());
        };
        if system && !replaces {
            self.entry("fill", SERVERS, None, on());
            append(self);
        }
        let off = is_not("/dns/enable", true.into());
        self.entry("replace", "/dns", Some(default_dns()), off);
        self.section("dns", fields, "fallback-filter");
        if system && replaces {
            append(self);
        }
    }

    fn rules(&mut self, inputs: &Inputs) {
        if !inputs.added_rules.is_empty() {
            let rules = inputs.added_rules.clone().into();
            self.entry("prepend", "/rules", Some(rules), None);
        }
    }

    fn mesh(&mut self, inputs: &Inputs) {
        let tailscale = inputs.settings.tailscale();
        if !inputs.settings.joins_tailnet() {
            self.entry("delete", "/mesh", None, None);
            return;
        }
        let mut section = Map::from_iter([("enable".to_owned(), true.into())]);
        for (key, option) in [
            ("accept-routes", "acceptRoutes"),
            ("ephemeral", "ephemeral"),
        ] {
            section.insert(key.into(), tailscale[option].clone());
        }
        for (key, option, otherwise) in [
            ("hostname", "hostname", inputs.host.hostname.as_str()),
            ("auth-key", "authKey", ""),
            ("control-url", "controlUrl", ""),
            ("exit-node", "exitNode", ""),
        ] {
            let given = [tailscale.text(option), otherwise];
            if let Some(given) = given.into_iter().find(|given| !given.is_empty()) {
                section.insert(key.into(), given.into());
            }
        }
        if let Some(dialer) = inputs.overrides.tailscale_dialer() {
            section.insert("dialer-proxy".into(), dialer.into());
        }
        self.replace("/mesh", json!({"tailscale": section}));
    }
}

/// None for one that goes to the tailnet while the user is in none.
pub(super) fn added_rule(rule: &Json, exits: &Json, tailscale: bool) -> Option<Json> {
    let target = rule["rule_target"].as_str();
    let exit = target.filter(|_| rule["custom_exit"] == 1);
    let mapped = exit.and_then(|exit| exits.get(exit)?.as_str());
    let goes_to = if rule["custom_exit"] == 1 {
        mapped
    } else {
        target
    };
    if goes_to == Some(TAILSCALE) && !tailscale {
        return None;
    }
    let Some(exit) = exit.filter(|_| mapped.is_none()) else {
        return Some(line(rule, mapped));
    };
    let mut item = Map::from_iter([("rule".to_owned(), matcher(rule).into())]);
    item.extend(default_exit(exit));
    let params = params(rule);
    if !params.is_empty() {
        item.insert("params".into(), params.into());
    }
    Some(item.into())
}

/// A mapped exit goes out as the bare name, which the Core's load refuses when
/// the profile lacks it. One left on default goes to a group of its name, else
/// to the source's last MATCH target.
fn default_exit(exit: &str) -> Map<String, Json> {
    Map::from_iter([
        ("outbound".to_owned(), json!([exit])),
        ("otherwise".to_owned(), "match".into()),
    ])
}

/// What a profile whose own DNS is not on resolves with.
fn default_dns() -> Json {
    json!({
        "enable": true,
        "enhanced-mode": "fake-ip",
        "fake-ip-range": "28.0.0.0/8",
        "fake-ip-filter": [
            "+.stun.*.*",
            "+.stun.*.*.*",
            "+.stun.*.*.*.*",
            "+.stun.*.*.*.*.*",
            "lens.l.google.com",
            "*.n.n.srv.nintendo.net",
            "+.stun.playstation.net",
            "xbox.*.*.microsoft.com",
            "*.*.xboxlive.com",
            "*.msftncsi.com",
            "*.msftconnecttest.com",
            "*.mcdn.bilivideo.cn",
            "WORKGROUP",
        ],
        "nameserver": [
            "223.5.5.5",
            "119.29.29.29",
            "8.8.4.4",
            "1.0.0.1",
            "system://",
        ],
    })
}

pub(crate) fn credentials(settings: &Settings) -> Vec<String> {
    let login = settings.network().group("authentication");
    let [name, password] = ["username", "password"].map(|key| login.text(key));
    let is_used = login["enable"] == true && !name.is_empty();
    is_used
        .then(|| format!("{name}:{password}"))
        .into_iter()
        .collect()
}

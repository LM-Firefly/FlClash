//! What only the app itself reads, by the models in `lib/models/config.dart`.

use serde_json::Value as Json;

use super::salvage::{Kind::*, Model};
use super::{BLANK, EMPTY, NONE, NULL};

pub(super) const REQUIRED: &str = "";

const FILTER: &Model = &[("label", Text, REQUIRED), ("regex", Text, REQUIRED)];

const SEGMENTS: &[&str] = &["connections", "http", "dns"];

const RECORD_FILTER: &Model = &[
    ("status", Text, NULL),
    ("order", Word(&["time", "total", "speed"]), "\"time\""),
    (
        "conditions",
        Models(&[
            ("field", Text, REQUIRED),
            ("value", Text, REQUIRED),
            ("excludes", Flag, "false"),
            ("match", Word(&["contains", "equals"]), "\"contains\""),
        ]),
        NONE,
    ),
    (
        "facets",
        Models(&[
            (
                "kind",
                Word(&[
                    "network",
                    "rule",
                    "mitm",
                    "app",
                    "proxy",
                    "level",
                    "type",
                    "initiator",
                    "cache",
                    "rcode",
                ]),
                REQUIRED,
            ),
            ("value", Text, REQUIRED),
        ]),
        NONE,
    ),
];

pub(super) const HOT_KEY: &Model = &[
    (
        "action",
        Word(&[
            "start",
            "view",
            "mode",
            "proxy",
            "tun",
            "ruleMode",
            "globalMode",
            "directMode",
            "delayTest",
            "updateProfiles",
            "copyEnv",
            "exit",
        ]),
        REQUIRED,
    ),
    ("key", Whole, NULL),
    (
        "modifiers",
        Words(&["alt", "capsLock", "control", "fn", "meta", "shift"]),
        NONE,
    ),
];

pub(super) const APP: &Model = &[
    ("locale", Text, NULL),
    ("dashboardWidgets", With(widgets), ALL_WIDGETS),
    (
        "dashboardSlots",
        With(slots),
        r#"["intranetIp", "profiles", "serviceStatus", "memoryInfo"]"#,
    ),
    (
        "dashboardSwitches",
        With(switches),
        r#"["systemProxy", "tun"]"#,
    ),
    ("statusCardStyle", Word(&["classic", "bloom"]), "\"bloom\""),
    ("statusCardExitAddress", Flag, "true"),
    ("memoryTrend", Flag, "false"),
    ("onlyStatisticsProxy", Flag, "false"),
    ("trafficStatistics", Flag, "true"),
    ("showNotificationStopAction", Flag, "true"),
    ("autoLaunch", Flag, "false"),
    ("silentLaunch", Flag, "false"),
    ("autoRun", Flag, "false"),
    ("openLogs", Flag, "false"),
    ("closeConnections", Flag, "true"),
    ("delayTestTimeout", Whole, "8000"),
    ("tabAnimation", Word(&["slide", "fade"]), "\"fade\""),
    ("floatingNavigationBar", Flag, "true"),
    ("autoCheckUpdate", Flag, "true"),
    ("updateChannel", Word(&["stable", "pre"]), "\"stable\""),
    ("sidebarExpanded", Flag, "true"),
    ("acceptedDisclaimerVersion", Whole, "0"),
    ("minimizeOnExit", Flag, "true"),
    ("hidden", Flag, "false"),
    ("developerMode", Flag, "false"),
    ("showTrayTitle", Flag, "true"),
    ("monochromeTrayIcon", Flag, "true"),
    ("checkCertificate", Flag, "true"),
    ("userAgents", Texts, USER_AGENTS),
    ("filters", Models(FILTER), FILTERS),
    ("hideIp", Flag, "false"),
    ("editorLineWrap", Flag, "false"),
    (
        "editorFontSize",
        Word(&["standard", "large", "extraLarge"]),
        "\"standard\"",
    ),
    ("serviceOrder", Texts, NONE),
    ("disabledServices", Texts, NONE),
    ("tableColumnWidths", Map(&Map(&Real)), EMPTY),
    ("usagePeriod", Word(&["day", "week", "month"]), "\"day\""),
    (
        "requestsView",
        Model(&[
            ("segment", Word(SEGMENTS), "\"connections\""),
            ("filters", NamedModels(SEGMENTS, RECORD_FILTER), EMPTY),
        ]),
        EMPTY,
    ),
];

pub(super) const USER_AGENTS: &str = r#"["clash-verge/v2.4.2", "ClashforWindows/0.19.23"]"#;

const FILTERS: &str = r#"[
    {"label": "Hong Kong", "regex": "(?i)🇭🇰|港|(?<![a-z])hk(?![a-z])|hong\\s*kong"},
    {"label": "Taiwan", "regex": "(?i)🇹🇼|台湾|台灣|台北|新北|彰化|(?<![a-z])tw(?![a-z])|taiwan"},
    {"label": "Japan", "regex": "(?i)🇯🇵|日本|东京|東京|大阪|埼玉|(?<![a-z])jp(?![a-z])|japan|tokyo|osaka"},
    {"label": "Singapore", "regex": "(?i)🇸🇬|新加坡|狮城|獅城|(?<![a-z])sg(?![a-z])|singapore"},
    {"label": "United States", "regex": "(?i)🇺🇸|美国|美國|美西|美东|美東|洛杉矶|圣何塞|西雅图|硅谷|纽约|(?<![a-z])usa?(?![a-z])|united\\s*states"},
    {"label": "South Korea", "regex": "(?i)🇰🇷|韩国|韓國|首尔|首爾|(?<![a-z])kr(?![a-z])|korea|seoul"},
    {"label": "United Kingdom", "regex": "(?i)🇬🇧|英国|英國|伦敦|倫敦|(?<![a-z])(uk|gb)(?![a-z])|united\\s*kingdom|britain|london"},
    {"label": "Remaining Traffic", "regex": "(?i)剩余|剩餘|已用|流量\\s*[:：]|traffic|remaining"},
    {"label": "Expiry Date", "regex": "(?i)到期|过期|過期|有效期|expir"},
    {"label": "Traffic Reset", "regex": "(?i)重置|reset"},
    {"label": "Website & Notices", "regex": "(?i)官网|官網|网址|網址|域名|公告|套餐|客服|群组|群組|频道|頻道|website|telegram|(?<![a-z])tg(?![a-z])"}
]"#;

pub(super) const THEME: &Model = &[
    ("primaryColor", Whole, NULL),
    ("primaryColors", Wholes, PRIMARY_COLORS),
    (
        "themeMode",
        Word(&["system", "light", "dark"]),
        "\"system\"",
    ),
    (
        "colorStyle",
        Word(&["vivid", "tinted", "soft", "monochrome"]),
        "\"vivid\"",
    ),
    ("pureBlack", Flag, "false"),
    ("sidebarBlur", Flag, "false"),
    ("filledPrefixIcons", Flag, "false"),
    ("listStyle", Word(&["divided", "segmented"]), "\"divided\""),
    (
        "liquidGlass",
        Word(&["none", "standard", "ultra"]),
        "\"none\"",
    ),
    (
        "textScale",
        Model(&[("enable", Flag, "false"), ("scale", Real, "1.0")]),
        EMPTY,
    ),
    ("systemFontFamily", Text, NULL),
    ("pageLight", Whole, NULL),
    ("pageDark", Whole, NULL),
];

/// A theme that is there without a color has none.
pub(super) const FIRST_THEME: &str = r#"{"primaryColor": 4294199367}"#;

/// `0xFFF44847` and the seven system colors.
pub(super) const PRIMARY_COLORS: &str = "[4294199367, 4278221567, 4291506400, 4294913365,
    4294937896, 4294953984, 4281648985, 4287532691]";

pub(super) const PROXIES: &Model = &[
    ("type", Word(&["tab", "list"]), "\"list\""),
    ("sortType", Word(&["none", "delay", "name"]), "\"none\""),
    (
        "layout",
        Word(&["loose", "standard", "tight"]),
        "\"standard\"",
    ),
    ("iconStyle", With(icon_style), "\"filled\""),
    ("cardType", With(card_type), "\"standard\""),
    ("hideTimeoutProxies", Flag, "false"),
];

pub(super) const WINDOW: &Model = &[
    ("width", Real, "0.0"),
    ("height", Real, "0.0"),
    ("top", Real, NULL),
    ("left", Real, NULL),
    ("scale", Real, NULL),
    ("maximized", Flag, "false"),
];

pub(super) const VPN: &Model = &[
    ("enable", Flag, "true"),
    ("systemProxy", Flag, "true"),
    ("ipv6", Flag, "false"),
    ("allowBypass", Flag, "true"),
    ("dnsHijacking", Flag, "false"),
    ("inet4Address", Text, BLANK),
    ("inet6Address", Text, BLANK),
    (
        "accessControlProps",
        Model(&[
            ("enable", Flag, "false"),
            (
                "mode",
                Word(&["acceptSelected", "rejectSelected"]),
                "\"rejectSelected\"",
            ),
            ("acceptList", Texts, NONE),
            ("rejectList", Texts, NONE),
            ("sort", Word(&["none", "name", "time"]), "\"none\""),
            ("isFilterSystemApp", Flag, "true"),
            ("isFilterNonInternetApp", Flag, "true"),
        ]),
        EMPTY,
    ),
];

pub(super) const WEB_DAV: &Model = &[
    ("uri", Text, REQUIRED),
    ("user", Text, REQUIRED),
    ("password", Secret, BLANK),
    ("fileName", Text, "\"backup.zip\""),
];

pub(super) const BYPASSED: &str = r#"[
    "*zhihu.com", "*zhimg.com", "*jd.com", "100ime-iat-api.xfyun.cn", "*360buyimg.com",
    "localhost", "*.local", "127.*", "10.*", "172.16.*", "172.17.*", "172.18.*", "172.19.*",
    "172.20.*", "172.21.*", "172.22.*", "172.23.*", "172.24.*", "172.25.*", "172.26.*",
    "172.27.*", "172.28.*", "172.29.*", "172.30.*", "172.31.*", "192.168.*"
]"#;

/// `%mixed-port%` is replaced when the script is served.
pub(super) const PAC_SCRIPT: &str = r#""function FindProxyForURL(url, host) {\n  if (isPlainHostName(host)) {\n    return \"DIRECT\";\n  }\n  return \"PROXY 127.0.0.1:%mixed-port%; SOCKS5 127.0.0.1:%mixed-port%; DIRECT\";\n}\n""#;

const WIDGETS: &[&str] = &[
    "currentOutbound",
    "networkSpeed",
    "outboundMode",
    "vpnButton",
    "networkTakeover",
    "tailscale",
    "httpsDecryption",
    "httpCapture",
    "trafficStatistics",
    "serviceStatus",
    "profiles",
    "proxyGroups",
    "connectionStats",
    "intranetIp",
    "memoryInfo",
    "usageToday",
];

const ALL_WIDGETS: &str = r#"[
    "currentOutbound", "networkSpeed", "outboundMode", "vpnButton", "networkTakeover",
    "intranetIp", "serviceStatus", "profiles", "proxyGroups", "connectionStats"
]"#;

/// Control and Alt with V, S, M, P and D. AltGr is both on Windows, where a
/// letter would then fire while the user types.
pub(super) const HOT_KEYS: &str = r#"[
    {"action": "view", "key": 458777, "modifiers": ["control", "alt"]},
    {"action": "start", "key": 458774, "modifiers": ["control", "alt"]},
    {"action": "mode", "key": 458768, "modifiers": ["control", "alt"]},
    {"action": "proxy", "key": 458771, "modifiers": ["control", "alt"]},
    {"action": "delayTest", "key": 458759, "modifiers": ["control", "alt"]}
]"#;

const PHONE_WIDGETS: &str = r#"[
    "currentOutbound", "networkSpeed", "outboundMode", "profiles", "proxyGroups"
]"#;

/// What a new install of this platform starts with.
pub(super) const OWN_WIDGETS: &str = if cfg!(desktop) {
    ALL_WIDGETS
} else {
    PHONE_WIDGETS
};

const FIRST_WIDGETS: [&str; 7] = [
    "networkSpeed",
    "systemProxyButton",
    "tunButton",
    "outboundMode",
    "networkDetection",
    "trafficUsage",
    "intranetIp",
];

fn widget(name: &Json) -> Option<&'static str> {
    let name = name.as_str()?;
    let now = match name {
        "networkDetection" => "intranetIp",
        "outboundModeV2" => "outboundMode",
        "systemProxyButton" | "tunButton" => "networkTakeover",
        "connections" | "requests" | "dnsQueries" => "connectionStats",
        "trafficUsage" => "networkSpeed",
        name => name,
    };
    WIDGETS.iter().find(|widget| **widget == now).copied()
}

fn distinct(names: impl Iterator<Item = &'static str>) -> Vec<&'static str> {
    let mut found = vec![];
    for name in names {
        if !found.contains(&name) {
            found.push(name);
        }
    }
    found
}

/// The outbound card cannot be removed, so a list without it predates it.
fn widgets(value: &Json) -> Option<Json> {
    let given = value.as_array()?;
    let kept = given.iter().filter_map(widget);
    if given.contains(&"currentOutbound".into()) {
        return Some(distinct(kept).into());
    }
    let mut first: Vec<_> = given.iter().map(first_name).collect();
    first.sort_by_key(ToString::to_string);
    first.dedup();
    let untouched = first.len() == FIRST_WIDGETS.len()
        && FIRST_WIDGETS
            .iter()
            .all(|it| first.contains(&Json::from(*it)));
    let kept = distinct(std::iter::once("currentOutbound").chain(kept));
    let retired = |name: &Json| {
        ["runTime", "overrideDnsButton", "overrideNtpButton"].contains(&name.as_str().unwrap_or(""))
    };
    let unknown = kept.len() == 1 && !given.iter().all(retired);
    if untouched || unknown {
        return serde_json::from_str(OWN_WIDGETS).ok();
    }
    Some(kept.into())
}

fn first_name(name: &Json) -> Json {
    match name.as_str() {
        Some("outboundModeV2") => "outboundMode".into(),
        _ => name.clone(),
    }
}

/// The grid has no hole to leave, so the rest fill it.
fn slots(value: &Json) -> Option<Json> {
    const SLOTS: [&str; 5] = [
        "intranetIp",
        "profiles",
        "serviceStatus",
        "memoryInfo",
        "usageToday",
    ];
    let given = value.as_array()?.iter();
    let given = given.filter_map(|name| SLOTS.into_iter().find(|slot| name == slot));
    let mut slots = distinct(given.chain(SLOTS));
    slots.truncate(4);
    Some(slots.into())
}

fn switches(value: &Json) -> Option<Json> {
    const SWITCHES: [&str; 6] = [
        "systemProxy",
        "tun",
        "tailscale",
        "httpsDecryption",
        "httpCapture",
        "trafficStatistics",
    ];
    let given = value.as_array()?.iter();
    let given = given.filter_map(|name| SWITCHES.into_iter().find(|it| name == it));
    let mut switches = distinct(given.chain(["systemProxy", "tun"]));
    switches.truncate(2);
    Some(switches.into())
}

fn icon_style(value: &Json) -> Option<Json> {
    Some(match value.as_str() {
        Some("plain" | "icon") => "plain".into(),
        Some("hidden" | "none") => "hidden".into(),
        _ => "filled".into(),
    })
}

fn card_type(value: &Json) -> Option<Json> {
    Some(match value.as_str() {
        Some("loose" | "expand") => "loose".into(),
        Some("compact" | "min") => "compact".into(),
        _ => "standard".into(),
    })
}

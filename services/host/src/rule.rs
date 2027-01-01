use concord_config::rule::split_rule;

use crate::label::trim;

/// `RuleAction` in `lib/enum/enum.dart`, by the name the database stores. A
/// rule's text spells it with dashes.
pub(crate) const ACTIONS: [&str; 40] = [
    "DOMAIN",
    "DOMAIN_SUFFIX",
    "DOMAIN_KEYWORD",
    "DOMAIN_REGEX",
    "DOMAIN_WILDCARD",
    "GEOSITE",
    "IP_CIDR",
    "IP_CIDR6",
    "IP_SUFFIX",
    "IP_ASN",
    "GEOIP",
    "SRC_GEOIP",
    "SRC_IP_ASN",
    "SRC_IP_CIDR",
    "SRC_IP_SUFFIX",
    "DST_PORT",
    "SRC_PORT",
    "IN_PORT",
    "IN_TYPE",
    "IN_USER",
    "IN_NAME",
    "REMATCH_NAME",
    "PROCESS_PATH",
    "PROCESS_PATH_REGEX",
    "PROCESS_PATH_WILDCARD",
    "PROCESS_NAME",
    "PROCESS_NAME_REGEX",
    "PROCESS_NAME_WILDCARD",
    "UID",
    "NETWORK",
    "DSCP",
    "URL_REGEX",
    "USER_AGENT",
    "SCRIPT",
    "RULE_SET",
    "AND",
    "OR",
    "NOT",
    "SUB_RULE",
    "MATCH",
];

pub(crate) const HAS_PARAMS: [&str; 6] = [
    "GEOIP",
    "IP_ASN",
    "IP_CIDR",
    "IP_CIDR6",
    "IP_SUFFIX",
    "RULE_SET",
];

pub(crate) const NESTS_RULES: [&str; 4] = ["AND", "OR", "NOT", "SUB_RULE"];

#[derive(Debug, Default, PartialEq)]
pub(crate) struct Rule {
    pub action: &'static str,
    pub content: Option<String>,
    pub target: Option<String>,
    pub provider: Option<String>,
    pub sub_rule: Option<String>,
    pub no_resolve: bool,
    pub src: bool,
}

/// Reads a rule's text the way `Rule.parse` in `lib/models/clash_config.dart`
/// does, with the fields the Core splits it into. The app trims more than the
/// spaces the Core does, which decides the type and so how the rest is split.
pub(crate) fn parse(text: &str) -> Rule {
    let (kind, rest) = text.split_at(text.find(',').unwrap_or(text.len()));
    let line = format!("{}{rest}", trim(kind));
    let parts = split_rule(&line, true);
    if parts.kind.is_empty() {
        return Rule {
            action: "DOMAIN",
            target: Some("DIRECT".into()),
            ..Rule::default()
        };
    }
    let action = ACTIONS
        .into_iter()
        .find(|action| action.replace('_', "-") == parts.kind)
        .unwrap_or("DOMAIN");
    let filled = |text: &str| {
        let text = text.split(',').map(trim).collect::<Vec<_>>().join(",");
        (!text.is_empty()).then_some(text)
    };
    let payload = match parts.quoted {
        true => Some(format!("\"{}\"", parts.payload)),
        false => filled(&parts.payload),
    };
    let target = filled(parts.target);
    let (provider, content) = match action {
        "RULE_SET" => (payload, None),
        _ => (None, payload),
    };
    let (sub_rule, target) = match action {
        "SUB_RULE" => (target, None),
        _ => (None, target),
    };
    let has = |param: &str| parts.params.iter().any(|given| trim(given) == param);
    Rule {
        action,
        content,
        target,
        provider,
        sub_rule,
        no_resolve: has("no-resolve"),
        src: has("src"),
    }
}

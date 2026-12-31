//! A custom profile's proxies, groups and rules, as its recipe patches them.

use std::collections::{HashMap, HashSet};
use std::path::Path;

use concord_config::yaml::write_map;
use serde_json::{json, Map, Value as Json};

use super::dials::{looping, Members};
use super::overrides::{group_options, provider_definition, texts, Overrides};
use super::HostKind;
use crate::files::{profile_entries, resolve, rule_set_entry};
use crate::label::unique;
use crate::proxies::name;
use crate::proxy_providers;
use crate::references::{
    matched_names, nested_rule_sets, Change, Fate, SERVER_POLICIES, SNIFFER_LISTS,
};
use crate::rule::{self, HAS_PARAMS, NESTS_RULES};

#[derive(Default)]
pub(super) struct Custom {
    pub rules: Vec<Json>,
    pub groups: Vec<Json>,
    pub rule_sets: Vec<Json>,
    pub proxies: Vec<Json>,
    pub dials: Vec<Json>,
    /// The profiles that serve as providers, by label.
    pub providers: Map<String, Json>,
}

pub(crate) fn text<'a>(row: &'a Json, column: &str) -> &'a str {
    row[column].as_str().unwrap_or_default()
}

pub(crate) fn id(row: &Json) -> i64 {
    row["id"].as_i64().expect("an id is an integer")
}

impl Custom {
    /// The rule sets the profile uses, which its config must declare: the Core
    /// refuses all of one that names a set it lacks.
    pub fn used_rule_sets(&self, overrides: &Overrides) -> Vec<&Json> {
        let used = named_rule_sets(&self.rules, overrides);
        let sets = self.rule_sets.iter();
        sets.filter(|set| used.contains(text(set, "label")))
            .collect()
    }

    /// Those the config declares, in the order of the profiles they take from.
    pub fn used_providers<'a>(&'a self, overrides: &'a Overrides) -> Vec<(&'a str, &'a Json)> {
        let entries = overrides.section(proxy_providers::ENTRIES);
        let written = proxy_providers::written(entries, &self.groups);
        let configs = self.providers.iter();
        let used = configs.flat_map(|(label, id)| {
            let written = written.iter();
            let from = written.filter(move |provider| provider.source == label);
            from.map(move |provider| (provider.name, id))
        });
        used.collect()
    }

    pub fn provided<'a>(
        &'a self,
        overrides: &'a Overrides,
    ) -> Vec<(&'a str, &'a Json, Map<String, Json>)> {
        let used = self.used_providers(overrides).into_iter();
        let used = used.map(|(name, id)| {
            let options = overrides.provider(name);
            (
                name,
                id,
                options.map(provider_definition).unwrap_or_default(),
            )
        });
        used.collect()
    }

    /// New names for the providers the Core refuses beside a group of the same one.
    fn renamed_providers(&self, overrides: &Overrides) -> HashMap<String, String> {
        let used = self.used_providers(overrides);
        let groups = self.groups.iter();
        let named = groups.clone().map(|group| text(group, "name"));
        let named = named.chain(used.iter().map(|(name, _)| *name));
        let mut taken: HashSet<_> = named.map(str::to_owned).collect();
        let mut renamed = HashMap::new();
        for (name, _) in used {
            let clashes = |group: &Json| {
                let takes_proxies = texts(&group["proxies"]).next().is_some()
                    || group_options(&group["definition"])["include-all-proxies"] == true;
                text(group, "name") == name && takes_proxies
            };
            if name == "default" || groups.clone().any(clashes) {
                let free = unique(name, name, &taken);
                taken.insert(free.clone());
                renamed.insert(name.to_owned(), free);
            }
        }
        renamed
    }

    pub fn yaml(
        &self,
        home: &Path,
        kind: HostKind,
        overrides: &Overrides,
        rule_sets: &[&Json],
        warnings: &mut Vec<String>,
    ) -> String {
        let mut source = self.source(overrides, warnings);
        let renamed = Change::Renames(&self.renamed_providers(overrides));
        let groups = source.get_mut("proxy-groups").and_then(Json::as_array_mut);
        for group in groups.into_iter().flatten() {
            renamed.list(group.get_mut("use"));
            renamed.keys(group.get_mut("use-position"));
        }
        let providers = self.provided(overrides).into_iter();
        let providers = providers.map(|(name, id, definition)| {
            let [config, _] = profile_entries(id.as_i64().expect("an id is an integer"));
            let mut provider = Map::from_iter([
                ("type".to_owned(), "file".into()),
                ("path".to_owned(), path(home, &config)),
            ]);
            provider.extend(definition);
            let name = match renamed.of(name) {
                Fate::Becomes(free) => free,
                _ => name,
            };
            (name.to_owned(), Json::from(provider))
        });
        let providers: Map<_, _> = providers.collect();
        if !providers.is_empty() {
            source.insert("proxy-providers".into(), providers.into());
        }
        let sets = rule_sets.iter().map(|set| {
            let label = text(set, "label").to_owned();
            (label, rule_set(home, kind, set))
        });
        let sets: Map<_, _> = sets.collect();
        if !sets.is_empty() {
            source.insert("rule-providers".into(), sets.into());
        }
        let mut written = String::new();
        write_map(&mut written, &source);
        written
    }

    pub fn source(&self, overrides: &Overrides, warnings: &mut Vec<String>) -> Map<String, Json> {
        let options: Vec<_> = self
            .groups
            .iter()
            .map(|group| group_options(&group["definition"]))
            .collect();
        let groups: Vec<_> = self.groups.iter().zip(&options).collect();
        let mut source = Map::new();
        let proxies = self.app_proxies(&groups, overrides, warnings);
        source.insert("proxies".into(), proxies.into());
        if !groups.is_empty() {
            let groups = groups.iter().map(|(row, options)| group(row, options));
            source.insert("proxy-groups".into(), groups.collect());
        }
        let rules = self.rules.iter().map(|rule| line(rule, None));
        source.insert("rules".into(), rules.collect());
        source
    }

    /// The profile's own and those its groups, rules, dialers or settings name.
    pub fn named_proxies(&self, overrides: &Overrides) -> impl Iterator<Item = &Json> {
        let groups = self.groups.iter();
        let members = groups.flat_map(|group| texts(&group["proxies"]));
        let mut named: HashSet<_> = members.map(str::to_owned).collect();
        let own = overrides.profile_proxies();
        let groups: HashSet<_> = self
            .groups
            .iter()
            .map(|group| text(group, "name"))
            .collect();
        let rules = self.rules.iter();
        let rules = rules.filter(|rule| text(rule, "rule_action") != "SUB_RULE");
        let targets = rules.map(|rule| text(rule, "rule_target").to_owned());
        let targets = targets.chain(overrides.dns_outbounds());
        let targets = targets.chain(overrides.tailscale_dialer().map(str::to_owned));
        let targets = targets.chain(overrides.ntp_dialer());
        let options = self
            .groups
            .iter()
            .map(|group| group_options(&group["definition"]));
        let targets = targets.chain(options.map(|it| text(&it, "empty-fallback").to_owned()));
        named.extend(targets.filter(|name| !groups.contains(name.as_str())));
        let dials = self.dials.iter();
        let dials = dials.map(|dial| (dial["proxy_id"].as_i64(), text(dial, "target")));
        let dials: HashMap<_, _> = dials.collect();
        let proxies = self.proxies.iter();
        let proxies: Vec<_> = proxies
            .map(|proxy| (name(&proxy["definition"]), proxy))
            .collect();
        let is_named = move |named: &HashSet<String>, name: &str, proxy: &Json| {
            named.contains(name) || own.contains(&id(proxy))
        };
        loop {
            let sent = proxies
                .iter()
                .filter(|(name, proxy)| is_named(&named, name, proxy));
            let fronts = sent.filter_map(|(_, proxy)| dials.get(&proxy["id"].as_i64()));
            let fronts = fronts.filter(|name| !groups.contains(*name) && !named.contains(**name));
            let fronts: Vec<_> = fronts.map(|name| (*name).to_owned()).collect();
            if fronts.is_empty() {
                break;
            }
            named.extend(fronts);
        }
        let sent = proxies.into_iter();
        sent.filter(move |(name, proxy)| is_named(&named, name, proxy))
            .map(|(_, proxy)| proxy)
    }

    /// A dialer that leads back to its proxy is left out:
    /// the Core would follow that loop on every dial.
    fn app_proxies(
        &self,
        groups: &[(&Json, &Json)],
        overrides: &Overrides,
        warnings: &mut Vec<String>,
    ) -> Vec<Json> {
        let dials = self.dials.iter();
        let dials = dials.map(|dial| (dial["proxy_id"].as_i64(), text(dial, "target")));
        let dials: HashMap<_, _> = dials.collect();
        let proxies: Vec<_> = self
            .named_proxies(overrides)
            .map(|proxy| (name(&proxy["definition"]), proxy))
            .collect();
        let mut dialers = HashMap::new();
        for (name, proxy) in &proxies {
            if let Some(target) = dials.get(&proxy["id"].as_i64()) {
                dialers.insert(name.as_str(), *target);
            }
        }
        let members: Vec<_> = groups
            .iter()
            .map(|(row, options)| Members {
                name: text(row, "name"),
                proxies: &row["proxies"],
                takes_every_proxy: options["include-all-proxies"] == true
                    && ["filter", "exclude-filter", "exclude-type"]
                        .iter()
                        .all(|key| text(options, key).is_empty()),
            })
            .collect();
        let looping = looping(&members, &dialers);
        let sent = proxies.iter().map(|(name, proxy)| {
            let mut definition = proxy["definition"].as_object().cloned().unwrap_or_default();
            match dialers.get(name.as_str()) {
                Some(dialer) if !looping.contains(name.as_str()) => {
                    definition.insert("dialer-proxy".into(), (*dialer).into());
                }
                dialer => {
                    warnings.extend(dialer.map(|dialer| {
                        format!("Dropped the dialer of {name}: {dialer} leads back to it")
                    }));
                    definition.shift_remove("dialer-proxy");
                }
            }
            definition.into()
        });
        sent.collect()
    }
}

pub(super) fn path(home: &Path, entry: &str) -> Json {
    resolve(home, entry).display().to_string().into()
}

/// The Core retries a failed download only where there is an interval, which
/// is also the longest it waits.
fn rule_set(home: &Path, kind: HostKind, set: &Json) -> Json {
    const DAY: u32 = 24 * 60 * 60;
    let url = text(set, "url");
    let entry = rule_set_entry(id(set), url);
    let path = path(home, &entry);
    let is_absent = !url.is_empty() && !resolve(home, &entry).exists();
    if is_absent && kind.leaves_rule_sets_to_core() {
        return json!({"type": "http", "url": url, "path": path, "interval": DAY});
    }
    json!({"type": "file", "path": path})
}

/// Only what the Core reads for the group's type.
fn group(row: &Json, options: &Json) -> Json {
    let kind = text(row, "type");
    let mut group = Map::from_iter([
        ("name".to_owned(), row["name"].clone()),
        ("type".to_owned(), kind.into()),
    ]);
    let filled = |value: &Json| match value {
        Json::Null => false,
        Json::String(text) => !text.is_empty(),
        Json::Array(list) => !list.is_empty(),
        _ => true,
    };
    for column in ["proxies", "use"] {
        if filled(&row[column]) {
            group.insert(column.into(), row[column].clone());
        }
    }
    let positions = use_positions(row, options);
    if !positions.is_empty() {
        group.insert("use-position".into(), positions.into());
    }
    let balances = kind == "load-balance";
    for (key, applies) in [
        ("url", true),
        ("interval", true),
        ("timeout", true),
        ("max-failed-times", true),
        ("empty-fallback", true),
        ("lazy", true),
        ("disable-udp", true),
        ("filter", true),
        ("exclude-filter", true),
        ("exclude-type", true),
        ("expected-status", true),
        (
            "include-all-proxies",
            options["include-all-proxies"] == true,
        ),
        (
            "include-all-providers",
            options["include-all-providers"] == true,
        ),
        ("hidden", true),
        ("icon", true),
        ("tolerance", ["url-test", "smart"].contains(&kind)),
        ("policy-priority", kind == "smart"),
        ("default-selected", kind == "select"),
        ("strategy", balances),
        // The Core refuses a round-robin group that sets one.
        ("hash-key", balances && options["strategy"] != "round-robin"),
    ] {
        if applies && filled(&options[key]) {
            group.insert(key.into(), options[key].clone());
        }
    }
    group.into()
}

/// Without the providers the Core would list last anyway.
fn use_positions(row: &Json, options: &Json) -> Map<String, Json> {
    let count = row["proxies"].as_array().map_or(0, Vec::len) as i64;
    let positions = &options["use-position"];
    let taken: Vec<&str> = if options["include-all-providers"] == true {
        let named = positions.as_object().into_iter().flatten();
        named.map(|(name, _)| name.as_str()).collect()
    } else {
        texts(&row["use"]).collect()
    };
    let used = taken.into_iter().filter_map(|name| {
        let position = positions.get(name)?.as_i64()?;
        (count > 0 && position < count).then(|| (name.to_owned(), position.max(0).into()))
    });
    used.collect()
}

/// A rule as the Core parses it, going to `target` instead of its own when given.
pub(crate) fn line(rule: &Json, target: Option<&str>) -> Json {
    let target = match text(rule, "rule_action") {
        "SUB_RULE" => text(rule, "sub_rule"),
        _ => target.unwrap_or(text(rule, "rule_target")),
    };
    let matcher = matcher(rule);
    let mut line = vec![matcher.as_str()];
    if !target.is_empty() {
        line.push(target);
    }
    line.extend(params(rule));
    line.join(",").into()
}

pub(crate) fn matcher(rule: &Json) -> String {
    let action = text(rule, "rule_action");
    let content = match action {
        "MATCH" => "",
        "RULE_SET" => text(rule, "rule_provider"),
        _ => text(rule, "content"),
    };
    let action = action.replace('_', "-");
    match content {
        "" => action,
        content => format!("{action},{content}"),
    }
}

pub(super) fn params(rule: &Json) -> Vec<&'static str> {
    if !HAS_PARAMS.contains(&text(rule, "rule_action")) {
        return vec![];
    }
    let params = [("src", "src"), ("no_resolve", "no-resolve")];
    let given = params.into_iter().filter(|(column, _)| rule[*column] == 1);
    given.map(|(_, param)| param).collect()
}

/// Those a custom profile's rules and overrides name.
pub(crate) fn named_rule_sets(rules: &[Json], overrides: &Overrides) -> HashSet<String> {
    let mut named: HashSet<_> = override_rule_sets(overrides).into_iter().collect();
    for rule in rules {
        let (action, content) = (text(rule, "rule_action"), text(rule, "content"));
        if action == "RULE_SET" {
            named.extend(rule["rule_provider"].as_str().map(str::to_owned));
        } else if NESTS_RULES.contains(&action) {
            named.extend(nested_rule_sets(content).map(str::to_owned));
        }
    }
    named
}

pub(crate) fn override_rule_sets(overrides: &Overrides) -> Vec<String> {
    let mut used = vec![];
    let dns = overrides.section("dns");
    for policy in SERVER_POLICIES {
        if overrides.picks("dns", policy) {
            let domains = dns[policy].as_object().into_iter().flatten();
            used.extend(domains.flat_map(|(domain, _)| matched_sets(domain, true)));
        }
    }
    let as_rules =
        overrides.picks("dns", "fake-ip-filter-mode") && dns["fake-ip-filter-mode"] == "rule";
    if overrides.picks("dns", "fake-ip-filter") {
        let entries = texts(&dns["fake-ip-filter"]);
        used.extend(entries.flat_map(|entry| filter_sets(entry, as_rules)));
    }
    for list in SNIFFER_LISTS {
        if overrides.picks("sniffer", list) {
            let entries = texts(&overrides.section("sniffer")[list]);
            used.extend(entries.flat_map(|entry| matched_sets(entry, false)));
        }
    }
    used
}

/// Those an entry of `fake-ip-filter` names.
pub(crate) fn filter_sets(entry: &str, as_rules: bool) -> Vec<String> {
    if !as_rules {
        return matched_sets(entry, false);
    }
    let rule = rule::parse(entry);
    let mut used: Vec<_> = rule.provider.into_iter().collect();
    if NESTS_RULES.contains(&rule.action) {
        let content = rule.content.unwrap_or_default();
        used.extend(nested_rule_sets(&content).map(str::to_owned));
    }
    used
}

pub(crate) fn matched_sets(entry: &str, policy: bool) -> Vec<String> {
    let names = matched_names(entry, policy).map(|[_, names, _]| names.split(','));
    names.into_iter().flatten().map(str::to_owned).collect()
}

use std::collections::HashMap;

use rusqlite::Connection;
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};

use crate::files::Changes;
use crate::list::{self, Owner};
use crate::recipe::{filter_sets, matched_sets, split, texts, Overrides};
use crate::record::{Create, Edit, Update};
use crate::references::{server_outbounds, Change, SERVER_LISTS, SERVER_POLICIES, SNIFFER_LISTS};
use crate::schema::RULES;
use crate::settings::{DNS_KEYS, SNIFFER_KEYS};
use crate::{groups, profiles, proxies, rule_sets, Result};

type Row = Map<String, Json>;
type Names = HashMap<String, String>;

/// What others need, and a filter with the mode that says how to read it.
const FIRST: [&[&str]; 3] = [
    &["proxy-server-nameserver"],
    &["enhanced-mode"],
    &["fake-ip-filter", "fake-ip-filter-mode"],
];

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Import {
    profile: i64,
    /// Only what the file brings. The profile keeps the rest of its own.
    overrides: Row,
    /// What the file's names became. Its DNS and sniffer still have the old
    /// ones, and a name in neither map is of nothing that was imported.
    outbound_names: Names,
    rule_set_names: Names,
    groups: Option<Vec<Row>>,
    rules: Option<Vec<Row>>,
    subscriptions: Vec<Row>,
    rule_sets: Vec<Row>,
    proxies: Vec<Row>,
}

pub(crate) fn run(tx: &Connection, files: &mut Changes, import: Import) -> Result<Vec<String>> {
    let id = import.profile;
    let mut sections = Sections {
        overrides: import.overrides,
        skipped: vec![],
    };
    sections.follow(&import.outbound_names, &import.rule_set_names);
    let Sections { overrides, skipped } = sections;
    let set = overrides.into_iter();
    let edit = Edit {
        expect: Map::new(),
        set: set
            .map(|(key, value)| (format!("overrides/{key}"), value))
            .collect(),
        unset: vec![],
    };
    let file = None;
    profiles::update(tx, files, Update { id, edit, file })?;
    for row in import.subscriptions {
        profiles::insert(tx, files, Create { row, file: None })?;
    }
    let sets = import.rule_sets.into_iter();
    let sets = sets.map(|row| Create { row, file: None }).collect();
    rule_sets::create_all(tx, files, sets)?;
    proxies::append(tx, import.proxies)?;
    if let Some(groups) = import.groups {
        groups::replace(tx, id, &groups)?;
        proxies::undial(tx, id)?;
    }
    if let Some(rules) = import.rules {
        list::replace(tx, &RULES, Owner::Profile(id), &rules)?;
    }
    Ok(skipped)
}

struct Sections {
    overrides: Row,
    skipped: Vec<String>,
}

impl Sections {
    /// An entry that names what was not imported goes whole: a DNS server
    /// without its outbound would be asked directly.
    fn follow(&mut self, outbounds: &Names, sets: &Names) {
        let to_outbounds = Change::Renames(outbounds);
        let to_sets = Change::Renames(sets);
        let server = |entry: &str| {
            followed(
                outbounds,
                entry,
                to_outbounds.server(entry),
                server_outbounds,
            )
        };
        let in_policy = |entry: &str| {
            let splits_back = |to: &String| split(&format!("{to}, {to}")) == json!([to, to]);
            server(entry).filter(splits_back)
        };
        let matcher = |entry: &str, policy: bool| {
            let renamed = to_sets.matcher(entry, policy);
            followed(sets, entry, renamed, |entry| matched_sets(entry, policy))
        };
        let dns = self.overrides.get("dns");
        let as_rules = dns.is_some_and(|dns| dns["fake-ip-filter-mode"] == "rule");
        for list in SERVER_LISTS {
            self.list("dns", list, server);
        }
        for policy in SERVER_POLICIES {
            self.policy(policy, |domain| matcher(domain, true), in_policy);
        }
        self.list("dns", "fake-ip-filter", |entry| {
            let used = |entry: &str| filter_sets(entry, as_rules);
            followed(sets, entry, to_sets.filter(entry), used)
        });
        for list in SNIFFER_LISTS {
            self.list("sniffer", list, |entry| matcher(entry, false));
        }
        self.settle("dns", DNS_KEYS, Overrides::dns_loads);
        self.settle("sniffer", SNIFFER_KEYS, Overrides::sniffer_loads);
    }

    /// Takes the fields one after another, without those the Core refuses.
    fn settle(&mut self, section: &str, known: &[&str], loads: fn(&Overrides) -> bool) {
        let brought = known.iter().filter(|key| self.picks(section, key));
        let brought: Vec<_> = brought.copied().collect();
        let mut kept = vec![];
        let first = FIRST.concat();
        let alone = known.iter().filter(|key| !first.contains(key));
        for fields in FIRST.into_iter().chain(alone.map(std::slice::from_ref)) {
            let fields = fields.iter().copied().filter(|key| brought.contains(key));
            let fields: Vec<_> = fields.collect();
            if fields.is_empty() {
                continue;
            }
            let tried = [kept.as_slice(), &fields].concat();
            self.overrides.insert(keys_of(section), json!(tried));
            let is_whole = fields.iter().all(|key| {
                let row = self.row(section, key);
                row.is_some_and(|(row, field)| row.contains_key(field))
            });
            if is_whole && loads(&Overrides::own(&json!(self.overrides))) {
                kept = tried;
                continue;
            }
            for key in fields {
                if self.take(section, key).is_some() {
                    self.skipped.push(format!("{section}.{key}"));
                }
            }
        }
        self.overrides.insert(keys_of(section), json!(kept));
        if kept.is_empty() {
            self.overrides.shift_remove(&keys_of(section));
            self.overrides.shift_remove(section);
        }
    }

    fn picks(&self, section: &str, key: &str) -> bool {
        let keys = self.overrides.get(&keys_of(section));
        keys.is_some_and(|keys| texts(keys).any(|picked| picked == key))
    }

    fn row<'a>(&mut self, section: &str, key: &'a str) -> Option<(&mut Row, &'a str)> {
        let section = self.overrides.get_mut(section)?;
        let (row, field) = match key.split_once('.') {
            Some((parent, field)) => (section.get_mut(parent)?, field),
            None => (section, key),
        };
        Some((row.as_object_mut()?, field))
    }

    fn take(&mut self, section: &str, key: &str) -> Option<Json> {
        let is_picked = self.picks(section, key);
        let (row, field) = self.row(section, key).filter(|_| is_picked)?;
        row.shift_remove(field)
    }

    fn list(&mut self, section: &str, key: &str, renamed: impl Fn(&str) -> Option<String>) {
        let Some(entries) = self.take(section, key) else {
            return;
        };
        let mut kept = vec![];
        for entry in texts(&entries) {
            match renamed(entry) {
                Some(entry) => kept.push(entry),
                None => self.skipped.push(format!("{section}.{key}: {entry}")),
            }
        }
        if !kept.is_empty() || entries == json!([]) {
            self.overrides[section][key] = kept.into();
        }
    }

    fn policy(
        &mut self,
        key: &str,
        domain: impl Fn(&str) -> Option<String>,
        server: impl Fn(&str) -> Option<String>,
    ) {
        let Some(policy) = self.take("dns", key) else {
            return;
        };
        let mut kept = Map::new();
        for (from, servers) in policy.as_object().into_iter().flatten() {
            let to = domain(from).filter(|to| !kept.contains_key(to));
            let Some(to) = to else {
                self.skipped.push(format!("dns.{key}: {from}"));
                continue;
            };
            let mut left = vec![];
            for text in servers.as_str().unwrap_or_default().split(", ") {
                match server(text) {
                    Some(server) => left.push(server),
                    None => self.skipped.push(format!("dns.{key}: {from}: {text}")),
                }
            }
            if !left.is_empty() {
                kept.insert(to, left.join(", ").into());
            }
        }
        if !kept.is_empty() || policy == json!({}) {
            self.overrides["dns"][key] = kept.into();
        }
    }
}

fn keys_of(section: &str) -> String {
    format!("{section}-override-keys")
}

/// `renamed`, when each name in `entry` is of something imported and reads back
/// as what it became.
fn followed(
    names: &Names,
    entry: &str,
    renamed: String,
    used: impl Fn(&str) -> Vec<String>,
) -> Option<String> {
    let used_before = used(entry);
    let to: Option<Vec<_>> = used_before
        .iter()
        .map(|name| names.get(name).cloned())
        .collect();
    (to? == used(&renamed)).then_some(renamed)
}

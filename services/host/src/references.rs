use std::borrow::Cow;
use std::collections::{BTreeSet, HashMap};
use std::sync::LazyLock;

use percent_encoding::percent_decode_str;
use regex::{Captures, Regex};
use rusqlite::types::Value;
use serde_json::{Map, Value as Json};

use crate::record::Record;
use crate::Result;

pub(crate) const SERVER_LISTS: [&str; 5] = [
    "default-nameserver",
    "nameserver",
    "fallback",
    "proxy-server-nameserver",
    "direct-nameserver",
];

pub(crate) const SERVER_POLICIES: [&str; 2] =
    ["nameserver-policy", "proxy-server-nameserver-policy"];

pub(crate) const SNIFFER_LISTS: [&str; 4] = [
    "force-domain",
    "skip-domain",
    "skip-src-address",
    "skip-dst-address",
];

/// A name another row or setting may still be spelling the old way.
#[derive(Clone, Copy)]
pub(crate) struct Rename<'a> {
    pub from: &'a str,
    pub to: &'a str,
}

impl Rename<'_> {
    fn of(&self, name: &str) -> Option<&str> {
        (name == self.from).then_some(self.to)
    }
}

pub(crate) enum Change<'a> {
    Rename(Rename<'a>),
    /// Each name at once, so that one becoming another's old name stops there.
    Renames(&'a HashMap<String, String>),
    Remove(&'a BTreeSet<String>),
}

#[derive(PartialEq)]
pub(crate) enum Fate<'a> {
    Stays,
    Becomes(&'a str),
    Goes,
}

impl Change<'_> {
    pub fn of(&self, name: &str) -> Fate<'_> {
        match self {
            Change::Rename(rename) => rename.of(name).map_or(Fate::Stays, Fate::Becomes),
            Change::Renames(names) => names.get(name).map_or(Fate::Stays, |to| Fate::Becomes(to)),
            Change::Remove(names) if names.contains(name) => Fate::Goes,
            Change::Remove(_) => Fate::Stays,
        }
    }

    fn keeps(&self, value: &mut Json) -> bool {
        let fate = value.as_str().map_or(Fate::Stays, |name| self.of(name));
        if let Fate::Becomes(to) = fate {
            *value = to.into();
        }
        fate != Fate::Goes
    }

    pub fn field(&self, section: Option<&mut Json>, key: &str) {
        if let Some(Json::Object(section)) = section {
            if section.get_mut(key).is_some_and(|name| !self.keeps(name)) {
                section.shift_remove(key);
            }
        }
    }

    pub fn list(&self, value: Option<&mut Json>) {
        if let Some(Json::Array(names)) = value {
            names.retain_mut(|name| self.keeps(name));
        }
    }

    pub fn values(&self, value: Option<&mut Json>) {
        if let Some(Json::Object(map)) = value {
            map.retain(|_, name| self.keeps(name));
        }
    }

    pub fn keys(&self, value: Option<&mut Json>) {
        if let Some(Json::Object(map)) = value {
            let entries = std::mem::take(map).into_iter();
            let entries = entries.filter_map(|(key, value)| match self.of(&key) {
                Fate::Stays => Some((key, value)),
                Fate::Becomes(to) => Some((to.to_owned(), value)),
                Fate::Goes => None,
            });
            *map = entries.collect::<Map<_, _>>();
        }
    }

    pub fn overrides(&self, overrides: &mut Json) {
        for list in SERVER_LISTS {
            for server in texts(overrides, &format!("/dns/{list}")) {
                *server = self.server(server);
            }
        }
        for policy in SERVER_POLICIES {
            let policy = overrides.pointer_mut(&format!("/dns/{policy}"));
            for (_, servers) in policy.and_then(Json::as_object_mut).into_iter().flatten() {
                if let Json::String(servers) = servers {
                    self.servers(servers);
                }
            }
        }
        self.field(overrides.get_mut("ntp"), "dialer-proxy");
        self.field(Some(overrides), "tailscale-dialer-proxy");
    }

    fn servers(&self, text: &mut String) {
        let parts = text.split([',', ' ', ';']).filter(|part| !part.is_empty());
        let mut parts: Vec<_> = parts.collect();
        if parts.len() < 2 {
            parts = vec![text];
        }
        let changed: Vec<_> = parts.iter().map(|server| self.server(server)).collect();
        if changed != parts {
            *text = changed.join(", ");
        }
    }

    /// The core decodes a server's fragment before it splits it. A server
    /// inside a tunnel whose outbound goes stays as it is: there is no other
    /// way to it. No spelling keeps a name with `&` or `=` there, so one that
    /// would get such a name stays too.
    pub fn server(&self, server: &str) -> String {
        let (head, fragment) = match server.split_once('#') {
            Some((head, fragment)) => (head, Some(fragment)),
            None => (server, None),
        };
        let mut changed = head.to_owned();
        if let Some((start, end)) = tunnel_host(head) {
            if let Fate::Becomes(to) = self.of(&decoded(&head[start..end])) {
                changed.replace_range(start..end, to);
            }
        }
        let Some(fragment) = fragment else {
            return changed;
        };
        let text = decoded(fragment);
        let parts = text.split('&').filter_map(|part| {
            let fate = if is_name(part) {
                self.of(part)
            } else {
                Fate::Stays
            };
            match fate {
                Fate::Becomes(to) if !to.contains(['&', '=']) => Some(to),
                Fate::Stays | Fate::Becomes(_) => Some(part),
                Fate::Goes => None,
            }
        });
        let parts: Vec<_> = parts.collect();
        if parts.iter().copied().eq(text.split('&')) {
            return format!("{changed}#{fragment}");
        }
        if parts.is_empty() {
            return changed;
        }
        format!("{changed}#{}", escaped(&parts.join("&")))
    }

    /// A pick follows only where the group's own list in `members` names it: a
    /// provider can bring a proxy of the same name.
    pub fn picks(&self, profile: &mut Record, members: &HashMap<String, Json>) -> Result<()> {
        if let Some(mut picks) = profile.json("selected_map") {
            if let Json::Object(picks) = &mut picks {
                picks.retain(|group, pick| {
                    let listed = members.get(group).and_then(Json::as_array);
                    !listed.is_some_and(|names| names.contains(pick)) || self.keeps(pick)
                });
            }
            profile.put_json("selected_map", &picks)?;
        }
        Ok(())
    }

    pub fn group(&self, profile: &mut Record) -> Result<()> {
        if let Some(mut picks) = profile.json("selected_map") {
            self.keys(Some(&mut picks));
            profile.put_json("selected_map", &picks)?;
        }
        if let Some(mut open) = profile.json("unfold_set") {
            self.list(Some(&mut open));
            profile.put_json("unfold_set", &open)?;
        }
        let current = match self.of(profile.text("current_group_name")) {
            Fate::Stays => return Ok(()),
            Fate::Becomes(to) => to.to_owned().into(),
            Fate::Goes => Value::Null,
        };
        profile.put("current_group_name", current);
        Ok(())
    }

    pub fn nested(&self, text: &str) -> String {
        let renamed = NESTED.replace_all(text, |found: &Captures| self.in_rule(found));
        renamed.into_owned()
    }

    pub fn rule_sets(&self, overrides: &mut Json) {
        for policy in SERVER_POLICIES {
            let policy = overrides.pointer_mut(&format!("/dns/{policy}"));
            if let Some(Json::Object(policy)) = policy {
                let entries = std::mem::take(policy).into_iter();
                let entries =
                    entries.map(|(domain, servers)| (self.matcher(&domain, true), servers));
                *policy = entries.collect();
            }
        }
        for entry in texts(overrides, "/dns/fake-ip-filter") {
            *entry = self.filter(entry);
        }
        for list in SNIFFER_LISTS {
            for entry in texts(overrides, &format!("/sniffer/{list}")) {
                *entry = self.matcher(entry, false);
            }
        }
    }

    pub fn filter(&self, entry: &str) -> String {
        let text = self.matcher(entry, false);
        let text = LEADING.replace(&text, |found: &Captures| self.in_rule(found));
        self.nested(&text)
    }

    fn in_rule(&self, found: &Captures) -> String {
        let name = self.renamed(&found[2]);
        format!("{}{name}{}", &found[1], &found[3])
    }

    fn renamed<'a>(&'a self, name: &'a str) -> &'a str {
        match self.of(name) {
            Fate::Becomes(to) => to,
            Fate::Stays | Fate::Goes => name,
        }
    }

    pub fn matcher(&self, entry: &str, policy: bool) -> String {
        let Some([prefix, names, rest]) = matched_names(entry, policy) else {
            return entry.to_owned();
        };
        let renamed = names.split(',').map(|name| self.renamed(name));
        let renamed: Vec<_> = renamed.collect();
        [prefix, &renamed.join(","), rest].concat()
    }
}

/// The names in `rule-set:a,b`, between what is before and after them. The core
/// reads them up to a second colon, except that it takes a policy's domain
/// naming one set whole.
pub(crate) fn matched_names(entry: &str, policy: bool) -> Option<[&str; 3]> {
    const PREFIX: usize = "rule-set:".len();
    let (prefix, names) = entry.split_at_checked(PREFIX)?;
    if !prefix.eq_ignore_ascii_case("rule-set:") {
        return None;
    }
    let end = match names.find(':') {
        Some(end) if !policy || names.contains(',') => end,
        _ => names.len(),
    };
    Some([prefix, &names[..end], &names[end..]])
}

fn texts<'a>(json: &'a mut Json, list: &str) -> impl Iterator<Item = &'a mut String> {
    let list = json.pointer_mut(list).and_then(Json::as_array_mut);
    list.into_iter().flatten().filter_map(|entry| match entry {
        Json::String(text) => Some(text),
        _ => None,
    })
}

static NESTED: LazyLock<Regex> = LazyLock::new(|| {
    let rule = r"(\(\s*(?i-u:RULE-SET)\s*,\s*)((?:[^,()]|\([^,()]*\))+?)(\s*[,)])";
    Regex::new(rule).expect("a valid pattern")
});

static LEADING: LazyLock<Regex> = LazyLock::new(|| {
    let rule = r"^(\s*(?i-u:RULE-SET)\s*,\s*)([^,]+?)(\s*(?:,|$))";
    Regex::new(rule).expect("a valid pattern")
});

pub(crate) fn nested_rule_sets(content: &str) -> impl Iterator<Item = &str> {
    let found = NESTED.captures_iter(content);
    found.filter_map(|found| Some(found.get(2)?.as_str()))
}

/// What a DNS server dials through: the host of a tunnel's scheme, and the last
/// bare part of the fragment, which the core decodes before it splits it.
pub(crate) fn server_outbounds(server: &str) -> Vec<String> {
    let (head, fragment) = server.split_once('#').unwrap_or((server, ""));
    let host = tunnel_host(head).map(|(start, end)| decoded(&head[start..end]));
    let fragment = decoded(fragment);
    let dialer = fragment.split('&').rfind(|part| is_name(part));
    let named = [host, dialer.map(Cow::from)].into_iter().flatten();
    let named = named.filter(|name| !name.is_empty());
    named.map(Cow::into_owned).collect()
}

/// Of a part of a decoded fragment, where the others are parameters.
fn is_name(part: &str) -> bool {
    !part.contains('=')
}

const TUNNEL_SCHEMES: [&str; 4] = ["ts", "tailscale", "et", "easytier"];

fn tunnel_host(head: &str) -> Option<(usize, usize)> {
    let separator = head.find("://")?;
    let scheme = head[..separator].to_ascii_lowercase();
    TUNNEL_SCHEMES.contains(&scheme.as_str()).then(|| {
        let start = separator + 3;
        let end = head[start..].find(['/', '?']);
        (start, end.map_or(head.len(), |length| start + length))
    })
}

/// As the Core decodes a fragment.
fn decoded(text: &str) -> Cow<'_, str> {
    percent_decode_str(text).decode_utf8_lossy()
}

/// The app splits a policy's servers on these, the core looks for `://` in the
/// whole server, and it decodes them back.
fn escaped(name: &str) -> String {
    name.replace('%', "%25")
        .replace(' ', "%20")
        .replace(',', "%2C")
        .replace(';', "%3B")
        .replace("://", "%3A//")
}

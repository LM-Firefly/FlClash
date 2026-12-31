//! Has groups and proxies of a made config go out through another proxy, as the user linked them.

use std::borrow::Cow;
use std::collections::{HashMap, HashSet};

use concord_config::builtin::{self, GLOBAL};
use concord_config::lenient::Fields;
use concord_config::yaml::ParsedDocument;
use concord_config::{
    parse_proxy, parse_rule, Capabilities, Cond, Platform, ProxyDef, ProxyKind, RuleDef, RuleLines,
};
use serde::Serialize;
use serde_json::{json, Map, Value as Json};

use crate::recipe::{id, is_reserved, looping, text, texts, Members, TAILSCALE};

const REJECT: &str = "REJECT";

#[derive(Clone, Copy, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema, Debug))]
#[serde(rename_all = "camelCase")]
pub(crate) enum LandingFault {
    /// One of the app's own proxies that the user deleted.
    Deleted,
    /// The profile has nothing of the name any more.
    Gone,
    Unreadable,
    /// It would leave the device by itself, past the front.
    CannotFollow,
    RulesStuck,
    Loops,
}

#[derive(Clone, Copy, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema, Debug))]
#[serde(rename_all = "camelCase")]
pub(crate) enum LinkKind {
    /// The rules of the group at the front go out through the exit.
    Group,
    /// The exit takes the place of the proxy at the front, and goes out through it.
    Front,
    /// The exit goes out through the front wherever it is used.
    Exit,
}

/// A proxy that gave its place to an exit, as the Core lists it.
#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct Moved {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dialer_proxy: Option<String>,
}

/// One link: what a flow leaves by first, then what the site sees.
#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct Landing {
    pub front: String,
    pub exit: String,
    pub kind: LinkKind,
    /// What the Core lists the whole path under, or would were it not cut.
    pub path: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub moved: Option<Moved>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub front_fault: Option<LandingFault>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub exit_fault: Option<LandingFault>,
    pub without_udp: Vec<String>,
}

impl Landing {
    fn of(front: &str, exit: &str, kind: LinkKind) -> Self {
        Landing {
            front: front.to_owned(),
            exit: exit.to_owned(),
            kind,
            path: exit.to_owned(),
            moved: None,
            front_fault: None,
            exit_fault: None,
            without_udp: vec![],
        }
    }

    fn is_cut(&self) -> bool {
        self.front_fault.is_some() || self.exit_fault.is_some()
    }

    fn sent_by(&mut self, name: &str, def: &ProxyDef) {
        if !def.carries_udp() {
            self.without_udp.push(name.to_owned());
        }
    }
}

#[derive(Default)]
pub(crate) struct Linked {
    pub landings: Vec<Landing>,
    pub proxies: usize,
}

struct Chain<'a> {
    document: &'a mut ParsedDocument,
    capabilities: Capabilities,
    /// The profile's own by the names the Core reads, which what is added never stands for.
    proxies: HashMap<String, usize>,
    groups: HashMap<String, usize>,
    taken: HashSet<String>,
    added: usize,
    /// The app's own proxies in front of another, by id.
    fronts: HashMap<i64, String>,
    /// The new name and place of those that gave theirs to an exit, by the name they had.
    moved: HashMap<String, (String, usize)>,
}

pub(super) fn link(document: &mut ParsedDocument, links: &Json) -> Linked {
    let indexed = |key: &str| -> HashMap<_, _> {
        let list = document.root.get(key).into_iter().flat_map(items);
        let named = list.enumerate();
        named
            .filter_map(|(at, item)| Some((name(item)?, at)))
            .collect()
    };
    let (proxies, groups) = (indexed("proxies"), indexed("proxy-groups"));
    let taken = proxies.keys().chain(groups.keys()).cloned();
    let reserved = builtin::nodes()
        .chain([GLOBAL, TAILSCALE])
        .map(str::to_owned);
    let mut chain = Chain {
        taken: taken.chain(reserved).collect(),
        proxies,
        groups,
        document,
        capabilities: Capabilities::of_build(Platform::TARGET),
        added: 0,
        fronts: HashMap::new(),
        moved: HashMap::new(),
    };
    let entries = |table: &str| links[table].as_object().into_iter().flatten();
    let mut groups: Vec<_> = entries("landings").collect();
    groups.sort_by_key(|(group, _)| chain.groups.get(*group).copied().unwrap_or(usize::MAX));
    let mut landings: Vec<_> = groups
        .into_iter()
        .map(|(group, to)| chain.land(group, to))
        .collect();
    let mut dialed: Vec<_> = entries("dialers")
        .map(|(exit, to)| chain.dial(exit, to))
        .collect();
    chain.make_room(entries("exits").map(|(front, _)| front));
    for landing in &mut dialed {
        if let Some((name, _)) = chain.moved.get(&landing.exit) {
            landing.path.clone_from(name);
        }
    }
    dialed.extend(entries("exits").map(|(front, to)| chain.replace(front, to)));
    chain.cut_loops(&mut dialed);
    landings.extend(dialed);
    Linked {
        landings,
        proxies: chain.added,
    }
}

fn items(list: &Json) -> impl Iterator<Item = &Json> {
    list.as_array().into_iter().flatten()
}

/// The Core reads a key in any case, and the first of those that are the same.
fn put(map: &mut Map<String, Json>, key: &str, value: Option<Json>) {
    map.retain(|known, _| known.to_ascii_lowercase().replace('_', "-") != key);
    map.extend(value.map(|value| (key.to_owned(), value)));
}

fn name(item: &Json) -> Option<String> {
    Fields::new(item.as_object()?, "", true).string("name").ok()
}

fn read(definition: &Json, capabilities: &Capabilities) -> Option<ProxyDef> {
    let def = parse_proxy(definition.as_object()?, capabilities).ok()?;
    (!matches!(def.kind, ProxyKind::Unavailable(_))).then_some(def)
}

fn dialer(proxy: &Json) -> Option<String> {
    let map = proxy.as_object()?;
    let dialer = Fields::new(map, "", true).string("dialer-proxy").ok()?;
    (!dialer.is_empty()).then_some(dialer)
}

fn members<'a>(name: &'a str, group: &'a Json) -> Option<Members<'a>> {
    let mut fields = Fields::new(group.as_object()?, "", false);
    let picks = ["filter", "exclude-filter", "exclude-type"];
    let picks = picks.map(|key| fields.string(key).unwrap_or_default());
    let every = ["include-all", "include-all-proxies"];
    let every = every.map(|key| fields.boolean(key).unwrap_or_default());
    Some(Members {
        name,
        proxies: fields.raw("proxies").unwrap_or(&Json::Null),
        takes_every_proxy: every != [false; 2] && picks.iter().all(String::is_empty),
    })
}

/// None for a line that does not lead to `from`, and none inside where it cannot be changed.
fn retargeted(line: &str, from: &str, to: &str) -> Option<Option<String>> {
    if !line.contains(from) {
        return None;
    }
    let rule = parse_rule(line).ok()?;
    if rule.target != from || matches!(rule.cond, Cond::SubRule(_)) {
        return None;
    }
    let parts: Vec<_> = line.split(',').collect();
    let sent = parts
        .iter()
        .enumerate()
        .filter(|(_, part)| part.trim() == from);
    let mut sent = sent.map(|(at, _)| {
        let mut parts = parts.clone();
        parts[at] = to;
        parts.join(",")
    });
    Some(sent.find(|sent| {
        let read = parse_rule(sent).ok();
        read.is_some_and(|read| {
            let (target, text) = (rule.target.clone(), rule.text.clone());
            read.target == to
                && RuleDef {
                    target,
                    text,
                    ..read
                } == rule
        })
    }))
}

impl Chain<'_> {
    fn list(&mut self, key: &str) -> &mut Vec<Json> {
        let list = self.document.root.entry(key).or_insert(Json::Null);
        if !list.is_array() {
            *list = json!([]);
        }
        list.as_array_mut().expect("it was made a list")
    }

    fn target(&self, to: &Json) -> Result<(Map<String, Json>, ProxyDef), LandingFault> {
        let own = text(to, "name");
        let mut definition = match self.proxies.get(own) {
            _ if !to["proxy"].is_null() => to["definition"].clone(),
            None => return Err(LandingFault::Gone),
            Some(at) => self.document.root["proxies"][*at].clone(),
        };
        let map = definition.as_object_mut().ok_or(LandingFault::Deleted)?;
        put(map, "dialer-proxy", None);
        let def = read(&definition, &self.capabilities).ok_or(LandingFault::Unreadable)?;
        match definition {
            Json::Object(map) => Ok((map, def)),
            _ => Err(LandingFault::Unreadable),
        }
    }

    /// Without what would split a rule or a filter that holds it, or is cut off it.
    fn fresh(&mut self, name: &str) -> String {
        let name = name.replace([',', '`'], " ");
        let name = name.trim_end_matches(' ');
        let numbered = (2..).map(|number| format!("{name} {number}"));
        let mut names = [name.to_owned()].into_iter().chain(numbered);
        let free = names.find(|name| self.taken.insert(name.clone()));
        free.unwrap_or_else(|| name.to_owned())
    }

    fn follower(&self, to: &Json) -> Result<(Map<String, Json>, ProxyDef), LandingFault> {
        self.target(to)
            .and_then(|target| match target.1.uses_dialer() {
                true => Ok(target),
                false => Err(LandingFault::CannotFollow),
            })
    }

    fn add(&mut self, mut definition: Map<String, Json>, name: &str, dialer: Option<&str>) {
        put(&mut definition, "dialer-proxy", dialer.map(Json::from));
        // The Core refuses a config with two nodes on one.
        put(&mut definition, "state-dir", None);
        self.push(definition, name);
    }

    fn push(&mut self, mut definition: Map<String, Json>, name: &str) {
        put(&mut definition, "name", Some(name.into()));
        put(&mut definition, "standalone", Some(true.into()));
        self.list("proxies").push(definition.into());
        self.added += 1;
    }

    /// Moves each front to the end, where whatever dials through it finds it under a new name.
    fn make_room<'f>(&mut self, fronts: impl Iterator<Item = &'f String>) {
        for front in fronts {
            let Some(at) = self.proxies.get(front).copied() else {
                continue;
            };
            let own = self.document.root["proxies"][at].clone();
            let def = read(&own, &self.capabilities);
            let (Some(def), Json::Object(mut own)) = (def, own) else {
                continue;
            };
            if let ProxyKind::EasyTier(options) = &def.kind {
                let kept = options.state_dir_or_default(front);
                put(&mut own, "state-dir", Some(kept.into()));
            }
            let name = self.fresh(&format!("{front} (via)"));
            self.push(own, &name);
            let at = self.list("proxies").len() - 1;
            self.moved.insert(front.clone(), (name, at));
        }
        let moved = &self.moved;
        let redial = |by: &mut Json| {
            let name = dialer(by).and_then(|name| moved.get(&name));
            if let (Some((name, _)), Some(by)) = (name, by.as_object_mut()) {
                put(by, "dialer-proxy", Some(name.as_str().into()));
            }
        };
        let root = &mut self.document.root;
        let proxies = root.get_mut("proxies").and_then(Json::as_array_mut);
        proxies.into_iter().flatten().for_each(redial);
        let providers = root.get_mut("proxy-providers");
        let providers = providers.and_then(Json::as_object_mut);
        for (_, provider) in providers.into_iter().flatten() {
            redial(provider);
            provider.get_mut("override").into_iter().for_each(redial);
        }
    }

    fn replace(&mut self, front: &str, to: &Json) -> Landing {
        let mut landing = Landing::of(front, text(to, "name"), LinkKind::Front);
        landing.path = front.to_owned();
        let target = self.follower(to);
        landing.exit_fault = target.as_ref().err().copied();
        let Some(place) = self.proxies.get(front).copied() else {
            landing.front_fault = Some(LandingFault::Gone);
            return landing;
        };
        let Some((name, at)) = self.moved.get(front).cloned() else {
            landing.front_fault = Some(LandingFault::Unreadable);
            return landing;
        };
        let own = &self.document.root["proxies"][at];
        let dialer_proxy = dialer(own);
        if let Some(def) = read(own, &self.capabilities) {
            landing.sent_by(front, &def);
            landing.moved = Some(Moved {
                name: name.clone(),
                kind: def.kind.outbound_kind().wire_name().to_owned(),
                dialer_proxy,
            });
        }
        let mut definition = match target {
            Err(_) => Map::from_iter([("type".to_owned(), "reject".into())]),
            Ok((mut definition, def)) => {
                landing.sent_by(text(to, "name"), &def);
                put(&mut definition, "dialer-proxy", Some(name.into()));
                put(&mut definition, "state-dir", None);
                definition
            }
        };
        let public = &mut self.list("proxies")[place];
        let own = public.as_object().map(|own| Fields::new(own, "", false));
        let standalone = own.and_then(|own| own.raw("standalone").cloned());
        put(&mut definition, "name", Some(front.into()));
        put(&mut definition, "standalone", standalone);
        *public = definition.into();
        landing
    }

    fn land(&mut self, group: &str, to: &Json) -> Landing {
        let mut landing = Landing::of(group, text(to, "name"), LinkKind::Group);
        landing.path = self.fresh(&format!("{group} → {}", landing.exit));
        let target = self.follower(to);
        landing.exit_fault = target.as_ref().err().copied();
        let Some(at) = self.groups.get(group).copied() else {
            landing.front_fault = Some(LandingFault::Gone);
            return landing;
        };
        let to_exit = match target {
            Err(_) => REJECT,
            Ok((definition, def)) => {
                landing.sent_by(text(to, "name"), &def);
                self.add(definition, &landing.path, Some(group));
                landing.path.as_str()
            }
        };
        if self.retarget(group, to_exit) {
            return landing;
        }
        landing.front_fault = Some(LandingFault::RulesStuck);
        if let Json::Object(cut) = &mut self.list("proxy-groups")[at] {
            cut.retain(|key, _| ["icon", "hidden"].contains(&key.as_str()));
            cut.insert("name".into(), group.into());
            cut.insert("type".into(), "select".into());
            cut.insert("proxies".into(), json!([REJECT]));
        }
        landing
    }

    /// False where a rule that leads to `from` could not be sent to `to`.
    fn retarget(&mut self, from: &str, to: &str) -> bool {
        let mut all = true;
        let mut sent = |line: &str| match retargeted(line, from, to)? {
            None => {
                all = false;
                None
            }
            sent => sent,
        };
        if let Some(lines) = &mut self.document.rules {
            let mut made = RuleLines::default();
            for line in lines.iter() {
                made.push(&sent(line).map_or(Cow::Borrowed(line), Cow::Owned));
            }
            *lines = made;
        }
        let root = &mut self.document.root;
        let mut in_list = |list: &mut Json| {
            for item in list.as_array_mut().into_iter().flatten() {
                if let Some(line) = item.as_str().and_then(&mut sent) {
                    *item = line.into();
                }
            }
        };
        root.get_mut("rules").into_iter().for_each(&mut in_list);
        let subs = root.get_mut("sub-rules").and_then(Json::as_object_mut);
        for (_, list) in subs.into_iter().flatten() {
            in_list(list);
        }
        let mitm = root.get_mut("mitm");
        let policies = mitm.and_then(|mitm| mitm.get_mut("module-policy")?.as_object_mut());
        for (_, exit) in policies.into_iter().flatten() {
            if *exit == from {
                *exit = to.into();
            }
        }
        all
    }

    fn dial(&mut self, exit: &str, to: &Json) -> Landing {
        let mut landing = Landing::of(text(to, "name"), exit, LinkKind::Exit);
        let target = self.target(to);
        landing.front_fault = target.as_ref().err().copied();
        let Some(at) = self.proxies.get(exit).copied() else {
            landing.exit_fault = Some(LandingFault::Gone);
            return landing;
        };
        match read(&self.document.root["proxies"][at], &self.capabilities) {
            None => landing.exit_fault = Some(LandingFault::Unreadable),
            Some(def) if !def.uses_dialer() => {
                landing.exit_fault = Some(LandingFault::CannotFollow);
                self.list("proxies")[at] = json!({"name": exit, "type": "reject"});
                return landing;
            }
            Some(def) => landing.sent_by(exit, &def),
        }
        let front = match target {
            Err(_) => REJECT.to_owned(),
            Ok((definition, def)) => {
                landing.sent_by(text(to, "name"), &def);
                match to["proxy"].as_i64() {
                    None => landing.front.clone(),
                    Some(id) => self.front(id, definition, &landing.front),
                }
            }
        };
        self.dial_through(at, &front);
        landing
    }

    fn dial_through(&mut self, at: usize, front: &str) {
        if let Json::Object(proxy) = &mut self.list("proxies")[at] {
            put(proxy, "dialer-proxy", Some(front.into()));
        }
    }

    fn front(&mut self, id: i64, definition: Map<String, Json>, name: &str) -> String {
        if let Some(name) = self.fronts.get(&id) {
            return name.clone();
        }
        let name = self.fresh(name);
        self.add(definition, &name, None);
        self.fronts.insert(id, name.clone());
        name
    }

    /// One that led back to itself would have the Core refuse the config or fail each dial.
    fn cut_loops(&mut self, dialed: &mut [Landing]) {
        let root = &self.document.root;
        let groups = self.groups.iter();
        let groups = groups.filter_map(|(name, at)| members(name, &root["proxy-groups"][*at]));
        let groups: Vec<_> = groups.collect();
        let proxies = self.proxies.iter();
        let nodes = proxies.chain(self.moved.values().map(|(name, at)| (name, at)));
        let nodes: HashMap<_, _> = nodes.map(|(name, at)| (name.clone(), *at)).collect();
        let dialers = nodes.iter();
        let dialers = dialers.filter_map(|(name, at)| Some((name, dialer(&root["proxies"][*at])?)));
        let dialers: Vec<_> = dialers.collect();
        let dialers = dialers
            .iter()
            .map(|(name, to)| (name.as_str(), to.as_str()))
            .collect();
        let looping = looping(&groups, &dialers);
        for landing in dialed.iter_mut().filter(|landing| !landing.is_cut()) {
            if looping.contains(landing.path.as_str()) {
                landing.front_fault = Some(LandingFault::Loops);
            }
        }
        let cut = |landing: &&mut Landing| landing.front_fault == Some(LandingFault::Loops);
        for landing in dialed.iter_mut().filter(cut) {
            if let Some(at) = nodes.get(&landing.path).copied() {
                self.dial_through(at, REJECT);
            }
        }
    }
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct LandingChoices {
    pub proxies: Vec<ProxyChoice>,
    pub proxy_groups: Vec<GroupChoice>,
    /// The app's own that cannot go out through another, as `is_unfit` says of the profile's.
    pub unfit: Vec<i64>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct ProxyChoice {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    /// The profile's own.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dialer_proxy: Option<String>,
    pub is_unfit: bool,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct GroupChoice {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub proxies: Vec<String>,
    /// With no filter to leave one out.
    pub takes_every_proxy: bool,
}

pub(super) fn choices(document: &ParsedDocument, own: &[Json]) -> LandingChoices {
    let capabilities = Capabilities::of_build(Platform::TARGET);
    let is_unfit = |proxy| !read(proxy, &capabilities).is_some_and(|def| def.uses_dialer());
    let listed = |key: &str| {
        let list = document.root.get(key).into_iter().flat_map(items);
        list.filter_map(|item| {
            let name = name(item).filter(|name| !name.trim().is_empty())?;
            let is_own = !is_reserved(&name);
            is_own.then(|| (name, text(item, "type").to_owned(), item))
        })
    };
    let proxies = listed("proxies").filter(|(name, ..)| name != GLOBAL);
    let proxies = proxies.map(|(name, kind, item)| ProxyChoice {
        name,
        kind,
        dialer_proxy: dialer(item),
        is_unfit: is_unfit(item),
    });
    let groups = listed("proxy-groups").filter_map(|(name, kind, item)| {
        let members = members(&name, item)?;
        Some(GroupChoice {
            kind,
            proxies: texts(members.proxies).map(str::to_owned).collect(),
            takes_every_proxy: members.takes_every_proxy,
            name,
        })
    });
    let unfit = own.iter().filter(|row| is_unfit(&row["definition"]));
    LandingChoices {
        proxies: proxies.collect(),
        proxy_groups: groups.collect(),
        unfit: unfit.map(id).collect(),
    }
}

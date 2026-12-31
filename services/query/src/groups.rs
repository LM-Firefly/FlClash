//! The groups of the config that runs, and what is told of them.

use std::collections::{BTreeMap, HashMap};

use concord_proto::types::{GroupInfo, NodeInfo, ProxyGroups, ProxyStates};
use serde::Serialize;

use crate::seen::said;

pub const SELECTS: &str = "Selector";

/// The nodes of the Core that send nothing on, each with a refusal of its own.
pub const REFUSING: [&str; 9] = [
    "REJECT",
    "REJECT-DROP",
    "REJECT-NO-DROP",
    "REJECT-TINYGIF",
    "REJECT-IMG",
    "REJECT-DICT",
    "REJECT-ARRAY",
    "REJECT-200",
    "REJECT-VIDEO",
];

pub fn refuses(node: &str) -> bool {
    REFUSING.contains(&node)
}

#[derive(Default)]
pub struct Listing {
    pub order: Vec<String>,
    pub groups: BTreeMap<String, GroupInfo>,
    pub nodes: BTreeMap<String, String>,
}

fn first_of<'a>(texts: impl IntoIterator<Item = &'a str>) -> &'a str {
    let mut texts = texts.into_iter().map(str::trim);
    texts.find(|text| !text.is_empty()).unwrap_or_default()
}

pub fn now(group: &GroupInfo) -> &str {
    group.now.as_deref().unwrap_or_default()
}

/// In which of `groups` a node is picked. One that picks by itself has it pinned, so that only
/// where it was named.
pub fn picks_in<'a>(
    groups: impl IntoIterator<Item = &'a GroupInfo>,
    is_named: bool,
) -> Result<&'a GroupInfo, String> {
    let mut others = vec![];
    for group in groups {
        if is_named || group.kind == SELECTS {
            return Ok(group);
        }
        others.push(group.name.as_str());
    }
    let others = others.join(", ");
    Err(format!(
        "Only groups that pick by themselves have it, so name one: {others}"
    ))
}

impl From<ProxyGroups> for Listing {
    fn from(listed: ProxyGroups) -> Self {
        let mut listing = Listing {
            order: listed.order,
            ..Listing::default()
        };
        listing.add(listed.groups, listed.nodes);
        listing
    }
}

impl Listing {
    pub fn add(&mut self, groups: Vec<GroupInfo>, nodes: Vec<NodeInfo>) {
        let groups = groups.into_iter();
        let groups = groups.map(|group| (group.name.clone(), group));
        self.groups.extend(groups);
        let nodes = nodes.into_iter().map(|node| (node.name, node.kind));
        self.nodes.extend(nodes);
    }

    pub fn shown(&self, mode: &str) -> Vec<&GroupInfo> {
        let groups = self.order.iter().filter_map(|name| self.groups.get(name));
        groups
            .filter(|group| match mode {
                "direct" => false,
                "global" => true,
                _ => !group.hidden,
            })
            .collect()
    }

    /// Those that can be asked for: while everything goes direct, the ones of the rules.
    pub fn told(&self, mode: &str) -> Vec<&GroupInfo> {
        self.shown(if mode == "direct" { "rule" } else { mode })
    }

    pub fn members<'a>(&'a self, group: &'a GroupInfo) -> impl Iterator<Item = &'a str> {
        let names = group.all.iter().flatten().map(String::as_str);
        names.filter(|name| self.nodes.contains_key(*name) || self.groups.contains_key(*name))
    }

    pub fn kind(&self, name: &str) -> &str {
        let group = self.groups.get(name).map(|group| &group.kind);
        group.or(self.nodes.get(name)).map_or("", String::as_str)
    }

    /// What a delay test of the member `name` of `group` measures, and at which address: the
    /// node it leads to by what is `selected`, and that of the last group on the way.
    pub fn tested<'a>(
        &'a self,
        group: &'a GroupInfo,
        name: &'a str,
        usual: &'a str,
        selected: impl Fn(&'a GroupInfo) -> &'a str,
    ) -> (&'a str, &'a str) {
        let (mut node, mut own) = (name, "");
        for _ in 0..=self.groups.len() {
            let Some(next) = self.groups.get(node) else {
                break;
            };
            match selected(next) {
                "" => break,
                name => (node, own) = (name, &next.test_url),
            }
        }
        (node, first_of([own, &group.test_url, usual]))
    }

    pub fn groups<'a, N: IntoIterator<Item = &'a str>>(
        &'a self,
        chosen: impl IntoIterator<Item = (&'a GroupInfo, N)>,
        states: ProxyStates,
        usual: &'a str,
        selected: impl Fn(&'a GroupInfo) -> &'a str,
    ) -> Vec<Group> {
        let states = states.proxies.into_iter();
        let states: HashMap<_, _> = states.map(|state| (state.name, state.extra)).collect();
        let node = |group, name| {
            let (tested, url) = self.tested(group, name, usual, &selected);
            let mut results = states.get(tested).into_iter().flatten();
            let last = results.find(|result| result.url == url);
            let last = last.and_then(|result| result.history.last());
            let last = last.filter(|_| !refuses(tested));
            Node {
                name: str::to_owned(name),
                kind: self.kind(name).to_owned(),
                delay: last.map(|last| last.delay),
                tested_at: last.map(|last| last.time),
            }
        };
        let groups = chosen.into_iter().map(|(group, names)| Group {
            name: group.name.clone(),
            kind: group.kind.clone(),
            selected: said(selected(group)),
            nodes: names.into_iter().map(|name| node(group, name)).collect(),
            node_count: None,
        });
        groups.collect()
    }
}

#[derive(Serialize)]
pub struct Proxies {
    pub groups: Vec<Group>,
}

#[derive(Serialize)]
pub struct Group {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub selected: Option<String>,
    pub nodes: Vec<Node>,
    /// Only where `nodes` may not be all of them.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub node_count: Option<usize>,
}

#[derive(Serialize)]
pub struct Node {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    /// 0 for a failed test and null without one, as for a node that refuses everything.
    pub delay: Option<u16>,
    pub tested_at: Option<i64>,
}

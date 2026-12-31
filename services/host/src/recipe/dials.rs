//! Finds loops of dialers as `_DialLoops` in `lib/models/custom_profile_issues.dart` does.

use std::collections::{HashMap, HashSet};

use serde_json::Value as Json;

use super::overrides::texts;

pub(crate) struct Members<'a> {
    pub name: &'a str,
    pub proxies: &'a Json,
    pub takes_every_proxy: bool,
}

/// What filters and providers pick is left to the Core.
pub(crate) fn looping<'a>(
    groups: &[Members<'a>],
    dialers: &HashMap<&'a str, &'a str>,
) -> HashSet<&'a str> {
    let chained: Vec<_> = dialers
        .iter()
        .map(|(name, target)| (*name, *target))
        .collect();
    let mut members: HashMap<&str, Vec<&str>> = HashMap::new();
    for (name, target) in &chained {
        members.insert(name, vec![target]);
    }
    for group in groups {
        let mut inside: Vec<_> = texts(group.proxies).collect();
        if group.takes_every_proxy {
            inside.extend(chained.iter().map(|(name, _)| *name));
        }
        members.insert(group.name, inside);
    }
    let leads_back = |(name, target): (&'a str, &'a str)| {
        let (mut seen, mut pending) = (HashSet::from([target]), vec![target]);
        while let Some(next) = pending.pop() {
            if next == name {
                return Some(name);
            }
            let inside = members.get(next).into_iter().flatten().copied();
            pending.extend(inside.filter(|inside| seen.insert(*inside)));
        }
        None
    };
    chained.into_iter().filter_map(leads_back).collect()
}

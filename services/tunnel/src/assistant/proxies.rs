//! The groups of the config that runs. The Core says of each no more than is asked for.

use std::cell::RefCell;
use std::collections::BTreeSet;
use std::time::Duration;

use concord_proto::types::{GroupInfo, ProxyGroups, ProxySelectResult, ProxyStates};
use mcp::tools::{text_of, MOST_LISTED};
use query::asked::after_pick;
use query::groups::{now, picks_in, Listing, Proxies};
use query::status::Picked;
use query::{named, View};
use serde::de::IgnoredAny;
use serde_json::{json, Map, Value};
use tokio::time::Instant;

use super::answers::limit;
use super::live::unclear;
use super::{Called, Held, CANDIDATES, ONLY_FIRST};

const MOST_TESTED: usize = 50;
/// The last ones and the answer are to fit in `ANSWERS_WITHIN` too.
const TESTS_BEGIN_WITHIN: Duration = Duration::from_secs(40);
const NAME_IT_WHOLE: &str = "Give the group and the whole name.";

/// Of a group, its nodes that are meant and how many there are.
type Listed = (String, Vec<String>, usize);

/// As whoever asks sees it, and as it is.
type Name = (String, String);

fn seen(view: View, name: &str) -> Name {
    (view.row(name.to_owned()), name.to_owned())
}

struct Chosen {
    listing: Listing,
    /// The one node that was named.
    node: Option<String>,
    groups: Vec<Listed>,
    is_cut: bool,
}

impl Held {
    pub(super) async fn listing(&self, params: Value) -> Called<Listing> {
        let listed: ProxyGroups = self.ask("proxy.groups", &params).await?;
        Ok(listed.into())
    }

    /// `acts`: something is done with the node that is named, so it has to be that one for sure.
    async fn chosen(&self, given: &Map<String, Value>, view: View, acts: bool) -> Called<Chosen> {
        let mode = self.general().await?.mode;
        let name = text_of(given, "name").map(str::trim);
        let search = name.filter(|_| view == View::Whole);
        let most = limit(given);
        // Every group, as one leads to another, each with how many nodes it has to tell of.
        let mut listing = self
            .listing(json!({ "search": search, "limit": 0 }))
            .await?;
        let shown = listing.told(&mode).into_iter();
        let mut shown: Vec<_> = shown.map(|group| group.name.clone()).collect();
        if let Some(group) = text_of(given, "group") {
            let all: Vec<_> = shown.iter().map(|group| seen(view, group)).collect();
            let one = named("group", group, &all, |(seen, _)| seen, |_| None);
            shown = vec![one.map_err(|error| unclear(error.message))?.1.clone()];
        }
        let mut room = match (name, view) {
            (None, _) => most,
            (Some(_), View::Whole) => MOST_LISTED as usize,
            (Some(_), View::Masked) => CANDIDATES,
        };
        for group in &shown {
            if room == 0 {
                break;
            }
            if listing.groups[group].more.is_none() {
                continue;
            }
            let params = json!({ "group": group, "search": search, "limit": room });
            let page = self.listing(params).await?;
            let listed = page
                .groups
                .values()
                .flat_map(|group| &group.all)
                .map(Vec::len);
            room = room.saturating_sub(listed.sum());
            listing.nodes.extend(page.nodes);
            listing.groups.remove(group);
            listing.groups.extend(page.groups);
        }
        let groups: Vec<_> = shown
            .iter()
            .filter_map(|name| listing.groups.get(name))
            .collect();
        let more = |group: &GroupInfo| group.more.unwrap_or_default() as usize;
        let counts = groups.iter().map(|group| {
            let listed = group.all.as_ref().map_or(0, Vec::len);
            listed + more(group)
        });
        let is_cut = view == View::Masked && counts.sum::<usize>() > CANDIDATES;
        let mut one = None;
        if let Some(name) = name {
            let names: BTreeSet<_> = groups
                .iter()
                .flat_map(|group| listing.members(group))
                .collect();
            let names: Vec<_> = names.into_iter().map(|name| seen(view, name)).collect();
            let is_whole = groups.len() == 1 && names.iter().any(|(seen, _)| seen == name);
            let is_left = view == View::Whole && groups.iter().any(|group| group.more.is_some());
            if is_left && !is_whole {
                return Err(unclear(format!(
                    "Too many nodes have \"{name}\" in their name. Give more of the name, or the group."
                )));
            }
            // One with a link may look like another that was not looked at.
            if is_cut && acts && (!is_whole || name.contains("://")) {
                return Err(unclear(format!("{ONLY_FIRST} {NAME_IT_WHOLE}")));
            }
            let found = named("proxy", name, &names, |(seen, _)| seen, |_| None);
            let found = found.map_err(|error| match is_cut {
                true => unclear(format!("{}. {ONLY_FIRST}", error.message)),
                false => unclear(error.message),
            });
            one = Some(found?.1.clone());
        }
        let mut left = most;
        let mut chosen = vec![];
        for group in groups {
            let mut names: Vec<_> = listing.members(group).collect();
            let mut count = names.len() + more(group);
            if let Some(one) = &one {
                names.retain(|name| *name == one);
                count = names.len();
                if names.is_empty() {
                    continue;
                }
            }
            names.truncate(left);
            left -= names.len();
            let names = names.into_iter().map(str::to_owned).collect();
            chosen.push((group.name.clone(), names, count));
        }
        Ok(Chosen {
            node: one,
            listing,
            groups: chosen,
            is_cut,
        })
    }

    pub(super) async fn node(
        &self,
        name: String,
        group: Option<String>,
        view: View,
    ) -> Called<String> {
        let mut given = Map::from_iter([("name".to_owned(), name.into())]);
        given.extend(group.map(|group| ("group".to_owned(), group.into())));
        let chosen = self.chosen(&given, view, true).await?;
        chosen.node.ok_or_else(|| "Name the node.".into())
    }

    pub(super) async fn proxies(&self, given: &Map<String, Value>, view: View) -> Called<Value> {
        self.told(&self.chosen(given, view, false).await?).await
    }

    async fn told(&self, chosen: &Chosen) -> Called<Value> {
        let (listing, is_cut) = (&chosen.listing, chosen.is_cut);
        let groups = || {
            chosen.groups.iter().map(move |(group, names, _)| {
                let names = names.iter().map(String::as_str);
                (&listing.groups[group], names)
            })
        };
        let usual = self.given.borrow().test_url.clone();
        let usual = usual.as_str();
        let names = groups().flat_map(|(group, names)| {
            names.map(move |name| listing.tested(group, name, usual, now).0)
        });
        let names: BTreeSet<_> = names.collect();
        let states: ProxyStates = self.ask("proxy.states", &json!({ "names": names })).await?;
        let mut groups = listing.groups(groups(), states, usual, now);
        for (group, (.., count)) in groups.iter_mut().zip(&chosen.groups) {
            group.node_count = Some(*count);
        }
        let mut answer = json!(Proxies { groups });
        if is_cut {
            answer["more"] = true.into();
        }
        Ok(answer)
    }

    pub(super) async fn test(&self, given: &Map<String, Value>, view: View) -> Called<Value> {
        let chosen = self.chosen(given, view, true).await?;
        let listing = &chosen.listing;
        let usual = self.given.borrow().test_url.clone();
        let mut wanted = BTreeSet::new();
        for (group, names, _) in &chosen.groups {
            let group = &listing.groups[group];
            wanted.extend(
                names
                    .iter()
                    .map(|name| listing.tested(group, name, &usual, now)),
            );
        }
        let (began, next) = (Instant::now(), RefCell::new(wanted.into_iter()));
        let most_left = next.borrow().len().saturating_sub(MOST_TESTED);
        let work = || async {
            while began.elapsed() < TESTS_BEGIN_WITHIN && next.borrow().len() > most_left {
                let Some((node, url)) = next.borrow_mut().next() else {
                    return;
                };
                let url = (!url.is_empty()).then_some(url);
                let params = json!({ "proxy": node, "url": url });
                // A node that fails has that as its last result.
                let _ = self.ask::<IgnoredAny>("delay.test", &params).await;
            }
        };
        tokio::join!(work(), work(), work(), work(), work());
        let mut answer = self.told(&chosen).await?;
        let left_out = next.borrow().len();
        if left_out > 0 {
            answer["not_tested"] = left_out.into();
        }
        Ok(answer)
    }

    pub(super) async fn pick(&self, given: &Map<String, Value>, view: View) -> Called<Value> {
        let chosen = self.chosen(given, view, true).await?;
        let (listing, groups) = (&chosen.listing, &chosen.groups);
        let node = chosen.node.ok_or("Name the node.")?;
        let is_named = given.contains_key("group");
        let groups = groups.iter().map(|(group, ..)| &listing.groups[group]);
        let group = &picks_in(groups, is_named).map_err(unclear)?.name;
        let closes = self.given.borrow().close_connections;
        let params = json!({ "group": group, "proxy": node });
        let selected: ProxySelectResult = self.ask("proxy.select", &params).await?;
        if selected.changed {
            let (method, params) = after_pick(closes);
            if let Err(error) = self.ask_core::<IgnoredAny>(method, &params).await {
                self.asks.log(&format!("{method}: {}", error.message));
            }
        }
        let group = group.clone();
        Ok(json!(Picked { group, name: node }))
    }
}

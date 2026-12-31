//! The groups in the menu, with the delays the Core has told of.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{CoreEvent, GroupInfo, ProxyDelta, ProxyGroups};
use serde_json::Value as Json;
use tokio::sync::watch;
use tokio::time::{sleep_until, Instant};

use crate::engine::control::Engine;
use crate::engine::listing::Listing;
use crate::relay::Caller;

/// Past about 40 rows macOS scrolls a menu; 100 is a submenu's usable limit.
const LIMIT: usize = 100;
/// A round of tests would else rebuild the menu for every node.
const TOLD_EVERY: Duration = Duration::from_millis(300);

pub(super) struct ShownGroup {
    pub name: String,
    pub delay: Option<i32>,
    pub selected: String,
    pub members: Vec<(String, Option<i32>)>,
    pub is_cut: bool,
    pub size: usize,
}

/// How the settings have them shown.
#[derive(Clone, Copy)]
pub(super) struct Wanted<'a> {
    pub mode: &'a str,
    pub sort: &'a str,
    pub test_url: &'a str,
}

#[derive(Default)]
pub(super) struct Groups {
    held: Mutex<Held>,
    changed: watch::Sender<()>,
}

#[derive(Default)]
struct Held {
    listing: Listing,
    /// The Core runs no config, whose last groups stay until the next one's.
    is_past: bool,
    /// By address and node.
    delays: HashMap<String, HashMap<String, i32>>,
    /// The members of each group in the order of `sorted_by`, which delays alone
    /// do not change: an open menu would jump about during a round of tests.
    sorted: HashMap<String, Vec<String>>,
    sorted_by: Option<String>,
}

impl Groups {
    pub fn changed(&self) -> watch::Receiver<()> {
        self.changed.subscribe()
    }

    pub fn picked(&self, picks: Json) {
        let held = &mut *lock(&self.held);
        held.listing.picks = picks;
        held.sorted_by = None;
    }

    pub fn sort_again(&self) {
        lock(&self.held).sorted_by = None;
    }

    pub fn forget_delays(&self) {
        lock(&self.held).delays.clear();
    }

    pub fn shown(&self, wanted: Wanted) -> Vec<ShownGroup> {
        let held = &mut *lock(&self.held);
        if held.sorted_by.as_deref() != Some(wanted.sort) {
            held.sorted = held.sorted(wanted);
            held.sorted_by = Some(wanted.sort.into());
        }
        held.shown(wanted)
    }

    pub async fn follow(&self, core: Caller, engine: &Engine) {
        let opened = core.call("proxy.watch", "{}").opened::<ProxyGroups>();
        let (listed, mut changes) = match opened.await {
            Ok(opened) => opened,
            Err(error) => return engine.log(&format!("proxy.watch: {error}")),
        };
        if let Some(listed) = listed {
            lock(&self.held).list(listed);
            self.changed.send_replace(());
        }
        while let Some(changes) = changes.next::<ProxyDelta>().await {
            lock(&self.held).change(changes);
            self.changed.send_replace(());
        }
    }

    pub async fn follow_delays(&self, core: Caller, engine: &Engine) {
        let opened = core.call("events.watch", r#"{"delays":true}"#);
        let mut events = match opened.opened::<Json>().await {
            Ok((_, events)) => events,
            Err(error) => return engine.log(&format!("events.watch: {error}")),
        };
        let mut told_at: Option<Instant> = None;
        loop {
            let due = async {
                match told_at {
                    Some(at) => sleep_until(at).await,
                    None => std::future::pending().await,
                }
            };
            tokio::select! {
                events = events.next::<CoreEvent>() => {
                    let Some(events) = events else {
                        break;
                    };
                    let delays = &mut lock(&self.held).delays;
                    for event in events {
                        if let CoreEvent::Delay { name, url, value } = event {
                            delays.entry(url).or_default().insert(name, value);
                            told_at.get_or_insert_with(|| Instant::now() + TOLD_EVERY);
                        }
                    }
                }
                () = due => {
                    told_at = None;
                    self.changed.send_replace(());
                }
            }
        }
        self.changed.send_replace(());
    }
}

impl Held {
    fn list(&mut self, listed: ProxyGroups) {
        self.is_past = listed.order.is_empty();
        if !self.is_past {
            let picks = self.listing.picks.take();
            self.listing = Listing::new(listed, picks);
            self.sorted_by = None;
        }
    }

    fn change(&mut self, changes: Vec<ProxyDelta>) {
        for change in changes {
            let is_empty = change.order.as_ref().is_some_and(Vec::is_empty);
            if is_empty {
                self.is_past = true;
                continue;
            }
            if self.is_past && change.order.is_some() {
                self.listing.clear();
                self.is_past = false;
            }
            self.listing.change(change);
        }
        self.sorted_by = None;
    }

    /// Of what `name` leads to; None before it was tested.
    fn delay(&self, group: &GroupInfo, name: &str, usual: &str) -> Option<i32> {
        let (node, url) = self.listing.tested(group, name, usual);
        let delays = self.delays.get(url)?;
        delays.get(node).copied().filter(|delay| *delay != 0)
    }

    fn sorted(&self, wanted: Wanted) -> HashMap<String, Vec<String>> {
        let usual = wanted.test_url;
        let groups = self.listing.shown("global").into_iter();
        let sorted = groups.map(|group| {
            let mut members: Vec<_> = self.listing.members(group).map(str::to_owned).collect();
            match wanted.sort {
                // As the app compares them, by UTF-16.
                "name" => members.sort_by(|a, b| a.encode_utf16().cmp(b.encode_utf16())),
                "delay" => members.sort_by_cached_key(|name| rank(self.delay(group, name, usual))),
                _ => {}
            }
            (group.name.clone(), members)
        });
        sorted.collect()
    }

    fn shown(&self, wanted: Wanted) -> Vec<ShownGroup> {
        let usual = wanted.test_url;
        let groups = self.listing.shown(wanted.mode).into_iter();
        let shown = groups.map(|group| {
            let selected = self.listing.selected(group);
            let all = self.sorted.get(&group.name);
            let all = all.map(Vec::as_slice).unwrap_or_default();
            let (first, rest) = all.split_at(all.len().min(LIMIT));
            let is_first = first.iter().any(|name| name == selected);
            let pinned = rest.iter().find(|name| !is_first && *name == selected);
            let members = pinned.into_iter().chain(first);
            ShownGroup {
                name: group.name.clone(),
                delay: self.delay(group, selected, usual),
                selected: selected.into(),
                members: members
                    .map(|name| (name.clone(), self.delay(group, name, usual)))
                    .collect(),
                is_cut: !rest.is_empty(),
                size: all.len(),
            }
        });
        shown.collect()
    }
}

/// The fastest first, then those not tested, timed out and failed.
fn rank(delay: Option<i32>) -> (u8, i32) {
    match delay {
        Some(delay) if delay > 0 => (0, delay),
        None => (1, 0),
        Some(-1) => (2, 0),
        Some(delay) => (3, delay),
    }
}

#[cfg(test)]
mod tests;

//! The downloads under way. A later one of the same item, and a change of the
//! user's that replaces its file, or everything, end one: it lands on nothing.

use std::collections::{BTreeMap, BTreeSet};
use std::mem;
use std::sync::atomic::{AtomicU64, Ordering};

use concord_common::event::SUPERSEDED;
use concord_proto::types::ResourcePhase;
use concord_proto::ApiError;
use serde::Serialize;
use serde_json::{json, Value as Json};
use tokio::sync::oneshot;

use crate::api::Topic;
use crate::files::{module_entry, profile_entries, script_entry, Changes};
use crate::state::State;
use crate::worker::Worker;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) enum Item {
    Profile(i64),
    Script(i64),
    RuleSet(i64),
    Module(i64),
    IconSet(i64),
    /// Named as the Core's `geo.update` takes it, which shows its progress.
    Geo(&'static str),
}

impl Item {
    /// In `UPDATING`, and the `updatingKey` it has in `lib/models/`.
    pub fn key(self) -> String {
        match self {
            Item::Profile(id) => format!("profile_{id}"),
            Item::Script(id) => format!("script_{id}"),
            Item::RuleSet(id) => format!("rule_provider_{id}"),
            Item::Module(id) => format!("mitm_module_{id}"),
            Item::IconSet(id) => format!("icon_set_{id}"),
            Item::Geo(kind) => format!("geo_resource_{kind}"),
        }
    }

    /// None for a rule set: only a download writes the file of one with a URL.
    /// An icon set has none.
    fn entry(self) -> Option<String> {
        match self {
            Item::Profile(id) => {
                let [config, _] = profile_entries(id);
                Some(config)
            }
            Item::Script(id) => Some(script_entry(id)),
            Item::Module(id) => Some(module_entry(id)),
            Item::RuleSet(_) | Item::IconSet(_) | Item::Geo(_) => None,
        }
    }
}

/// The key of each download under way, and `profiles` while every subscription
/// is updated.
pub(crate) const UPDATING: Topic<BTreeSet<String>> = Topic::new("updating");

/// Why the last download of each failed, until its next one begins. Not of a subscription.
pub(crate) const UPDATE_FAILURES: Topic<Vec<Failure>> = Topic::new("update_failures");

/// One of many, under the key it has in the topic `updating`.
#[derive(Clone, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UpdateFailure"))]
pub(crate) struct Failure {
    item: String,
    message: String,
    /// As an error of the Core has it.
    data: Json,
}

impl Failure {
    pub fn of(item: Item, ApiError { message, data }: ApiError) -> Self {
        Failure {
            item: item.key(),
            message,
            data: json!(data),
        }
    }
}

#[derive(Default)]
pub(crate) struct Downloads {
    items: BTreeSet<(Item, u64)>,
    waiting: BTreeSet<(Item, u64)>,
    failures: BTreeMap<Item, Failure>,
    geo_ends: BTreeMap<Item, oneshot::Sender<ApiError>>,
    pub all_profiles: bool,
}

impl Downloads {
    pub fn has(&self, download: (Item, u64)) -> bool {
        self.items.contains(&download)
    }

    pub fn is_any_for(&self, item: Item) -> bool {
        self.items.iter().any(|(under_way, _)| *under_way == item)
    }

    /// Whether it is under way now, which it is not where another one of its item is.
    fn begin(&mut self, download: (Item, u64)) -> bool {
        let is_free = !self.is_any_for(download.0);
        if is_free {
            self.waiting.retain(|(item, _)| *item != download.0);
            self.failures.remove(&download.0);
            self.items.insert(download);
        }
        is_free
    }

    pub fn waiting(&self) -> Vec<(Item, u64)> {
        self.waiting.iter().copied().collect()
    }

    pub fn end_replaced(&mut self, files: &Changes) {
        let replaced = |item: Item| item.entry().is_some_and(|entry| files.changes(&entry));
        for downloads in [&mut self.items, &mut self.waiting] {
            downloads.retain(|(item, _)| !replaced(*item));
        }
        self.failures.retain(|item, _| !replaced(*item));
    }

    pub fn end_all(&mut self) {
        self.items.clear();
        self.waiting.clear();
        self.failures.clear();
        self.geo_ends.clear();
    }

    pub fn end_deleted(&mut self, item: Item) {
        for downloads in [&mut self.items, &mut self.waiting] {
            downloads.retain(|(other, _)| *other != item);
        }
        self.failures.remove(&item);
    }

    /// Gets why it failed, or closes.
    pub fn geo_end(&mut self, item: Item) -> oneshot::Receiver<ApiError> {
        let (told, ended) = oneshot::channel();
        self.geo_ends.insert(item, told);
        ended
    }

    pub fn take_geo(&mut self, item: Item, phase: ResourcePhase, error: String) {
        if phase == ResourcePhase::Updating {
            self.begin((item, next()));
            return;
        }
        self.items.retain(|(under_way, _)| *under_way != item);
        self.failures.remove(&item);
        let told = self.geo_ends.remove(&item);
        if phase == ResourcePhase::Failed && error != SUPERSEDED {
            let error = ApiError::internal(error);
            if let Some(told) = told {
                let _ = told.send(error.clone());
            }
            self.failures.insert(item, Failure::of(item, error));
        }
    }

    pub fn forget_geo(&mut self) {
        let is_geo = |item: &Item| matches!(item, Item::Geo(_));
        self.items.retain(|(item, _)| !is_geo(item));
        self.failures.retain(|item, _| !is_geo(item));
        self.geo_ends.clear();
    }

    pub fn forget_moved(&mut self, former_links: &Json, links: &Json) {
        self.failures.retain(|item, _| match item {
            Item::Geo(kind) => {
                let kind = kind.to_lowercase();
                former_links[&kind] == links[&kind]
            }
            _ => true,
        });
    }

    pub fn failures(&self) -> Vec<Failure> {
        self.failures.values().cloned().collect()
    }

    pub fn keys(&self) -> BTreeSet<String> {
        let all = self.all_profiles.then(|| "profiles".to_owned());
        let items = self.items.iter().map(|(item, _)| item);
        let items = items.map(|item| item.key());
        items.chain(all).collect()
    }
}

pub(crate) struct Mark<'a> {
    state: &'a Worker<State>,
    pub download: (Item, u64),
}

pub(crate) fn next() -> u64 {
    static LAST: AtomicU64 = AtomicU64::new(0);
    LAST.fetch_add(1, Ordering::Relaxed)
}

impl<'a> Mark<'a> {
    fn new(state: &'a Worker<State>, item: Item) -> Self {
        let download = (item, next());
        Mark { state, download }
    }

    pub async fn start(state: &'a Worker<State>, item: Item) -> Result<Self, ApiError> {
        let mark = Mark::new(state, item);
        let download = mark.download;
        let started = state.change(move |state| {
            let items = &mut state.downloads.items;
            items.retain(|(under_way, _)| *under_way != item);
            state.downloads.begin(download);
            Ok(())
        });
        started.await?;
        Ok(mark)
    }

    /// None where one is under way, or `may_start` turns it down in that same turn.
    pub async fn start_if(
        state: &'a Worker<State>,
        item: Item,
        may_start: impl FnOnce(&State) -> crate::Result<bool> + Send + 'static,
    ) -> Result<Option<Self>, ApiError> {
        let mark = Mark::new(state, item);
        let download = mark.download;
        let started = state.change(move |state| {
            let may_start = !state.downloads.is_any_for(item) && may_start(state)?;
            Ok(may_start && state.downloads.begin(download))
        });
        Ok(started.await?.then_some(mark))
    }

    pub fn leave_to_core(self) {
        mem::forget(self);
    }

    pub async fn fail(self, error: ApiError, waits_for_config: bool) -> Result<(), ApiError> {
        let download = self.download;
        let failed = self.state.change(move |state| {
            let downloads = &mut state.downloads;
            downloads.geo_ends.remove(&download.0);
            if !downloads.items.remove(&download) {
                return Ok(());
            }
            if waits_for_config {
                downloads.waiting.insert(download);
            }
            if !matches!(download.0, Item::Profile(_)) {
                let failure = Failure::of(download.0, error);
                downloads.failures.insert(download.0, failure);
            }
            Ok(())
        });
        // Its end would come after a retry that began meanwhile, and end that.
        mem::forget(self);
        failed.await
    }

    pub async fn resume(
        state: &'a Worker<State>,
        download: (Item, u64),
    ) -> Result<Option<Self>, ApiError> {
        let mark = Mark { state, download };
        let resumed = state.change(move |state| {
            let downloads = &mut state.downloads;
            Ok(downloads.waiting.remove(&download) && downloads.begin(download))
        });
        Ok(resumed.await?.then_some(mark))
    }

    /// Without those under way, which are left to who began them.
    pub async fn start_all(
        state: &'a Worker<State>,
        pick: impl FnOnce(&mut State) -> crate::Result<Vec<Item>> + Send + 'static,
    ) -> Result<Vec<Self>, ApiError> {
        let number = next();
        let started = state.change(move |state| {
            let mut items = pick(state)?;
            items.retain(|item| state.downloads.begin((*item, number)));
            Ok(items)
        });
        let items = started.await?;
        let downloads = items.into_iter().map(|item| (item, number));
        Ok(downloads.map(|download| Mark { state, download }).collect())
    }
}

impl Drop for Mark<'_> {
    fn drop(&mut self) {
        let download = self.download;
        drop(self.state.change(move |state| {
            state.downloads.items.remove(&download);
            Ok(())
        }));
    }
}

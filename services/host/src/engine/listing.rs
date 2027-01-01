//! The groups of the config that runs, and where a pick in them leads.

use std::collections::BTreeSet;
use std::ops::Deref;
use std::sync::Arc;

use concord_config::group::GroupKind;
use concord_proto::types::{GroupInfo, ProxyDelta, ProxyGroups};
use concord_proto::ApiError;
use query::groups::now;
use serde_json::Value as Json;

use super::control::Engine;
use super::delays::{Batch, Tests};
use crate::record::Record;
use crate::relay::Caller;
use crate::schema::PROFILES;
use crate::settings::Settings;

type Answer<T> = Result<T, ApiError>;

const PICKS_ITSELF: [GroupKind; 3] = [GroupKind::UrlTest, GroupKind::Fallback, GroupKind::Smart];

#[derive(Default)]
pub(super) struct Listing {
    all: query::groups::Listing,
    /// By group, which may name a member that is gone.
    pub picks: Json,
}

impl Deref for Listing {
    type Target = query::groups::Listing;

    fn deref(&self) -> &Self::Target {
        &self.all
    }
}

impl Listing {
    pub fn new(listed: ProxyGroups, picks: Json) -> Self {
        let all = listed.into();
        Listing { all, picks }
    }

    #[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
    pub fn clear(&mut self) {
        self.all = Default::default();
    }

    #[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
    pub fn change(&mut self, change: ProxyDelta) {
        // One that turns from a group into a node is both removed and listed.
        for name in &change.removed {
            self.all.groups.remove(name);
            self.all.nodes.remove(name);
        }
        if let Some(order) = change.order {
            self.all.order = order;
        }
        self.all.add(change.groups, change.nodes);
    }

    /// None for a group that picks by itself until a Core says what, though one is pinned.
    pub fn selected<'a>(&'a self, group: &'a GroupInfo) -> &'a str {
        let now = now(group);
        let mut picks_itself = PICKS_ITSELF.iter().map(|kind| kind.display_name());
        if picks_itself.any(|kind| kind == group.kind) {
            return now;
        }
        let picked = self.picks[&group.name].as_str().unwrap_or_default();
        let mut members = self.members(group).peekable();
        let is_member = members.peek().is_none() || members.any(|name| name == picked);
        if !picked.is_empty() && is_member {
            picked
        } else {
            now
        }
    }

    /// What a delay test of the member `name` of `group` measures.
    pub fn tested<'a>(
        &'a self,
        group: &'a GroupInfo,
        name: &'a str,
        usual: &'a str,
    ) -> (&'a str, &'a str) {
        let selected = |group| self.selected(group);
        self.all.tested(group, name, usual, selected)
    }
}

impl Engine {
    pub(super) async fn settings_and_picks(&self) -> Answer<(Settings, Json)> {
        let picked = self.sources.state.run(|state| {
            let settings = state.settings();
            let current = settings.current_profile();
            let row = current.map(|id| Record::find(&state.database.conn, &PROFILES, id));
            let row = row.transpose()?.flatten();
            let picks = row.and_then(|row| row.json("selected_map"));
            Ok((settings, picks.unwrap_or_default()))
        });
        picked.await
    }

    /// Of the config the Core runs, with the picks as they are saved.
    pub(super) async fn listing(&self, core: &Caller) -> Answer<(Settings, Listing)> {
        let listed = core.call("proxy.groups", "{}").result::<ProxyGroups>();
        let (settings, picks) = self.settings_and_picks().await?;
        Ok((settings, Listing::new(listed.await?, picks)))
    }

    pub(super) async fn test(
        self: Arc<Self>,
        settings: &Settings,
        listing: &Listing,
        groups: &[(&GroupInfo, Vec<&str>)],
    ) -> Answer<()> {
        let usual = settings.patch().text("test-url");
        let mut seen = BTreeSet::new();
        let mut batches: Vec<Batch> = vec![];
        for (group, names) in groups {
            for name in names {
                let (proxy, url) = listing.tested(group, name, usual);
                if !seen.insert((url, proxy)) {
                    continue;
                }
                match batches.last_mut().filter(|batch| batch.url == url) {
                    Some(batch) => batch.proxies.push(proxy.to_owned()),
                    None => batches.push(Batch {
                        url: url.to_owned(),
                        proxies: vec![proxy.to_owned()],
                    }),
                }
            }
        }
        let queued = true;
        self.test_delays(Tests { batches, queued }).await
    }
}

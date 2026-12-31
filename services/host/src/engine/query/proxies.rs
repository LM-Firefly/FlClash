use std::collections::BTreeSet;
use std::sync::Arc;

use concord_proto::types::{GroupInfo, ProxyStates};
use concord_proto::{ApiError, ErrorData};
use query::groups::{picks_in, Proxies};
use query::status::Picked;
use query::{named, View};

use super::{Answer, Asker, Nodes, Pick, GROUP_NEEDED};
use crate::engine::app::Asked;
use crate::engine::control::Engine;
use crate::engine::listing::Listing;
use crate::settings::Settings;
use crate::updates::no_core;

type Chosen<'a> = Vec<(&'a GroupInfo, Vec<&'a str>)>;

/// Each of `all` with its name as `view` has it, by which it is asked for.
fn seen<'a, T>(all: Vec<T>, view: View, name: impl Fn(&T) -> &'a str) -> Vec<(String, T)> {
    let seen = |one: T| (view.row(name(&one).to_owned()), one);
    all.into_iter().map(seen).collect()
}

fn chosen<'a>(
    listing: &'a Listing,
    settings: &Settings,
    of: &Nodes,
    view: View,
) -> Answer<Chosen<'a>> {
    let mut groups = listing.told(settings.patch().text("mode"));
    let mut chosen_group = None;
    if let Some(group) = &of.group {
        let seen = seen(groups, view, |group| &group.name);
        let (name, one) = named("group", group, &seen, |(name, _)| name, |_| None)?;
        groups = vec![*one];
        chosen_group = Some(name.clone());
    }
    let members = |group| listing.members(group).collect::<Vec<_>>();
    let chosen = groups.into_iter().map(|group| (group, members(group)));
    let mut chosen: Chosen = chosen.collect();
    if let Some(name) = &of.name {
        let names: BTreeSet<_> = chosen
            .iter()
            .flat_map(|(_, names)| names)
            .copied()
            .collect();
        let seen = seen(names.into_iter().collect(), view, |name| name);
        let found = named("proxy", name, &seen, |(name, _)| name, |_| None);
        let (_, one) = *found.map_err(|error| match (&error.data, chosen_group) {
            (ErrorData::NotFound { .. }, Some(group)) => ApiError {
                message: format!("\"{group}\" has no proxy called \"{name}\""),
                ..error
            },
            _ => error,
        })?;
        chosen.retain(|(_, names)| names.contains(&one));
        chosen.iter_mut().for_each(|(_, names)| *names = vec![one]);
    }
    Ok(chosen)
}

impl Engine {
    pub(in crate::engine) async fn proxies(
        self: &Arc<Self>,
        by: Asker,
        of: Nodes,
    ) -> Answer<Proxies> {
        let view = by.sees(self)?;
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let states = core.call("proxy.states", "{}").result::<ProxyStates>();
        let (settings, listing) = self.listing(&core).await?;
        let states = states.await?;
        let usual = settings.patch().text("test-url");
        let chosen = chosen(&listing, &settings, &of, view)?;
        let selected = |group| listing.selected(group);
        let groups = listing.groups(chosen, states, usual, selected);
        Ok(Proxies { groups })
    }

    pub(in crate::engine) async fn test_named(
        self: &Arc<Self>,
        by: Asker,
        of: Nodes,
    ) -> Answer<Proxies> {
        let view = by.sees(self)?;
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let (settings, listing) = self.listing(&core).await?;
        let groups = chosen(&listing, &settings, &of, view)?;
        self.clone().test(&settings, &listing, &groups).await?;
        self.proxies(by, of).await
    }

    pub(in crate::engine) async fn pick_named(
        self: &Arc<Self>,
        by: Asker,
        pick: Pick,
    ) -> Answer<Picked> {
        let view = by.sees(self)?;
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let (settings, listing) = self.listing(&core).await?;
        let profile = settings.current_profile();
        let profile = profile.ok_or_else(|| ApiError::not_found("profile", "current"))?;
        let is_named = pick.group.is_some();
        let of = Nodes {
            name: Some(pick.name),
            group: pick.group,
        };
        let groups = chosen(&listing, &settings, &of, view)?;
        let group = picks_in(groups.iter().map(|(group, _)| *group), is_named);
        let group = group.map_err(|why| ApiError::rejected_because(GROUP_NEEDED, why))?;
        // Each has the one that was named, and no other.
        let picked = Picked {
            group: group.name.clone(),
            name: groups[0].1.concat(),
        };
        let done = self.pick(profile, picked.group.clone(), picked.name.clone());
        done.await?;
        self.tell_app(Asked::Picked);
        Ok(picked)
    }

    /// The node that has `name` as `view` shows it, by the name the Core has for it.
    pub(in crate::engine) async fn node_named(
        &self,
        name: &str,
        group: Option<&str>,
        view: View,
    ) -> Answer<String> {
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let (settings, listing) = self.listing(&core).await?;
        let of = Nodes {
            name: Some(name.to_owned()),
            group: group.map(str::to_owned),
        };
        let groups = chosen(&listing, &settings, &of, view)?;
        let found = groups.first().map(|(_, names)| names.concat());
        found.ok_or_else(|| ApiError::not_found("proxy", name))
    }
}

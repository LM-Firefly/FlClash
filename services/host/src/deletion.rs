use std::collections::BTreeSet;

use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use serde_json::Value as Json;

use crate::follow::{Aimed, Outbounds};
use crate::list::{self, Ids};
use crate::proxies;
use crate::proxy_providers;
use crate::recipe::{group_options, line, row, texts};
use crate::record::Record;
use crate::references::{server_outbounds, Change};
use crate::schema::{CUSTOM_PROXIES, PROXY_GROUPS, RULES};
use crate::settings::shown;
use crate::Result;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Groups {
    profile: i64,
    ids: Vec<i64>,
}

#[derive(Serialize)]
pub(crate) struct Deleted {
    groups: Vec<String>,
    rules: Vec<String>,
    /// The proxies that went through a group, and go by themselves now.
    fronts: Vec<String>,
}

struct Deletion {
    after: Outbounds,
    gone: Vec<i64>,
}

pub(crate) fn groups(tx: &Connection, groups: Groups) -> Result<Deleted> {
    proxy_providers::adopt(tx, groups.profile)?;
    let deletion = Deletion::of(tx, &groups)?;
    let deleted = deletion.told(tx, &groups.ids)?;
    deletion.after.write(tx)?;
    let ids = deletion.gone;
    list::delete(tx, &PROXY_GROUPS, &Ids { ids })?;
    Ok(deleted)
}

/// Those of these proxies of the app's that the profile names.
pub(crate) fn used(before: &Outbounds, proxies: &BTreeSet<String>) -> Result<BTreeSet<String>> {
    let mut after = before.clone();
    after.change(&Change::Remove(proxies), false)?;
    let mut used = BTreeSet::new();
    let was = before.rules.iter().chain(&before.dialers);
    for (was, now) in was.zip(after.rules.iter().chain(&after.dialers)) {
        used.extend(was.at.clone().filter(|_| now.at.is_none()));
    }
    let mut compare = |was: &Record, now: &Record, column| {
        let [was, now] = [was, now].map(|row| row.json(column).unwrap_or_default());
        used.extend(gone(&was, &now).map(str::to_owned));
    };
    for (was, now) in before.groups.iter().zip(&after.groups) {
        compare(was, now, "proxies");
        compare(was, now, "definition");
    }
    compare(&before.profile, &after.profile, "exit_targets");
    let own = before.overrides();
    let dialers = [own.tailscale_dialer().map(str::to_owned), own.ntp_dialer()];
    let dialers = dialers.into_iter().flatten();
    used.extend(dialers.filter(|name| proxies.contains(name)));
    for server in own.dns_servers() {
        used.extend(dialed(&server, proxies));
    }
    Ok(used)
}

fn gone<'a>(was: &'a Json, now: &'a Json) -> impl Iterator<Item = &'a str> {
    let listed = was.as_array().into_iter().flatten();
    let listed = listed.filter(|name| !now.as_array().is_some_and(|now| now.contains(name)));
    let fields = was.as_object().into_iter().flatten();
    let fields = fields.filter(|(key, _)| now.get(key.as_str()).is_none());
    let gone = listed.chain(fields.map(|(_, name)| name));
    gone.filter_map(Json::as_str)
}

fn dialed(server: &str, proxies: &BTreeSet<String>) -> Vec<String> {
    let names = |removed: &BTreeSet<String>| {
        let left = Change::Remove(removed).server(server);
        let mut outbounds = server_outbounds(&left).into_iter();
        left != server || outbounds.any(|name| removed.contains(&name))
    };
    if !names(proxies) {
        return vec![];
    }
    let each = proxies.iter();
    let each = each.filter(|name| names(&BTreeSet::from([(*name).clone()])));
    each.cloned().collect()
}

impl Deletion {
    fn of(conn: &Connection, groups: &Groups) -> Result<Self> {
        let before = Outbounds::read(conn, groups.profile)?;
        // As the deletion adopts them, the providers outlast the groups.
        let entries = before.overrides();
        let entries = entries.section(proxy_providers::ENTRIES);
        let sources = proxy_providers::sources(conn)?;
        let any_provider = proxy_providers::provides_any(entries, &before.groups, &sources);
        let empty_already = empty(&before.groups, any_provider);
        let mut deletion = Deletion {
            after: before,
            gone: vec![],
        };
        deletion.take(&groups.ids)?;
        // The Core refuses all of a config with a group that has no member.
        loop {
            let mut emptied = empty(&deletion.after.groups, any_provider);
            emptied.retain(|id| !empty_already.contains(id));
            if emptied.is_empty() {
                return Ok(deletion);
            }
            deletion.take(&emptied)?;
        }
    }

    /// To be read before it is done.
    fn told(&self, conn: &Connection, asked: &[i64]) -> Result<Deleted> {
        let mut deleted = Deleted {
            groups: vec![],
            rules: vec![],
            fronts: vec![],
        };
        for id in self.gone.iter().filter(|id| !asked.contains(id)) {
            let group = Record::read(conn, &PROXY_GROUPS, *id)?;
            deleted.groups.push(group.text("name").to_owned());
        }
        let gone = |aimed: &&Aimed| aimed.at.is_none();
        for rule in self.after.rules.iter().filter(gone) {
            let rule = row(conn, &RULES, rule.id)?.unwrap_or_default();
            deleted.rules.push(shown(&line(&rule, None)));
        }
        for dialer in self.after.dialers.iter().filter(gone) {
            let proxy = row(conn, &CUSTOM_PROXIES, dialer.id)?.unwrap_or_default();
            deleted.fronts.push(proxies::name(&proxy["definition"]));
        }
        Ok(deleted)
    }

    fn take(&mut self, ids: &[i64]) -> Result<()> {
        let groups = std::mem::take(&mut self.after.groups).into_iter();
        let (going, kept): (Vec<_>, _) = groups.partition(|group| ids.contains(&group.id()));
        self.after.groups = kept;
        self.gone.extend(going.iter().map(Record::id));
        let names = going.iter().map(|group| group.text("name").to_owned());
        self.after.change(&Change::Remove(&names.collect()), true)
    }
}

/// The groups in which the Core would find neither proxies nor a provider.
fn empty(groups: &[Record], any_provider: bool) -> Vec<i64> {
    let named = |group: &Record, column| group.json(column).iter().flat_map(texts).next().is_some();
    let empty = groups.iter().filter(|group| {
        let options = group_options(&group.json("definition").unwrap_or_default());
        !named(group, "proxies")
            && !named(group, "use")
            && options["include-all-proxies"] != true
            && !(options["include-all-providers"] == true && any_provider)
    });
    empty.map(Record::id).collect()
}

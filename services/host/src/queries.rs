//! What a page reads for itself, when it is not in a topic every client gets.

use std::collections::{BTreeSet, HashSet};

use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use serde_json::Value as Json;

use crate::deletion;
use crate::follow::{ids, Outbounds};
use crate::proxies;
use crate::proxy_providers;
use crate::recipe::{self, named_rule_sets, override_rule_sets, Overrides};
use crate::record::Record;
use crate::rows::{self, Rows};
use crate::schema::{Table, CUSTOM_PROXIES, PROFILES, PROXY_DIALERS, PROXY_GROUPS, RULES};
use crate::snapshot::STORED;
use crate::Result;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Empty {}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Profile {
    pub(crate) profile: i64,
}

/// `profile` is absent for the global rules.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Rules {
    pub(crate) profile: Option<i64>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Except {
    except: Option<i64>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Named {
    name: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Names {
    names: BTreeSet<String>,
}

impl Named {
    pub(crate) fn of(name: impl Into<String>) -> Self {
        Named { name: name.into() }
    }
}

impl Names {
    pub(crate) fn of(names: impl IntoIterator<Item = String>) -> Self {
        Names {
            names: names.into_iter().collect(),
        }
    }
}

/// Overrides as a custom profile's row has them, saved or not.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Given {
    overrides: Json,
}

#[derive(Serialize)]
pub(crate) struct OverrideNames {
    rule_sets: Vec<String>,
    dns: Vec<String>,
    ntp: Option<String>,
}

const CUSTOM_PROFILES: &str = "SELECT id FROM profiles WHERE type = 'custom'";

pub(crate) fn all(table: &Table) -> impl FnOnce(&Connection, Empty) -> Result<Rows> {
    let stored = STORED.iter().find(|stored| stored.table.name == table.name);
    let stored = stored.expect("a table with a list of its own");
    |conn, _| rows::read(conn, stored.table, stored.clause, [])
}

pub(crate) fn groups(conn: &Connection, of: Profile) -> Result<Rows> {
    let clause = "WHERE profile_id = ? ORDER BY \"order\" NULLS LAST, id";
    rows::read(conn, &PROXY_GROUPS, clause, [of.profile])
}

pub(crate) fn group_count(conn: &Connection, of: Profile) -> Result<i64> {
    let sql = "SELECT count(*) FROM proxy_groups WHERE profile_id = ?";
    Ok(conn.query_row(sql, [of.profile], |row| row.get(0))?)
}

pub(crate) fn group_names(conn: &Connection, of: Except) -> Result<BTreeSet<String>> {
    let sql = "SELECT name FROM proxy_groups WHERE profile_id IS NOT ?";
    let mut query = conn.prepare(sql)?;
    let names = query.query_map([of.except], |row| row.get(0))?;
    Ok(names.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn rules(conn: &Connection, of: Rules) -> Result<Rows> {
    let clause = "WHERE profile_id IS ? ORDER BY \"order\" NULLS LAST, id";
    rows::read(conn, &RULES, clause, [of.profile])
}

/// A profile's own rules, then the global ones it keeps.
pub(crate) fn added_rules(conn: &Connection, of: Profile) -> Result<Rows> {
    let clause = "WHERE (profile_id IS NULL OR profile_id = ?1)
         AND id NOT IN (SELECT rule_id FROM disabled_rules WHERE profile_id = ?1)
         ORDER BY profile_id IS NULL, \"order\" NULLS LAST, id";
    rows::read(conn, &RULES, clause, [of.profile])
}

pub(crate) fn disabled_rules(conn: &Connection, of: Profile) -> Result<Vec<i64>> {
    let mut query = conn.prepare("SELECT rule_id FROM disabled_rules WHERE profile_id = ?")?;
    let rules = query.query_map([of.profile], |row| row.get(0))?;
    Ok(rules.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn dials(conn: &Connection, of: Profile) -> Result<Rows> {
    let clause = "WHERE profile_id = ?";
    rows::read(conn, &PROXY_DIALERS, clause, [of.profile])
}

/// The profiles whose config takes proxies from the profile named so.
pub(crate) fn provider_users(conn: &Connection, of: Named) -> Result<Vec<i64>> {
    let mut users = vec![];
    for profile in ids(conn, CUSTOM_PROFILES)? {
        let groups = recipe::rows(groups(conn, Profile { profile })?);
        let overrides = overrides(conn, profile)?;
        let entries = overrides.section(proxy_providers::ENTRIES);
        let written = proxy_providers::written(entries, &groups);
        if written.iter().any(|provider| provider.source == of.name) {
            users.push(profile);
        }
    }
    Ok(users)
}

/// Only custom profiles are offered the app's rule sets: another's rule that
/// names one means its subscription's own.
pub(crate) fn rule_set_users(conn: &Connection, of: Named) -> Result<Vec<i64>> {
    let mut users = vec![];
    for profile in ids(conn, CUSTOM_PROFILES)? {
        let own = Rules {
            profile: Some(profile),
        };
        let rules = recipe::rows(rules(conn, own)?);
        if named_rule_sets(&rules, &overrides(conn, profile)?).contains(&of.name) {
            users.push(profile);
        }
    }
    Ok(users)
}

/// The profiles that hold one of the app's proxies, go out through it, or name it. Where a
/// custom profile's own group has the name, the name stands for that group.
pub(crate) fn proxy_users(conn: &Connection, of: Names) -> Result<Vec<i64>> {
    let mut users = used_proxies(conn, &of)?;
    users.retain(|(_, used)| !used.is_empty());
    Ok(users.into_iter().map(|(profile, _)| profile).collect())
}

pub(crate) fn used_proxies(conn: &Connection, of: &Names) -> Result<Vec<(i64, BTreeSet<String>)>> {
    let proxies = recipe::rows(rows::read(conn, &CUSTOM_PROXIES, "", [])?);
    let proxies = proxies.iter();
    let proxies = proxies.map(|proxy| (recipe::id(proxy), proxies::name(&proxy["definition"])));
    let asked: Vec<_> = proxies
        .filter(|(_, name)| of.names.contains(name))
        .collect();
    let among = |holds: &dyn Fn(i64) -> bool| -> BTreeSet<String> {
        let held = asked.iter().filter(|(id, _)| holds(*id));
        held.map(|(_, name)| name.clone()).collect()
    };
    let mut users = vec![];
    for profile in ids(
        conn,
        "SELECT id FROM profiles WHERE type <> 'custom' ORDER BY id",
    )? {
        let own = overrides(conn, profile)?;
        users.push((profile, among(&|id| own.links(&HashSet::from([id])))));
    }
    for profile in ids(conn, CUSTOM_PROFILES)? {
        let own = Outbounds::read(conn, profile)?;
        let groups = own.groups.iter();
        let groups: BTreeSet<_> = groups.map(|group| group.text("name").to_owned()).collect();
        let listed = own.overrides().profile_proxies();
        let mut used = deletion::used(&own, &(&of.names - &groups))?;
        used.extend(among(&|id| listed.contains(&id)));
        users.push((profile, used));
    }
    Ok(users)
}

pub(crate) fn override_names(_: &Connection, given: Given) -> Result<OverrideNames> {
    let overrides = Overrides::own(&given.overrides);
    Ok(OverrideNames {
        rule_sets: override_rule_sets(&overrides),
        dns: overrides.dns_outbounds(),
        ntp: overrides.ntp_dialer(),
    })
}

fn overrides(conn: &Connection, profile: i64) -> Result<Overrides> {
    let profile = Record::find(conn, &PROFILES, profile)?;
    let own = profile.and_then(|profile| profile.json("overrides"));
    Ok(Overrides::own(&own.unwrap_or_default()))
}

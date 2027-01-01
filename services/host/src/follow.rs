//! Where rows and settings name another row, for when its name changes or it goes.

use std::collections::HashMap;

use concord_proto::ApiError;
use rusqlite::{params, Connection};
use serde_json::Value as Json;

use crate::proxy_providers;
use crate::recipe::Overrides;
use crate::record::Record;
use crate::references::{server_outbounds, Change, Fate, Rename};
use crate::schema::{PROFILES, PROXY_GROUPS};
use crate::settings::LINKS;
use crate::Result;

/// Renames a group of `profile` where its other rows and settings name it.
pub(crate) fn group(tx: &Connection, profile: i64, rename: Rename, renamed: i64) -> Result<()> {
    let mut named = Outbounds::read(tx, profile)?;
    named.groups.retain(|group| group.id() != renamed);
    named.keeps_dns_exits(&rename)?;
    named.change(&Change::Rename(rename), true)?;
    named.write(tx)
}

/// Renames one of the app's proxies where custom profiles name it. In one whose
/// own group has either name, the name stands for that group.
pub(crate) fn proxy(tx: &Connection, rename: Rename) -> Result<()> {
    let users = "SELECT id FROM profiles WHERE type = 'custom' AND id NOT IN
         (SELECT profile_id FROM proxy_groups WHERE name IN (?, ?))";
    let mut query = tx.prepare(users)?;
    let users = query.query_map([rename.from, rename.to], |row| row.get(0))?;
    for profile in users.collect::<rusqlite::Result<Vec<_>>>()? {
        let mut named = Outbounds::read(tx, profile)?;
        named.keeps_dns_exits(&rename)?;
        named.change(&Change::Rename(rename), false)?;
        named.write(tx)?;
    }
    Ok(())
}

/// Keeps the name that links to one of the app's proxies show for it once it is gone.
pub(crate) fn links(tx: &Connection, proxy: i64, name: &str) -> Result<()> {
    for id in ids(tx, "SELECT id FROM profiles WHERE type <> 'custom'")? {
        let mut profile = Record::read(tx, &PROFILES, id)?;
        let Some(mut overrides) = profile.json("overrides") else {
            continue;
        };
        for table in LINKS {
            let links = overrides.get_mut(table).and_then(Json::as_object_mut);
            for (_, link) in links.into_iter().flatten() {
                if link["proxy"] == proxy {
                    link["name"] = name.into();
                }
            }
        }
        profile.put_json("overrides", &overrides)?;
        profile.write(tx)?;
    }
    Ok(())
}

/// A rule or a dialer and the outbound it goes to, or None once it goes with it.
#[derive(Clone)]
pub(crate) struct Aimed {
    pub id: i64,
    pub at: Option<String>,
    is_changed: bool,
}

/// All that names outbounds in a custom profile.
#[derive(Clone)]
pub(crate) struct Outbounds {
    pub groups: Vec<Record>,
    pub rules: Vec<Aimed>,
    /// By the id of the proxy that dials.
    pub dialers: Vec<Aimed>,
    pub profile: Record,
}

impl Outbounds {
    pub fn read(conn: &Connection, profile: i64) -> Result<Self> {
        let aimed = |sql: &str| -> Result<Vec<Aimed>> {
            let mut query = conn.prepare(sql)?;
            let aimed = query.query_map([profile], |row| {
                Ok(Aimed {
                    id: row.get(0)?,
                    at: row.get(1)?,
                    is_changed: false,
                })
            })?;
            Ok(aimed.collect::<rusqlite::Result<_>>()?)
        };
        let groups = format!(
            "SELECT id FROM proxy_groups WHERE profile_id = {profile}
             ORDER BY \"order\" NULLS LAST, id"
        );
        let groups = ids(conn, &groups)?.into_iter();
        Ok(Outbounds {
            groups: groups
                .map(|id| Record::read(conn, &PROXY_GROUPS, id))
                .collect::<Result<_>>()?,
            rules: aimed(
                "SELECT id, rule_target FROM rules
                 WHERE profile_id = ? AND rule_target IS NOT NULL ORDER BY \"order\" NULLS LAST, id",
            )?,
            dialers: aimed("SELECT proxy_id, target FROM proxy_dialers WHERE profile_id = ?")?,
            profile: Record::read(conn, &PROFILES, profile)?,
        })
    }

    pub fn change(&mut self, change: &Change, is_group: bool) -> Result<()> {
        let mut members = HashMap::new();
        for row in &mut self.groups {
            let listed = row.json("proxies");
            members.insert(
                row.text("name").to_owned(),
                listed.clone().unwrap_or_default(),
            );
            if let Some(mut proxies) = listed {
                change.list(Some(&mut proxies));
                row.put_json("proxies", &proxies)?;
            }
            if let Some(mut definition) = row.json("definition") {
                change.field(Some(&mut definition), "default-selected");
                change.field(Some(&mut definition), "empty-fallback");
                row.put_json("definition", &definition)?;
            }
        }
        for aimed in self.rules.iter_mut().chain(&mut self.dialers) {
            let fate = aimed.at.as_deref().map(|name| change.of(name));
            let at = match fate {
                None | Some(Fate::Stays) => continue,
                Some(Fate::Becomes(to)) => Some(to.to_owned()),
                Some(Fate::Goes) => None,
            };
            (aimed.at, aimed.is_changed) = (at, true);
        }
        let profile = &mut self.profile;
        if let Some(mut overrides) = profile.json("overrides") {
            change.overrides(&mut overrides);
            profile.put_json("overrides", &overrides)?;
        }
        if let Some(mut exits) = profile.json("exit_targets") {
            change.values(Some(&mut exits));
            profile.put_json("exit_targets", &exits)?;
        }
        change.picks(profile, &members)?;
        if is_group {
            change.group(profile)?;
        }
        Ok(())
    }

    pub fn write(self, tx: &Connection) -> Result<()> {
        for group in self.groups {
            group.write(tx)?;
        }
        let profile = self.profile.id();
        for (aimed, table, target, key) in [
            (self.rules, "rules", "rule_target", "id"),
            (self.dialers, "proxy_dialers", "target", "proxy_id"),
        ] {
            let of = format!("WHERE profile_id = ? AND {key} = ?");
            let mut delete = tx.prepare(&format!("DELETE FROM {table} {of}"))?;
            let mut update = tx.prepare(&format!("UPDATE {table} SET {target} = ? {of}"))?;
            for Aimed { id, at, .. } in aimed.into_iter().filter(|aimed| aimed.is_changed) {
                match at {
                    Some(to) => update.execute(params![to, profile, id])?,
                    None => delete.execute([profile, id])?,
                };
            }
        }
        self.profile.write(tx)
    }

    /// The Core decodes a server's fragment before it splits it, so no spelling
    /// keeps an exit whose name has `&` or `=`.
    fn keeps_dns_exits(&self, rename: &Rename) -> Result<()> {
        let names = |server: &str, name| server_outbounds(server).iter().any(|exit| exit == name);
        let change = Change::Rename(*rename);
        let servers = self.overrides().dns_servers();
        let mut exits = servers.iter().filter(|server| names(server, rename.from));
        if exits.all(|server| names(&change.server(server), rename.to)) {
            return Ok(());
        }
        let why = "a DNS server goes out through it, and no such name can have & or =";
        Err(ApiError::rejected_because("dns_exit_unusable", why).into())
    }

    pub fn overrides(&self) -> Overrides {
        Overrides::own(&self.profile.json("overrides").unwrap_or_default())
    }
}

/// Renames a rule set where custom profiles name it, as only they are offered one.
pub(crate) fn rule_set(tx: &Connection, rename: &Rename) -> Result<()> {
    let custom = "profile_id IN (SELECT id FROM profiles WHERE type = 'custom')";
    let sql = format!(
        "UPDATE rules SET rule_provider = ? WHERE rule_action = 'RULE_SET' AND rule_provider = ?
         AND {custom}"
    );
    tx.execute(&sql, [rename.to, rename.from])?;
    let change = Change::Rename(*rename);
    let mut nesting = tx.prepare(&format!(
        "SELECT id, content FROM rules WHERE rule_action IN ('AND', 'OR', 'NOT', 'SUB_RULE')
         AND content IS NOT NULL AND {custom}"
    ))?;
    let nesting = nesting.query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?;
    let nesting: Vec<(i64, String)> = nesting.collect::<rusqlite::Result<_>>()?;
    let mut update = tx.prepare("UPDATE rules SET content = ? WHERE id = ?")?;
    for (id, content) in nesting {
        let renamed = change.nested(&content);
        if renamed != content {
            update.execute(params![renamed, id])?;
        }
    }
    for id in ids(tx, "SELECT id FROM profiles WHERE type = 'custom'")? {
        let mut profile = Record::read(tx, &PROFILES, id)?;
        if let Some(mut overrides) = profile.json("overrides") {
            change.rule_sets(&mut overrides);
            profile.put_json("overrides", &overrides)?;
        }
        profile.write(tx)?;
    }
    Ok(())
}

/// Custom profiles take proxies from another by its label.
pub(crate) fn profile(tx: &Connection, rename: Rename) -> Result<()> {
    for id in ids(tx, "SELECT id FROM profiles WHERE type = 'custom'")? {
        proxy_providers::follow(tx, id, rename)?;
    }
    Ok(())
}

pub(crate) fn ids(tx: &Connection, sql: &str) -> Result<Vec<i64>> {
    let mut query = tx.prepare(sql)?;
    let ids = query.query_map([], |row| row.get(0))?;
    Ok(ids.collect::<rusqlite::Result<_>>()?)
}

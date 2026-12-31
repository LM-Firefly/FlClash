use concord_proto::ApiError;
use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::follow;
use crate::icons;
use crate::list::{self, Move, Owner, Run};
use crate::proxy_providers;
use crate::record::{Record, Update};
use crate::references::Rename;
use crate::schema::PROXY_GROUPS;
use crate::Result;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Insert {
    profile: i64,
    runs: Vec<Run>,
}

pub(crate) fn insert(tx: &Connection, insert: Insert) -> Result<()> {
    let owner = Owner::Profile(insert.profile);
    list::insert(tx, &PROXY_GROUPS, owner, &insert.runs)?;
    let rows = || insert.runs.iter().flat_map(|run| &run.rows);
    named_apart(tx, insert.profile, rows())?;
    proxy_providers::adopt(tx, insert.profile)?;
    for row in rows() {
        if let Some(icon) = row.get("definition").and_then(|group| group.get("icon")) {
            used(tx, icon)?;
        }
    }
    Ok(())
}

pub(crate) fn replace(tx: &Connection, profile: i64, rows: &[Map<String, Json>]) -> Result<()> {
    list::replace(tx, &PROXY_GROUPS, Owner::Profile(profile), rows)?;
    named_apart(tx, profile, rows)?;
    proxy_providers::adopt(tx, profile)
}

pub(crate) fn update(tx: &Connection, update: Update) -> Result<bool> {
    let found = Record::expected(tx, &PROXY_GROUPS, update.id, &update.edit)?;
    let Some(mut group) = found else {
        return Ok(false);
    };
    let from = group.text("name").to_owned();
    group.apply(&update.edit, &["profile_id", "order"])?;
    let to = group.text("name").to_owned();
    if let Some(definition) = group.json("definition") {
        used(tx, &definition["icon"])?;
    }
    let profile = tx.query_row(
        "SELECT profile_id FROM proxy_groups WHERE id = ?",
        [update.id],
        |row| row.get(0),
    )?;
    // Before as well, so one the edit takes out of its last group stays listed.
    proxy_providers::adopt(tx, profile)?;
    if from != to {
        follow::group(
            tx,
            profile,
            Rename {
                from: &from,
                to: &to,
            },
            update.id,
        )?;
    }
    group.write(tx)?;
    if from != to {
        only(tx, profile, &to)?;
    }
    proxy_providers::adopt(tx, profile)?;
    Ok(true)
}

pub(crate) fn place(tx: &Connection, moved: Move) -> Result<()> {
    list::place(tx, &PROXY_GROUPS, &moved)
}

fn named_apart<'a>(
    tx: &Connection,
    profile: i64,
    rows: impl IntoIterator<Item = &'a Map<String, Json>>,
) -> Result<()> {
    for row in rows {
        only(tx, profile, row["name"].as_str().unwrap_or_default())?;
    }
    Ok(())
}

fn only(tx: &Connection, profile: i64, name: &str) -> Result<()> {
    let sql = "SELECT count(*) FROM proxy_groups WHERE profile_id = ? AND name = ?";
    let count: i64 = tx.query_row(sql, params![profile, name], |row| row.get(0))?;
    if count > 1 {
        return Err(ApiError::conflict("name_taken", "another group has this name").into());
    }
    Ok(())
}

fn used(tx: &Connection, icon: &Json) -> Result<()> {
    match icon.as_str() {
        None | Some("") => Ok(()),
        Some(url) => icons::used(tx, url),
    }
}

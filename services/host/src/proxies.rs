use std::collections::HashMap;

use rusqlite::types::Value;
use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::follow;
use crate::list::{self, Ids, Move, Owner, Run};
use crate::names::NODE;
use crate::order::first_keys;
use crate::record::{self, Record, Update};
use crate::references::Rename;
use crate::schema::CUSTOM_PROXIES;
use crate::settings::shown;
use crate::snapshot::stored;
use crate::Result;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Insert {
    runs: Vec<Run>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Replace {
    rows: Vec<Map<String, Json>>,
}

/// Which proxy one goes through in a profile, by itself when `target` is null.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Dial {
    profile: i64,
    proxy: i64,
    target: Option<String>,
}

pub(crate) fn insert(tx: &Connection, insert: Insert) -> Result<()> {
    list::insert(tx, &CUSTOM_PROXIES, Owner::All, &insert.runs)?;
    let rows = insert.runs.iter().flat_map(|run| &run.rows);
    NODE.apart(tx, rows.map(name_in).collect::<Result<Vec<_>>>()?)
}

pub(crate) fn append(tx: &Connection, rows: Vec<Map<String, Json>>) -> Result<()> {
    let names = rows.iter().map(name_in).collect::<Result<Vec<_>>>()?;
    list::append(tx, &CUSTOM_PROXIES, Owner::All, rows)?;
    NODE.apart(tx, names)
}

/// As it is stored, which may be given as text too.
fn name_in(row: &Map<String, Json>) -> Result<String> {
    let definition = row.get("definition").unwrap_or(&Json::Null);
    Ok(match stored(&CUSTOM_PROXIES, "definition", definition)? {
        Value::Text(definition) => name_of(&definition),
        _ => String::new(),
    })
}

/// Keeps the rows it is given again, since a deleted one takes its dialers along.
pub(crate) fn replace(tx: &Connection, replace: Replace) -> Result<()> {
    let mut given = HashMap::new();
    for row in &replace.rows {
        let id = row.get("id").unwrap_or(&Json::Null);
        if let Value::Integer(id) = stored(&CUSTOM_PROXIES, "id", id)? {
            given.insert(id, name_in(row)?);
        }
    }
    for id in follow::ids(tx, "SELECT id FROM custom_proxies")? {
        let Some(to) = given.get(&id) else {
            record::delete(tx, &CUSTOM_PROXIES, id)?;
            continue;
        };
        let stored = Record::read(tx, &CUSTOM_PROXIES, id)?.json("definition");
        if name(&stored.unwrap_or_default()) == *to {
            given.remove(&id);
        }
    }
    for (row, key) in replace.rows.iter().zip(first_keys(usize::MAX)) {
        record::upsert(tx, &CUSTOM_PROXIES, row, &[("order", key.into())])?;
    }
    NODE.apart(tx, given.into_values())
}

pub(crate) fn update(tx: &Connection, update: Update) -> Result<bool> {
    let found = Record::expected(tx, &CUSTOM_PROXIES, update.id, &update.edit)?;
    let Some(mut proxy) = found else {
        return Ok(false);
    };
    let from = name(&proxy.json("definition").unwrap_or_default());
    proxy.apply(&update.edit, &["order"])?;
    let to = name(&proxy.json("definition").unwrap_or_default());
    if from != to {
        let rename = Rename {
            from: &from,
            to: &to,
        };
        follow::proxy(tx, rename)?;
        follow::links(tx, update.id, &to)?;
    }
    proxy.write(tx)?;
    NODE.apart(tx, (from != to).then_some(to))?;
    Ok(true)
}

pub(crate) fn name_of(definition: &str) -> String {
    name(&serde_json::from_str(definition).unwrap_or_default())
}

/// As the groups that hold it name it.
pub(crate) fn name(definition: &Json) -> String {
    match &definition["name"] {
        Json::Null => String::new(),
        name => shown(name),
    }
}

pub(crate) fn place(tx: &Connection, moved: Move) -> Result<()> {
    list::place(tx, &CUSTOM_PROXIES, &moved)
}

pub(crate) fn delete(tx: &Connection, proxies: Ids) -> Result<()> {
    list::delete(tx, &CUSTOM_PROXIES, &proxies)
}

const DIAL: &str = "INSERT INTO proxy_dialers (profile_id, proxy_id, target) VALUES (?, ?, ?)
    ON CONFLICT (profile_id, proxy_id) DO UPDATE SET target = excluded.target";

pub(crate) fn dial(tx: &Connection, dial: Dial) -> Result<()> {
    let row = params![dial.profile, dial.proxy, dial.target];
    if dial.target.is_some() {
        tx.execute(DIAL, row)?;
    } else {
        let sql = "DELETE FROM proxy_dialers WHERE profile_id = ? AND proxy_id = ?";
        tx.execute(sql, [dial.profile, dial.proxy])?;
    }
    Ok(())
}

pub(crate) fn undial(tx: &Connection, profile: i64) -> Result<()> {
    let sql = "DELETE FROM proxy_dialers WHERE profile_id = ?";
    tx.execute(sql, [profile])?;
    Ok(())
}

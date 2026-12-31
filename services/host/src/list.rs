use concord_proto::ApiError;
use rusqlite::types::Value;
use rusqlite::{params, Connection, OptionalExtension};
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::order::{first_keys, keys_between};
use crate::record;
use crate::schema::Table;
use crate::snapshot::columns;
use crate::Result;

/// New rows in a row's place in the list: after the one with the id `after`,
/// or first.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "RowRun"))]
pub(crate) struct Run {
    after: Option<i64>,
    pub rows: Vec<Map<String, Json>>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Ids {
    pub ids: Vec<i64>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Move {
    id: i64,
    after: Option<i64>,
}

/// Which rows of a table that sorts them by key make up one list.
#[derive(Clone, Copy)]
pub(crate) enum Owner {
    /// The table has no profiles' rows apart.
    All,
    Profile(i64),
    NoProfile,
}

impl Owner {
    fn of(tx: &Connection, table: &Table, id: i64) -> Result<Self> {
        let owned = columns(table).any(|column| column == "profile_id");
        let column = if owned { "profile_id" } else { "0" };
        let sql = format!("SELECT {column} FROM {} WHERE id = ?", table.name);
        let owner = tx.query_row(&sql, [id], |row| row.get(0)).optional()?;
        let owner: Option<i64> =
            owner.ok_or_else(|| ApiError::not_found(table.name, id.to_string()))?;
        Ok(match owner {
            _ if !owned => Owner::All,
            Some(profile) => Owner::Profile(profile),
            None => Owner::NoProfile,
        })
    }

    fn clause(self) -> String {
        match self {
            Owner::All => "true".into(),
            Owner::Profile(profile) => format!("profile_id = {profile}"),
            Owner::NoProfile => "profile_id IS NULL".into(),
        }
    }

    fn column(self) -> Option<(&'static str, Value)> {
        match self {
            Owner::All => None,
            Owner::Profile(profile) => Some(("profile_id", Value::Integer(profile))),
            Owner::NoProfile => Some(("profile_id", Value::Null)),
        }
    }
}

struct List {
    rows: Vec<(i64, Option<String>)>,
}

impl List {
    fn read(tx: &Connection, table: &Table, owner: Owner) -> Result<Self> {
        let sql = format!(
            "SELECT id, \"order\" FROM {} WHERE {} ORDER BY \"order\" NULLS LAST, id",
            table.name,
            owner.clause(),
        );
        let mut query = tx.prepare(&sql)?;
        let rows = query.query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?;
        Ok(List {
            rows: rows.collect::<rusqlite::Result<_>>()?,
        })
    }

    fn keys(&self, after: Option<i64>, count: usize) -> Result<Vec<String>> {
        let next = match after {
            None => 0,
            Some(id) => {
                let index = self.rows.iter().position(|(row, _)| *row == id);
                index.ok_or_else(|| ApiError::not_found("row", id.to_string()))? + 1
            }
        };
        let order = |(_, order): &(i64, Option<String>)| order.clone();
        let low = self.rows[..next].iter().rev().find_map(order);
        let high = self.rows.get(next).and_then(order);
        let keys = keys_between(low.as_deref(), high.as_deref(), count);
        Ok(keys.ok_or_else(|| ApiError::conflict("order", "the list has no place there"))?)
    }
}

pub(crate) fn insert(tx: &Connection, table: &Table, owner: Owner, runs: &[Run]) -> Result<()> {
    let list = List::read(tx, table, owner)?;
    for run in runs {
        let keys = list.keys(run.after, run.rows.len())?;
        put(tx, table, owner, &run.rows, keys)?;
    }
    Ok(())
}

pub(crate) fn append(
    tx: &Connection,
    table: &Table,
    owner: Owner,
    rows: Vec<Map<String, Json>>,
) -> Result<()> {
    let list = List::read(tx, table, owner)?;
    let after = list.rows.last().map(|(id, _)| *id);
    let keys = list.keys(after, rows.len())?;
    put(tx, table, owner, &rows, keys)
}

pub(crate) fn replace(
    tx: &Connection,
    table: &Table,
    owner: Owner,
    rows: &[Map<String, Json>],
) -> Result<()> {
    let sql = format!("DELETE FROM {} WHERE {}", table.name, owner.clause());
    tx.execute(&sql, [])?;
    put(tx, table, owner, rows, first_keys(rows.len()))
}

fn put(
    tx: &Connection,
    table: &Table,
    owner: Owner,
    rows: &[Map<String, Json>],
    keys: impl IntoIterator<Item = String>,
) -> Result<()> {
    for (row, key) in rows.iter().zip(keys) {
        let order = [("order", Value::Text(key))].into_iter();
        let fixed: Vec<_> = order.chain(owner.column()).collect();
        record::insert(tx, table, row, &fixed)?;
    }
    Ok(())
}

pub(crate) fn place(tx: &Connection, table: &Table, moved: &Move) -> Result<()> {
    let mut list = List::read(tx, table, Owner::of(tx, table, moved.id)?)?;
    list.rows.retain(|(id, _)| *id != moved.id);
    let key = list.keys(moved.after, 1)?.remove(0);
    let sql = format!("UPDATE {} SET \"order\" = ? WHERE id = ?", table.name);
    tx.execute(&sql, params![key, moved.id])?;
    Ok(())
}

pub(crate) fn delete(tx: &Connection, table: &Table, rows: &Ids) -> Result<()> {
    let mut delete = tx.prepare(&format!("DELETE FROM {} WHERE id = ?", table.name))?;
    for id in &rows.ids {
        delete.execute([id])?;
    }
    Ok(())
}

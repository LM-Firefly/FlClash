use concord_proto::ApiError;
use rusqlite::types::Value;
use rusqlite::{params_from_iter, Connection};
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::schema::{quoted, Table};
use crate::snapshot::{columns, is_json, position, readable, stored, Row};
use crate::Result;

/// Single values of a row, each named by its column and, in a JSON column, by
/// the keys down to it as in a JSON pointer: `overrides/dns/enable`.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Edit {
    /// Columns as the client last saw them. The edit is dropped, not refused,
    /// when the row is gone or differs in one.
    #[serde(default)]
    pub expect: Map<String, Json>,
    #[serde(default)]
    pub set: Map<String, Json>,
    /// Takes a key away, which setting it to null does not.
    #[serde(default)]
    pub unset: Vec<String>,
}

impl Edit {
    pub fn names(&self, column: &str) -> bool {
        let mut paths = self.set.keys().chain(&self.unset);
        paths.any(|path| path.split('/').next() == Some(column))
    }
}

/// `file` is what the client wrote to `temp/` for the row.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Create {
    pub row: Map<String, Json>,
    pub file: Option<String>,
}

impl Create {
    pub fn id(&self) -> Result<i64> {
        let id = self.row.get("id").and_then(Json::as_i64);
        id.ok_or_else(|| refused("id"))
    }

    pub fn text(&self, column: &str) -> &str {
        let value = self.row.get(column).and_then(Json::as_str);
        value.unwrap_or_default()
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Update {
    pub id: i64,
    #[serde(flatten)]
    pub edit: Edit,
    pub file: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Delete {
    pub id: i64,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Order {
    pub ids: Vec<i64>,
}

pub(crate) fn reorder(tx: &Connection, table: &Table, order: &Order) -> Result<()> {
    let sql = format!("UPDATE {} SET \"order\" = ? WHERE id = ?", table.name);
    let mut update = tx.prepare(&sql)?;
    for (index, id) in (0i64..).zip(&order.ids) {
        update.execute([index, *id])?;
    }
    Ok(())
}

pub(crate) fn delete(tx: &Connection, table: &Table, id: i64) -> Result<()> {
    tx.execute(&format!("DELETE FROM {} WHERE id = ?", table.name), [id])?;
    Ok(())
}

/// A row as it was read and as a command is to leave it.
#[derive(Clone)]
pub(crate) struct Record {
    table: &'static Table,
    id: i64,
    before: Row,
    row: Row,
}

impl Record {
    pub fn read(tx: &Connection, table: &'static Table, id: i64) -> Result<Self> {
        let record = Self::find(tx, table, id)?;
        record.ok_or_else(|| ApiError::not_found(table.name, id.to_string()).into())
    }

    pub fn find(tx: &Connection, table: &'static Table, id: i64) -> Result<Option<Self>> {
        let (mut rows, _) = readable(tx, table, "WHERE id = ?", [id])?;
        Ok(rows.pop().map(|row| Record {
            table,
            id,
            before: row.clone(),
            row,
        }))
    }

    /// The row `edit` is for, or None once it is not what the client expects.
    pub fn expected(
        tx: &Connection,
        table: &'static Table,
        id: i64,
        edit: &Edit,
    ) -> Result<Option<Self>> {
        if edit.expect.is_empty() {
            return Self::read(tx, table, id).map(Some);
        }
        let Some(record) = Self::find(tx, table, id)? else {
            return Ok(None);
        };
        for (column, value) in &edit.expect {
            let (column, keys) = record.locate(column, &[])?;
            if !keys.is_empty() {
                return Err(refused(column));
            }
            if *record.get(column) != stored(table, column, value)? {
                return Ok(None);
            }
        }
        Ok(Some(record))
    }

    /// `closed` names the columns that only another command changes.
    pub fn apply(&mut self, edit: &Edit, closed: &[&str]) -> Result<()> {
        for (path, value) in &edit.set {
            let (column, keys) = self.locate(path, closed)?;
            if keys.is_empty() {
                self.put(column, stored(self.table, column, value)?);
                continue;
            }
            let mut root = self.json(column).unwrap_or(Json::Null);
            let mut place = &mut root;
            for key in keys {
                if place.is_null() {
                    *place = Json::Object(Map::new());
                }
                let Json::Object(map) = place else {
                    return Err(refused(path));
                };
                place = map.entry(key).or_insert(Json::Null);
            }
            *place = value.clone();
            self.put_json(column, &root)?;
        }
        for path in &edit.unset {
            let (column, mut keys) = self.locate(path, closed)?;
            let Some(last) = keys.pop() else {
                return Err(refused(path));
            };
            let Some(mut root) = self.json(column) else {
                continue;
            };
            let parent = keys.iter().try_fold(&mut root, |at, key| at.get_mut(key));
            if let Some(Json::Object(map)) = parent {
                map.shift_remove(&last);
                self.put_json(column, &root)?;
            }
        }
        Ok(())
    }

    fn locate(&self, path: &str, closed: &[&str]) -> Result<(&'static str, Vec<String>)> {
        let mut parts = path.split('/');
        let column = parts.next().unwrap_or_default();
        let found = columns(self.table).find(|name| *name == column);
        let Some(column) = found.filter(|name| *name != "id" && !closed.contains(name)) else {
            return Err(refused(path));
        };
        let keys = parts.map(|key| key.replace("~1", "/").replace("~0", "~"));
        let keys: Vec<_> = keys.collect();
        if !keys.is_empty() && !is_json(self.table, column) {
            return Err(refused(path));
        }
        Ok((column, keys))
    }

    pub fn id(&self) -> i64 {
        self.id
    }

    pub fn get(&self, column: &str) -> &Value {
        &self.row[position(self.table, column)]
    }

    pub fn text(&self, column: &str) -> &str {
        match self.get(column) {
            Value::Text(text) => text,
            _ => "",
        }
    }

    pub fn json(&self, column: &str) -> Option<Json> {
        serde_json::from_str(self.text(column)).ok()
    }

    pub fn put(&mut self, column: &str, value: Value) {
        self.row[position(self.table, column)] = value;
    }

    pub fn put_json(&mut self, column: &str, json: &Json) -> Result<()> {
        self.put(column, stored(self.table, column, json)?);
        Ok(())
    }

    pub fn write(self, tx: &Connection) -> Result<()> {
        let values = columns(self.table).zip(&self.before).zip(&self.row);
        let (names, mut values): (Vec<_>, Vec<_>) = values
            .filter(|((_, before), value)| before != value)
            .map(|((name, _), value)| (format!("\"{name}\" = ?"), value.clone()))
            .unzip();
        if names.is_empty() {
            return Ok(());
        }
        let sql = format!(
            "UPDATE {} SET {} WHERE id = ?",
            self.table.name,
            names.join(", ")
        );
        values.push(Value::Integer(self.id));
        tx.execute(&sql, params_from_iter(values))?;
        Ok(())
    }
}

/// Inserts a new row from `given`, its columns by name, and `fixed`, which it
/// may not name. A column in neither takes the table's default.
pub(crate) fn insert(
    tx: &Connection,
    table: &Table,
    given: &Map<String, Json>,
    fixed: &[(&'static str, Value)],
) -> Result<()> {
    put(tx, table, given, fixed, "")
}

/// As [`insert`], or over the row that has the id already.
pub(crate) fn upsert(
    tx: &Connection,
    table: &Table,
    given: &Map<String, Json>,
    fixed: &[(&'static str, Value)],
) -> Result<()> {
    let columns = columns(table).filter(|column| *column != "id");
    let columns = columns.map(|column| format!("\"{column}\" = excluded.\"{column}\""));
    let columns = columns.collect::<Vec<_>>().join(", ");
    let clause = format!("ON CONFLICT (id) DO UPDATE SET {columns}");
    put(tx, table, given, fixed, &clause)
}

fn put(
    tx: &Connection,
    table: &Table,
    given: &Map<String, Json>,
    fixed: &[(&'static str, Value)],
    clause: &str,
) -> Result<()> {
    let mut names = vec![];
    let mut values = vec![];
    for name in given.keys() {
        let known = columns(table).any(|column| column == name);
        if !known || fixed.iter().any(|(column, _)| column == name) {
            return Err(refused(name));
        }
    }
    for column in columns(table) {
        let fixed = fixed.iter().find(|(name, _)| *name == column);
        let definition = table.definition(column);
        let value = match (fixed, given.get(column)) {
            (Some((_, value)), _) => value.clone(),
            (None, Some(json)) => stored(table, column, json)?,
            (None, None) if definition.contains("NOT NULL") => {
                if definition.contains("DEFAULT") {
                    continue;
                }
                return Err(refused(column));
            }
            (None, None) => continue,
        };
        names.push(column);
        values.push(value);
    }
    let sql = format!(
        "INSERT INTO {} ({}) VALUES ({}) {clause}",
        table.name,
        quoted(names.iter().copied()),
        vec!["?"; names.len()].join(", "),
    );
    tx.execute(&sql, params_from_iter(values))?;
    Ok(())
}

pub(crate) fn refused(path: &str) -> crate::Error {
    ApiError::invalid_field(path, format!("{path} cannot be set this way")).into()
}

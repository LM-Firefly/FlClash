use rusqlite::types::Value;
use rusqlite::{Connection, Params};
use serde::ser::{SerializeMap, SerializeSeq};
use serde::{Serialize, Serializer};
use serde_json::value::RawValue;

use crate::schema::Table;
use crate::snapshot::{columns, is_json, readable, Row};
use crate::Result;

/// Rows as a client reads them: each an object by column name, a JSON column as
/// the JSON it holds.
pub(crate) struct Rows {
    table: &'static Table,
    rows: Vec<Row>,
}

/// Leaves out a row this build cannot read, where the table allows that.
pub(crate) fn read(
    conn: &Connection,
    table: &'static Table,
    clause: &str,
    params: impl Params,
) -> Result<Rows> {
    let (rows, _) = readable(conn, table, clause, params)?;
    Ok(Rows { table, rows })
}

impl Serialize for Rows {
    fn serialize<S: Serializer>(&self, serializer: S) -> std::result::Result<S::Ok, S::Error> {
        let mut list = serializer.serialize_seq(Some(self.rows.len()))?;
        for row in &self.rows {
            list.serialize_element(&Object(self.table, row))?;
        }
        list.end()
    }
}

struct Object<'a>(&'static Table, &'a Row);

impl Serialize for Object<'_> {
    fn serialize<S: Serializer>(&self, serializer: S) -> std::result::Result<S::Ok, S::Error> {
        let mut object = serializer.serialize_map(Some(self.1.len()))?;
        for (column, value) in columns(self.0).zip(self.1) {
            match value {
                Value::Integer(value) => object.serialize_entry(column, value)?,
                Value::Real(value) => object.serialize_entry(column, value)?,
                Value::Text(text) => match raw(self.0, column, text) {
                    Some(json) => object.serialize_entry(column, json)?,
                    None => object.serialize_entry(column, text)?,
                },
                Value::Null | Value::Blob(_) => object.serialize_entry(column, &())?,
            }
        }
        object.end()
    }
}

fn raw<'a>(table: &Table, column: &str, text: &'a str) -> Option<&'a RawValue> {
    let json = is_json(table, column).then(|| serde_json::from_str(text));
    json?.ok()
}

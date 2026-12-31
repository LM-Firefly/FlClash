use std::collections::BTreeMap;

use rusqlite::Connection;
use serde::Deserialize;

use crate::api::Topic;
use crate::Result;

pub(crate) const TABLE: &str = "remembered";
/// What the app last found. The keys and the values are its own.
pub(crate) const REMEMBERED: Topic<BTreeMap<String, String>> = Topic::new(TABLE);

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Found {
    key: String,
    value: String,
}

pub(crate) fn all(conn: &Connection) -> Result<BTreeMap<String, String>> {
    if !conn.table_exists(None, TABLE)? {
        return Ok(BTreeMap::new());
    }
    let mut select = conn.prepare("SELECT key, value FROM remembered")?;
    let rows = select.query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn put(tx: &Connection, Found { key, value }: Found) -> Result<()> {
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS remembered
             (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)",
    )?;
    let put = "INSERT OR REPLACE INTO remembered (key, value) VALUES (?, ?)";
    tx.execute(put, [key, value])?;
    Ok(())
}

/// Takes it out of a backup: it is true of this device alone.
pub(crate) fn forget(copy: &Connection) -> Result<()> {
    copy.execute_batch("PRAGMA secure_delete = ON; DROP TABLE IF EXISTS remembered")?;
    Ok(())
}

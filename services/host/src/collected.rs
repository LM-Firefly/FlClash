use std::path::Path;
use std::{fs, io};

use concord_proto::types::Picks;
use rusqlite::{Connection, OptionalExtension};

use crate::{Error, Result};

/// Outlasts a profile, which a backup may bring back while the Core still runs it.
pub(crate) const TABLE: &str = "collected_picks";

pub(crate) fn upto(conn: &Connection, profile: i64) -> Result<u64> {
    if !conn.table_exists(None, TABLE)? {
        return Ok(0);
    }
    let select = "SELECT seq FROM collected_picks WHERE profile_id = ?";
    let seq = conn.query_row(select, [profile], |row| row.get::<_, i64>(0));
    Ok(seq.optional()?.unwrap_or_default() as u64)
}

pub(crate) fn put(tx: &Connection, profile: i64, seq: u64) -> Result<()> {
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS collected_picks
             (profile_id INTEGER NOT NULL PRIMARY KEY, seq INTEGER NOT NULL)",
    )?;
    let put = "INSERT OR REPLACE INTO collected_picks (profile_id, seq) VALUES (?, ?)";
    tx.execute(put, [profile, seq as i64])?;
    Ok(())
}

pub(crate) fn saved(accepted: &Path) -> Result<Picks> {
    match fs::read(accepted) {
        Ok(header) => Ok(serde_json::from_slice(&header).unwrap_or_default()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(Picks::default()),
        Err(error) => Err(Error::io(accepted)(error)),
    }
}

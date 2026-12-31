//! The settings of a restore, or of an upgrade that made rows of some of them,
//! committed with those rows and kept until they are saved too. Any other build
//! only sees a table it does not know.

use md5::{Digest, Md5};
use rusqlite::{Connection, OptionalExtension};

use crate::files::hex;
use crate::Result;

pub(crate) const TABLE: &str = "pending_settings";

pub(crate) struct Pending {
    pub config: String,
    /// Tells whether the store still holds what `config` was to replace.
    over: String,
}

impl Pending {
    pub fn new(config: String, over: Option<&str>) -> Self {
        Pending {
            config,
            over: digest(over),
        }
    }

    pub fn put(&self, tx: &Connection) -> Result<()> {
        tx.execute_batch(
            "DROP TABLE IF EXISTS pending_settings;
             CREATE TABLE pending_settings (config TEXT NOT NULL, over TEXT NOT NULL);",
        )?;
        let insert = "INSERT INTO pending_settings (config, over) VALUES (?, ?)";
        tx.execute(insert, [&self.config, &self.over])?;
        Ok(())
    }

    pub fn read(conn: &Connection) -> Result<Option<Self>> {
        if !conn.table_exists(None, TABLE)? {
            return Ok(None);
        }
        let select = "SELECT config, over FROM pending_settings";
        let read = conn.query_row(select, [], |row| {
            Ok(Pending {
                config: row.get(0)?,
                over: row.get(1)?,
            })
        });
        Ok(read.optional()?)
    }

    pub fn replaces(&self, stored: Option<&str>) -> bool {
        self.over == digest(stored)
    }
}

pub(crate) fn forget(conn: &Connection) -> Result<()> {
    Ok(conn.execute_batch("DROP TABLE IF EXISTS pending_settings")?)
}

fn digest(text: Option<&str>) -> String {
    hex(&Md5::digest(text.unwrap_or_default()))
}

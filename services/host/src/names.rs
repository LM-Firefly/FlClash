//! What is found by its name, which only one of its kind may have.

use std::collections::HashMap;

use concord_proto::ApiError;
use rusqlite::Connection;

use crate::{proxies, Result};

pub(crate) struct Named {
    kind: &'static str,
    sql: &'static str,
    name: fn(String) -> String,
}

pub(crate) const SCRIPT: Named = Named {
    kind: "script",
    sql: "SELECT label FROM scripts",
    name: |label| label,
};

pub(crate) const RULE_SET: Named = Named {
    kind: "rule set",
    sql: "SELECT label FROM clash_providers WHERE kind = 'rule'",
    name: |label| label,
};

pub(crate) const NODE: Named = Named {
    kind: "node",
    sql: "SELECT definition FROM custom_proxies",
    name: |definition| proxies::name_of(&definition),
};

impl Named {
    /// Refuses the names a write `gave` where others have them too. Those older versions stored
    /// twice stay.
    pub fn apart(&self, tx: &Connection, gave: impl IntoIterator<Item = String>) -> Result<()> {
        let mut gave: HashMap<_, _> = gave.into_iter().map(|name| (name, false)).collect();
        if gave.is_empty() {
            return Ok(());
        }
        let mut query = tx.prepare(self.sql)?;
        let stored = query.query_map([], |row| row.get::<_, Option<String>>(0))?;
        for stored in stored {
            let name = (self.name)(stored?.unwrap_or_default());
            let Some(is_held) = gave.get_mut(&name) else {
                continue;
            };
            if std::mem::replace(is_held, true) {
                let why = format!("There is already a {} called \"{name}\"", self.kind);
                return Err(ApiError::conflict("name_taken", why).into());
            }
        }
        Ok(())
    }
}

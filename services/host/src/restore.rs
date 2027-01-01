use std::collections::BTreeSet;
use std::path::Path;
use std::{fs, io};

use rusqlite::types::Value;
use rusqlite::{params, params_from_iter, Connection};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value as Json};

use crate::backup::CONFIG;
use crate::database::{read_backup, FILE};
use crate::files::{self, Changes};
use crate::follow::ids;
use crate::order::first_keys;
use crate::schema::{self, quoted, Table};
use crate::settings::pending::Pending;
use crate::settings::{held, legacy};
use crate::snapshot::{columns, position, Row, Snapshot, STORED};
use crate::state::State;
use crate::{Error, Result};

/// `from` is a directory in `temp/` laid out like the data directory.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Restore {
    pub from: String,
    pub source: Source,
    /// The settings these rows were among, which no longer have them.
    #[serde(skip)]
    pub settings: Option<Pending>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "RestoreSource"))]
#[serde(rename_all = "snake_case")]
pub(crate) enum Source {
    /// What a backup unpacks to. Only `all` takes the icon sets and settings.
    Archive { all: bool },
    /// Rows from before there was a database, see [`Snapshot::from_json`].
    /// They delete none, as a newer build may have left others here.
    Rows(Json),
}

#[derive(Debug, Default, PartialEq, Serialize)]
pub(crate) struct Restored {
    /// The one of the backup, where nothing can listen on it.
    pub port_reset: Option<Json>,
    pub rows: bool,
}

pub(crate) fn run(state: &mut State, restore: Restore) -> Result<Restored> {
    let staging = files::staged(&state.database.home.files, &restore.from)?;
    let replaces = matches!(restore.source, Source::Archive { .. });
    let (snapshot, config) = match restore.source {
        Source::Archive { all } => read_archive(&state.database.conn, &staging, all)?,
        Source::Rows(rows) => (Some(Snapshot::from_json(&rows)?), None),
    };
    let put_in = |tx: &Connection, files: &mut Changes| match &snapshot {
        Some(snapshot) => change(tx, files, &staging, snapshot, replaces),
        None => Ok(()),
    };
    let port_reset = match config {
        Some(config) => state.restore(config, put_in)?,
        None => {
            state.write(|tx, files| {
                put_in(tx, files)?;
                restore.settings.map_or(Ok(()), |settings| settings.put(tx))
            })?;
            None
        }
    };
    if snapshot.is_some() {
        state.downloads.end_all();
        if replaces {
            let _ = state.database.sweep();
        }
    }
    Ok(Restored {
        rows: snapshot.is_some(),
        port_reset,
    })
}

type Config = Map<String, Json>;

/// A backup from before the database has all of it in `config.json`.
fn read_archive(
    conn: &Connection,
    staging: &Path,
    all: bool,
) -> Result<(Option<Snapshot>, Option<Config>)> {
    let path = staging.join(CONFIG);
    let text = fs::read_to_string(&path).map_err(|error| match error.kind() {
        io::ErrorKind::NotFound | io::ErrorKind::InvalidData => Error::InvalidBackup,
        _ => Error::io(&path)(error),
    })?;
    let mut config: Config = serde_json::from_str(&text).map_err(|_| Error::InvalidBackup)?;
    let version = config.get("version").map_or(Some(0), Json::as_i64);
    let snapshot = match version.ok_or(Error::InvalidBackup)? {
        ..0 => return Err(Error::InvalidBackup),
        0 => {
            let rows = legacy::split(conn, &mut config, staging, staging)?;
            rows.map(|rows| Snapshot::from_json(&rows)).transpose()?
        }
        held::VERSION => {
            let database = staging.join(FILE).is_file();
            database.then(|| read_backup(staging, all)).transpose()?
        }
        _ => return Err(Error::NewerBackup),
    };
    Ok((snapshot, all.then_some(config)))
}

fn change(
    tx: &Connection,
    files: &mut Changes,
    staging: &Path,
    snapshot: &Snapshot,
    replaces: bool,
) -> Result<()> {
    let before = files::rule_set_names(tx)?;
    files.restore(tx, staging, snapshot)?;
    write(tx, snapshot, replaces)?;
    for name in before.difference(&files::rule_set_names(tx)?) {
        files.drop_rule_set(name);
    }
    Ok(())
}

fn write(tx: &Connection, snapshot: &Snapshot, replaces: bool) -> Result<()> {
    // Backups taken while foreign keys were off may carry orphaned rows.
    tx.pragma_update(None, "defer_foreign_keys", true)?;
    let tables = STORED.iter().map(|stored| stored.table);
    if replaces {
        for table in tables.clone().rev() {
            if table.name != schema::ICON_SETS.name || snapshot.of(table).is_some() {
                clear(tx, table)?;
            }
        }
    }
    for table in tables {
        let Some(rows) = snapshot.of(table) else {
            continue;
        };
        put(tx, table, &reordered(table, rows, replaces))?;
        if is_keyed(table) && !replaces {
            move_behind(tx, table, rows)?;
        }
    }
    delete_orphans(tx)
}

/// With a `WHERE`, or SQLite empties the table without telling who watches it.
fn clear(tx: &Connection, table: &Table) -> Result<()> {
    Ok(tx.execute_batch(&format!("DELETE FROM {} WHERE true", table.name))?)
}

fn is_keyed(table: &Table) -> bool {
    table.columns.contains(&("order", "TEXT NULL"))
}

fn reordered(table: &Table, rows: &[Row], replaces: bool) -> Vec<Row> {
    let mut rows = rows.to_vec();
    let mut assign = |orders: &mut dyn Iterator<Item = Value>| {
        let order = position(table, "order");
        for (row, value) in rows.iter_mut().zip(orders) {
            row[order] = value;
        }
    };
    match table.name {
        _ if is_keyed(table) => assign(&mut first_keys(usize::MAX).map(Value::Text)),
        "profiles" if replaces => assign(&mut (0..).map(Value::Integer)),
        _ => {}
    }
    rows
}

fn put(tx: &Connection, table: &Table, rows: &[Row]) -> Result<()> {
    let names: Vec<_> = columns(table).collect();
    let updates: Vec<_> = names
        .iter()
        .map(|name| format!("\"{name}\" = excluded.\"{name}\""))
        .collect();
    let mut insert = tx.prepare(&format!(
        "INSERT INTO {} ({}) VALUES ({}) ON CONFLICT ({}) DO UPDATE SET {}",
        table.name,
        quoted(names.iter().copied()),
        vec!["?"; names.len()].join(", "),
        quoted(table.key.iter().copied()),
        updates.join(", "),
    ))?;
    for row in rows {
        insert.execute(params_from_iter(row))?;
    }
    Ok(())
}

/// The rows a restore did not write follow those it did, or two would share a key.
fn move_behind(tx: &Connection, table: &Table, rows: &[Row]) -> Result<()> {
    let id = position(table, "id");
    let given = rows.iter().filter_map(|row| match row[id] {
        Value::Integer(id) => Some(id),
        _ => None,
    });
    let given: BTreeSet<i64> = given.collect();
    let (name, order) = (table.name, "ORDER BY \"order\" NULLS LAST, id");
    let mut others = ids(tx, &format!("SELECT id FROM {name} {order}"))?;
    others.retain(|id| !given.contains(id));
    let mut update = tx.prepare(&format!("UPDATE {name} SET \"order\" = ? WHERE id = ?"))?;
    let keys = first_keys(usize::MAX).skip(rows.len());
    for (id, key) in others.iter().zip(keys) {
        update.execute(params![key, id])?;
    }
    Ok(())
}

fn delete_orphans(tx: &Connection) -> Result<()> {
    Ok(tx.execute_batch(
        "DELETE FROM rules WHERE profile_id IS NOT NULL
           AND profile_id NOT IN (SELECT id FROM profiles);
         DELETE FROM disabled_rules WHERE profile_id NOT IN (SELECT id FROM profiles)
           OR rule_id NOT IN (SELECT id FROM rules);
         DELETE FROM proxy_groups WHERE profile_id NOT IN (SELECT id FROM profiles);
         DELETE FROM proxy_dialers WHERE profile_id NOT IN (SELECT id FROM profiles)
           OR proxy_id NOT IN (SELECT id FROM custom_proxies);",
    )?)
}

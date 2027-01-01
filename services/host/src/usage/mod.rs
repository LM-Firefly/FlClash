//! What moved between apps and hosts, in a file of its own: a backup carries
//! none of it, and damage here does not reach the user's data.

pub(crate) mod calls;
pub(crate) mod day;
mod import;
pub(crate) mod queries;

use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::types::UsageBatch;
use concord_proto::ApiError;
use rusqlite::{params, Connection, OptionalExtension, Transaction, TransactionBehavior};

pub(crate) use import::{import, import_kept, Files};

use crate::schema::Table;
use crate::topics::Topics;
use crate::upgrade::version;
use crate::{Home, Result};

const FILE: &str = "usage.sqlite";
const TOPIC: &str = "usage";
const VERSION: i32 = 1;
const BUSY: Duration = Duration::from_secs(5);
const HOSTS_PER_DAY: usize = 1000;

const BATCH: &str = "batch";
const OPEN_DAY: &str = "openDay";

const HOURS: Table = Table {
    name: "usage_hours",
    columns: &[
        ("day", "INTEGER NOT NULL"),
        ("hour", "INTEGER NOT NULL"),
        ("direct", r#"INTEGER NOT NULL CHECK ("direct" IN (0, 1))"#),
        ("up", "INTEGER NOT NULL"),
        ("down", "INTEGER NOT NULL"),
    ],
    key: &["day", "hour", "direct"],
};

const RECORDS: Table = Table {
    name: "usage_records",
    columns: &[
        ("day", "INTEGER NOT NULL"),
        ("app", "TEXT NOT NULL"),
        ("domain", "TEXT NOT NULL"),
        ("host", "TEXT NOT NULL"),
        ("node", "TEXT NOT NULL"),
        ("direct", r#"INTEGER NOT NULL CHECK ("direct" IN (0, 1))"#),
        ("up", "INTEGER NOT NULL"),
        ("down", "INTEGER NOT NULL"),
    ],
    key: &["day", "app", "domain", "host", "node", "direct"],
};

const MARKS: Table = Table {
    name: "usage_marks",
    columns: &[("name", "TEXT NOT NULL"), ("value", "INTEGER NOT NULL")],
    key: &["name"],
};

/// Of the calls of MCP, never thinned out by age, so that a total only grows. Without a tool, it had a wrong token.
const TOTALS: Table = Table {
    name: "mcp_totals",
    columns: &[
        ("client", "TEXT NOT NULL"),
        ("ip", "TEXT NOT NULL"),
        ("tool", "TEXT NOT NULL"),
        ("calls", "INTEGER NOT NULL"),
        ("failures", "INTEGER NOT NULL"),
        ("last_day", "INTEGER NOT NULL"),
    ],
    key: &["client", "ip", "tool"],
};

const TODAY: Table = Table {
    name: "mcp_today",
    columns: &[
        ("day", "INTEGER NOT NULL"),
        ("hour", "INTEGER NOT NULL"),
        ("tool", "TEXT NOT NULL"),
        ("ended", "TEXT NOT NULL"),
        ("calls", "INTEGER NOT NULL"),
        ("millis", "INTEGER NOT NULL"),
        ("longest", "INTEGER NOT NULL"),
    ],
    key: &["day", "hour", "tool", "ended"],
};

pub(crate) struct Usage {
    path: PathBuf,
    topics: Arc<Topics>,
    /// None until it is first needed, and still after it could not be opened.
    conn: Option<Connection>,
    writes: u64,
    /// The name this app's own connections have. The Core's count as its.
    pub own_app: Option<String>,
    pub kept: Option<PathBuf>,
    counted: calls::Counted,
}

impl Usage {
    pub fn new(home: &Home, topics: Arc<Topics>) -> Self {
        let usage = Usage {
            path: home.data.join(FILE),
            topics,
            conn: None,
            writes: 0,
            own_app: None,
            kept: None,
            counted: Default::default(),
        };
        usage.show();
        usage
    }

    fn show(&self) {
        let writes = BTreeMap::from([(TOPIC, self.writes.to_string())]);
        self.topics.publish(writes);
    }

    fn conn(&mut self) -> Result<&mut Connection> {
        if self.conn.is_none() {
            let mut conn = Connection::open(&self.path)?;
            conn.busy_timeout(BUSY)?;
            conn.pragma_update(None, "journal_mode", "WAL")?;
            create(&mut conn)?;
            self.conn = Some(conn);
        }
        Ok(self.conn.as_mut().expect("opened above"))
    }

    /// Adds `batches`, oldest first, in one transaction. Those stored but not
    /// dropped come again with the newest of them still among them, so what is
    /// up to the one stored last is skipped.
    pub fn store(&mut self, batches: &[UsageBatch]) -> Result<()> {
        let tx = self
            .conn()?
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        let stored = mark(&tx, BATCH)?;
        let seen = batches
            .iter()
            .position(|batch| Some(batch.id as i64) == stored);
        let new = &batches[seen.map_or(0, |seen| seen + 1)..];
        let added = new.iter().filter(|batch| !batch.entries.is_empty());
        let Some(last) = added.clone().next_back() else {
            return Ok(());
        };
        let days = add(&tx, added)?;
        set_mark(&tx, BATCH, last.id as i64)?;
        close_days_before(&tx, days)?;
        tx.commit()?;
        self.told();
        Ok(())
    }

    fn told(&mut self) {
        self.writes += 1;
        self.show();
    }
}

fn create(conn: &mut Connection) -> Result<()> {
    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    if !matches!(version(&tx)?, 0 | VERSION) {
        return Err(ApiError::unavailable("usage", "it is from a newer version").into());
    }
    // An app that does not know the later ones still opens the file, which another version ends.
    for table in [&HOURS, &RECORDS, &MARKS, &TOTALS, &TODAY] {
        tx.execute_batch(&table.create_as(table.name))?;
    }
    tx.pragma_update(None, "user_version", VERSION)?;
    Ok(tx.commit()?)
}

fn add<'a>(tx: &Transaction, batches: impl Iterator<Item = &'a UsageBatch>) -> Result<(i64, i64)> {
    let mut hours = tx.prepare(
        "INSERT INTO usage_hours (day, hour, direct, up, down) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT (day, hour, direct)
         DO UPDATE SET up = up + excluded.up, down = down + excluded.down",
    )?;
    let mut records = tx.prepare(
        "INSERT INTO usage_records (day, app, domain, host, node, direct, up, down)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (day, app, domain, host, node, direct)
         DO UPDATE SET up = up + excluded.up, down = down + excluded.down",
    )?;
    let mut slots = HashMap::new();
    let mut days = (i64::MAX, 0);
    for entry in batches.flat_map(|batch| &batch.entries) {
        let (day, hour) = *slots
            .entry(entry.slot)
            .or_insert_with(|| day::local(entry.slot));
        days = (days.0.min(day), days.1.max(day));
        let node = if entry.direct { "DIRECT" } else { &entry.node };
        hours.execute(params![day, hour, entry.direct, entry.up, entry.down])?;
        records.execute(params![
            day,
            entry.app,
            entry.domain,
            entry.host,
            node,
            entry.direct,
            entry.up,
            entry.down
        ])?;
    }
    Ok(days)
}

fn mark(tx: &Connection, name: &str) -> Result<Option<i64>> {
    let sql = "SELECT value FROM usage_marks WHERE name = ?";
    Ok(tx.query_row(sql, [name], |row| row.get(0)).optional()?)
}

fn set_mark(tx: &Connection, name: &str, value: i64) -> Result<()> {
    let sql = "INSERT OR REPLACE INTO usage_marks (name, value) VALUES (?, ?)";
    tx.execute(sql, params![name, value])?;
    Ok(())
}

/// A host is judged only once its day is over, so one that grows late in the
/// day is not folded early.
fn close_days_before(tx: &Connection, (earliest, latest): (i64, i64)) -> Result<()> {
    let open = mark(tx, OPEN_DAY)?.unwrap_or(earliest);
    if latest < open {
        return Ok(());
    }
    let days = tx
        .prepare("SELECT DISTINCT day FROM usage_records WHERE day >= ? AND day < ?")?
        .query_map([open, latest], |row| row.get(0))?
        .collect::<rusqlite::Result<Vec<i64>>>()?;
    for day in days {
        fold_small_hosts(tx, day, HOSTS_PER_DAY)?;
    }
    set_mark(tx, OPEN_DAY, latest)
}

/// Drops the names of all but the `keep` largest hosts of `day`; their bytes
/// stay with their domain, app and node.
fn fold_small_hosts(tx: &Connection, day: i64, keep: usize) -> Result<()> {
    const SMALL: &str = "SELECT host FROM usage_records WHERE day = ?1 AND host <> ''
         GROUP BY host ORDER BY SUM(up + down) DESC, host LIMIT -1 OFFSET ?2";
    let folded = format!(
        "INSERT INTO usage_records (day, app, domain, host, node, direct, up, down)
         SELECT day, app, domain, '', node, direct, SUM(up), SUM(down)
         FROM usage_records WHERE day = ?1 AND host IN ({SMALL})
         GROUP BY day, app, domain, node, direct
         ON CONFLICT (day, app, domain, host, node, direct)
         DO UPDATE SET up = up + excluded.up, down = down + excluded.down"
    );
    tx.execute(&folded, params![day, keep as i64])?;
    let dropped = format!("DELETE FROM usage_records WHERE day = ?1 AND host IN ({SMALL})");
    tx.execute(&dropped, params![day, keep as i64])?;
    Ok(())
}

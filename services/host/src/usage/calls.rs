//! How often assistants called MCP. Nothing that was said is kept.
#![cfg_attr(not(any(test, queried)), allow(dead_code))]

use std::collections::HashMap;
use std::path::Path;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use std::{fs, mem};

use mcp::{handed, Ended};
use rusqlite::{params, Transaction, TransactionBehavior};
use serde::Serialize;
use serde_json::{json, Value as Json};

use super::day::local;
use super::import::numbered;
use super::{mark, set_mark, Usage};
use crate::worker::Owned;
use crate::{files, Error, Result};

const WRITTEN_AFTER: Duration = Duration::from_secs(60);
const MOST_HELD: usize = 256;
const LEFT: &str = "mcp_left";
/// Of the clients by name, of those by name and address, and of the addresses with a wrong token.
const MOST_KEPT: usize = 20;

pub(crate) struct Call {
    pub tool: &'static str,
    pub ended: Ended,
    pub took: Duration,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "McpCalls"))]
pub(crate) struct Calls {
    /// The most used first. A name or an address may be empty.
    callers: Vec<Caller>,
    today: Vec<Hour>,
    /// Who came with a wrong token.
    strangers: Vec<Stranger>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "McpCaller"))]
struct Caller {
    client: String,
    ip: String,
    tool: String,
    calls: i64,
    failures: i64,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "McpHour"))]
struct Hour {
    hour: i64,
    tool: String,
    ended: Ended,
    calls: i64,
    millis: i64,
    longest: i64,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "McpStranger"))]
struct Stranger {
    ip: String,
    calls: i64,
}

fn ended(name: String) -> Ended {
    serde_json::from_value(Json::from(name)).unwrap_or(Ended::Other)
}

#[derive(Default)]
pub(super) struct Counted {
    /// The calls and the failures of a client, an address and a tool.
    totals: HashMap<(String, String, String), (i64, i64)>,
    day: i64,
    /// The calls, the time they took and the longest of an hour.
    today: HashMap<(i64, String, Ended), (i64, i64, i64)>,
    due: Option<Instant>,
}

impl Owned for Usage {
    fn due(&self) -> Option<Instant> {
        self.counted.due
    }

    fn wake(&mut self) {
        let _ = self.write_counted();
    }
}

impl Drop for Usage {
    fn drop(&mut self) {
        let _ = self.write_counted();
    }
}

fn now() -> (i64, i64) {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    local(now.unwrap_or_default().as_millis() as i64)
}

impl Usage {
    /// Without a call, the token was wrong.
    pub fn count(&mut self, client: String, ip: String, call: Option<Call>) {
        let (tool, ended, took) = call.map_or(("", Ended::Well, 0), |call| {
            (call.tool, call.ended, call.took.as_millis() as i64)
        });
        self.add(now(), (client, ip, tool.to_owned()), ended, (1, took, took));
        let counted = &mut self.counted;
        let now = Instant::now();
        let due = *counted.due.get_or_insert(now + WRITTEN_AFTER);
        let is_full = counted.totals.len() >= MOST_HELD;
        counted.due = Some(if is_full { now } else { due });
    }

    fn add(
        &mut self,
        (day, hour): (i64, i64),
        by: (String, String, String),
        ended: Ended,
        (calls, millis, longest): (i64, i64, i64),
    ) {
        let counted = &mut self.counted;
        if counted.day != day {
            counted.today.clear();
            counted.day = day;
        }
        let tool = by.2.clone();
        let total = counted.totals.entry(by).or_default();
        total.0 += calls;
        if !tool.is_empty() {
            total.1 += if ended == Ended::Well { 0 } else { calls };
            let hour = counted.today.entry((hour, tool, ended)).or_default();
            *hour = (hour.0 + calls, hour.1 + millis, hour.2.max(longest));
        }
    }

    /// Oldest first, as a file that is stored and could not be removed comes again as the first.
    /// Answers those that are none.
    #[cfg_attr(
        not(any(test, extension)),
        expect(dead_code, reason = "Android has no extension that leaves any")
    )]
    pub fn take_calls(&mut self, left: &Path) -> Result<Vec<String>> {
        let mut dropped = vec![];
        for name in numbered(left)? {
            let path = left.join(&name);
            let id = name.trim_end_matches(".json").parse().unwrap_or_default();
            if mark(self.conn()?, LEFT)? != Some(id) {
                let text = fs::read(&path).map_err(Error::io(&path))?;
                let calls = serde_json::from_slice::<Vec<handed::Counted>>(&text);
                let calls = calls.map_err(|error| dropped.push(format!("{name}: {error}")));
                for one in calls.unwrap_or_default() {
                    let by = (one.client, one.ip, one.tool);
                    let sums = (one.calls, one.millis, one.longest);
                    self.add(local(one.at), by, one.ended, sums);
                }
                self.write(Some(id))?;
            }
            files::remove(&path)?;
        }
        Ok(dropped)
    }

    fn write_counted(&mut self) -> Result<()> {
        self.write(None)
    }

    /// What cannot be written is given up.
    fn write(&mut self, left: Option<i64>) -> Result<()> {
        let counted = mem::take(&mut self.counted);
        if counted.totals.is_empty() {
            return Ok(());
        }
        let tx = self
            .conn()?
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        for ((client, ip, tool), (calls, failures)) in counted.totals {
            tx.execute(
                "INSERT INTO mcp_totals VALUES (?, ?, ?, ?, ?, ?)
                 ON CONFLICT DO UPDATE SET calls = calls + excluded.calls,
                 failures = failures + excluded.failures, last_day = excluded.last_day",
                params![client, ip, tool, calls, failures, counted.day],
            )?;
        }
        tx.execute("DELETE FROM mcp_today WHERE day <> ?", [counted.day])?;
        for ((hour, tool, ended), (calls, millis, longest)) in counted.today {
            tx.execute(
                "INSERT INTO mcp_today VALUES (?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT DO UPDATE SET calls = calls + excluded.calls,
                 millis = millis + excluded.millis, longest = MAX(longest, excluded.longest)",
                params![
                    counted.day,
                    hour,
                    tool,
                    json!(ended).as_str(),
                    calls,
                    millis,
                    longest
                ],
            )?;
        }
        forget_oldest(&tx)?;
        if let Some(id) = left {
            set_mark(&tx, LEFT, id)?;
        }
        tx.commit()?;
        self.told();
        Ok(())
    }

    pub fn calls(&mut self) -> Result<Calls> {
        self.write_counted()?;
        let callers = self.rows(
            "SELECT client, ip, tool, calls, failures FROM mcp_totals WHERE tool <> ''
             ORDER BY calls DESC, client, ip, tool",
            vec![],
        )?;
        let callers = callers.into_iter().map(|row| {
            let (client, ip, tool, calls, failures) = row;
            Caller {
                client,
                ip,
                tool,
                calls,
                failures,
            }
        });
        let today = self.rows(
            "SELECT hour, tool, ended, calls, millis, longest FROM mcp_today WHERE day = ?",
            vec![now().0.into()],
        )?;
        let today = today.into_iter().map(|row| {
            let (hour, tool, name, calls, millis, longest) = row;
            Hour {
                hour,
                tool,
                ended: ended(name),
                calls,
                millis,
                longest,
            }
        });
        let strangers = self.rows(
            "SELECT ip, calls FROM mcp_totals WHERE tool = '' ORDER BY calls DESC, ip",
            vec![],
        )?;
        let strangers = strangers.into_iter();
        Ok(Calls {
            callers: callers.collect(),
            today: today.collect(),
            strangers: strangers
                .map(|(ip, calls)| Stranger { ip, calls })
                .collect(),
        })
    }
}

/// Takes the address, and then the name, from what was used the longest ago. Its calls stay.
fn forget_oldest(tx: &Transaction) -> Result<()> {
    for (of, by, kept, lost) in [
        ("tool <> ''", "client, ip", "client", "ip"),
        ("tool = ''", "client, ip", "client", "ip"),
        ("tool <> ''", "client", "''", "client"),
    ] {
        let old = format!(
            "{of} AND ({by}) IN (SELECT {by} FROM mcp_totals WHERE {of} AND {lost} <> ''
             GROUP BY {by} ORDER BY MAX(last_day) DESC, SUM(calls) DESC, {by}
             LIMIT -1 OFFSET {MOST_KEPT})"
        );
        let merged = format!(
            "INSERT INTO mcp_totals
             SELECT {kept}, '', tool, SUM(calls), SUM(failures), MAX(last_day)
             FROM mcp_totals WHERE {old} GROUP BY {kept}, tool
             ON CONFLICT DO UPDATE SET calls = calls + excluded.calls,
             failures = failures + excluded.failures, last_day = MAX(last_day, excluded.last_day)"
        );
        tx.execute(&merged, [])?;
        tx.execute(&format!("DELETE FROM mcp_totals WHERE {old}"), [])?;
    }
    Ok(())
}

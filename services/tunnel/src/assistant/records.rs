//! The newest connections, DNS queries and log lines, with only what the tools show of them.

use std::collections::{BTreeMap, BTreeSet, VecDeque};

use concord_proto::types::{
    ConnectionDelta, ConnectionInfo, ConnectionSnapshot, DnsEntry, LogEntry,
};
use query::seen::{Connection, Line, Lookup};
use serde::de::DeserializeOwned;
use serde_json::{json, Value};
use tokio::time::sleep;

use super::{Called, Held, RETRY_AFTER};
use crate::run::now;

pub(super) const CONNECTIONS: usize = 500;
const LOOKUPS: usize = 256;
const LINES: usize = 256;
const ADDRESSES: usize = 8;
const LONGEST_TEXT: usize = 512;
const BATCH_MS: u32 = 1000;

#[derive(Default)]
pub(super) struct Records {
    /// By id, which is the order they opened in.
    pub connections: BTreeMap<u64, Connection>,
    pub lookups: VecDeque<Lookup>,
    pub lines: VecDeque<Line>,
}

fn cut(text: &mut String) {
    text.truncate(text.floor_char_boundary(LONGEST_TEXT));
}

fn push<T>(kept: &mut VecDeque<T>, one: T, most: usize) {
    if kept.len() == most {
        kept.pop_front();
    }
    kept.push_back(one);
}

impl Records {
    /// Those that are open now, of which some may have been told before.
    fn listed(&mut self, open: Vec<ConnectionInfo>) {
        let is_open: BTreeSet<_> = open.iter().map(|info| info.id).collect();
        for kept in self.connections.values_mut() {
            if !is_open.contains(&kept.id) {
                kept.closed_at.get_or_insert(now() as i64);
            }
        }
        self.opened(open);
    }

    fn opened(&mut self, open: Vec<ConnectionInfo>) {
        for info in open {
            let mut row = Connection::from(info);
            row.error.iter_mut().for_each(cut);
            self.connections.insert(row.id, row);
            if self.connections.len() > CONNECTIONS {
                self.connections.pop_first();
            }
        }
    }

    fn changed(&mut self, change: ConnectionDelta) {
        self.opened(change.opened);
        for total in change.counters {
            if let Some(kept) = self.connections.get_mut(&total.id) {
                (kept.upload, kept.download) = (total.upload, total.download);
            }
        }
        for mut end in change.ended {
            if let Some(kept) = self.connections.get_mut(&end.id) {
                cut(&mut end.message);
                kept.end(end.ended_at, &end.message);
            }
        }
    }
}

pub(super) async fn keep(held: &Held, has_logs: bool) {
    let connections = json!({
        "counters": false, "limit": CONNECTIONS, "maxBatchMs": BATCH_MS,
    });
    let queries = json!({ "maxBatchMs": BATCH_MS });
    let lines = json!({ "level": "debug", "maxBatchMs": BATCH_MS });
    tokio::join!(
        watch(held, "connection.watch", connections, |records, told| {
            match told {
                Told::First(ConnectionSnapshot { connections, .. }) => records.listed(connections),
                Told::Then(change) => records.changed(change),
            }
        }),
        watch(held, "dns.watch", queries, |records, told| {
            let (Told::First(entry) | Told::Then(entry)): Told<DnsEntry, DnsEntry> = told;
            let mut row = Lookup::from(entry);
            row.answers.truncate(ADDRESSES);
            row.error.iter_mut().for_each(cut);
            push(&mut records.lookups, row, LOOKUPS);
        }),
        async {
            if has_logs {
                watch(held, "log.watch", lines, |records, told| {
                    let (Told::First(entry) | Told::Then(entry)): Told<LogEntry, LogEntry> = told;
                    let mut line = Line::from(entry);
                    cut(&mut line.text);
                    push(&mut records.lines, line, LINES);
                })
                .await;
            }
        },
    );
}

enum Told<S, E> {
    /// What the stream opens with, or its first event where it opens with nothing.
    First(S),
    Then(E),
}

/// Opened again whenever the Core ends it, which it does with a client that is too slow.
async fn watch<S: DeserializeOwned, E: DeserializeOwned>(
    held: &Held,
    method: &str,
    params: Value,
    take: impl Fn(&mut Records, Told<S, E>),
) {
    loop {
        while held.is_short() {
            sleep(RETRY_AFTER).await;
        }
        match held.session.watch(method, params.clone()).await {
            Ok(mut events) => {
                if let Some(first) = events.try_recv() {
                    held.record(first.get(), |records, first| {
                        take(records, Told::First(first))
                    });
                }
                while let Some(told) = events.recv().await {
                    held.record(told.get(), |records, told| take(records, Told::Then(told)));
                }
            }
            Err(error) => held
                .asks
                .log(&format!("{method} for MCP: {}", error.message)),
        }
        sleep(RETRY_AFTER).await;
    }
}

impl Held {
    fn record<T: DeserializeOwned>(&self, told: &str, take: impl FnOnce(&mut Records, T)) {
        if self.is_short() {
            return;
        }
        if let Ok(told) = serde_json::from_str(told) {
            take(&mut self.records.borrow_mut(), told);
        }
    }

    /// The newest as the Core has them, for a kept one has its traffic only once it closed, and
    /// how many more there are.
    pub(super) async fn open(&self, most: usize) -> Called<(Vec<Connection>, usize)> {
        let params = json!({ "counters": false, "limit": most });
        let listed: ConnectionSnapshot = self.snapshot("connection.watch", params).await?;
        let rows = listed.connections.into_iter().map(Connection::from);
        Ok((rows.collect(), listed.more.unwrap_or_default() as usize))
    }
}

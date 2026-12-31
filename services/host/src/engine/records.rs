//! The connections, the DNS queries and the log, kept for whichever client is
//! to show them next.

#[cfg(queried)]
mod past;

use std::collections::{BTreeMap, VecDeque};
use std::mem::replace;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_message::{encode, Encoded};
use concord_proto::types::{ConnectionCounter, LogLevel};
use concord_proto::ApiError;
use futures_util::future::join3;
use futures_util::stream::{self, BoxStream, StreamExt};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::value::{to_raw_value, RawValue};
use serde_json::{json, Value as Json};
use tokio::sync::mpsc::{channel, Sender};

use super::control::Engine;
use super::feed::REOPEN_AFTER;
use crate::relay::Caller;
use crate::run::gathering::{Gathering, UNSEEN_MS};
use crate::run::status::now;
use crate::settings::Settings;

pub(super) const CLOSED_KEPT: usize = 2000;
pub(super) const QUERIES_KEPT: usize = 1024;
pub(super) const LINES_KEPT: usize = 1024;
/// Changes a client may be behind before it is given everything again.
pub(super) const BEHIND: usize = 256;

/// As the Core sent it, for the client to read.
pub(super) type Row = Box<RawValue>;

#[derive(Default)]
pub(crate) struct Records {
    kept: Mutex<Kept>,
    gathering: Arc<Gathering>,
}

#[derive(Default)]
struct Kept {
    /// By id, which is the order they opened in.
    open: BTreeMap<u64, Row>,
    closed: VecDeque<Closed>,
    queries: VecDeque<Row>,
    /// With their times, which they are in the order of.
    lines: VecDeque<(u64, Row)>,
    /// How many there were, the ones no longer kept too.
    connection_count: u64,
    query_count: u64,
    clients: Vec<Sender<Vec<u8>>>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Closed {
    info: Row,
    closed_at: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    total: Option<ConnectionCounter>,
    /// Unknown where the Core was gone, or had to be asked again.
    #[serde(skip_serializing_if = "Option::is_none")]
    end: Option<Row>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Snapshot<'a> {
    open: Vec<&'a Row>,
    closed: &'a VecDeque<Closed>,
    queries: &'a VecDeque<Row>,
    lines: Vec<&'a Row>,
    connection_count: u64,
    query_count: u64,
}

#[derive(Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
enum Change<'a> {
    Connections {
        change: &'a Delta,
        dropped: u64,
    },
    Queries {
        entries: &'a [Row],
        dropped: u64,
    },
    Lines {
        entries: &'a [Row],
        /// Not from the Core, but the app's or the host's.
        own: bool,
    },
    /// The Core is gone, and every connection with it.
    Ended,
    /// Another Core, which numbers its connections and queries anew.
    StartedOver,
    /// Another profile.
    Cleared,
}

#[derive(Default, Deserialize, Serialize)]
pub(super) struct Delta {
    #[serde(default)]
    opened: Vec<Row>,
    #[serde(default)]
    counters: Vec<ConnectionCounter>,
    #[serde(default)]
    ended: Vec<Row>,
    #[serde(default)]
    closed: Vec<u64>,
}

#[derive(Default, Deserialize)]
pub(super) struct Listed {
    connections: Vec<Row>,
}

#[derive(Deserialize)]
struct Numbered {
    id: u64,
}

#[derive(Default, Deserialize)]
struct Timed {
    time: u64,
}

#[derive(Deserialize, Serialize)]
pub(super) struct Line {
    pub level: LogLevel,
    pub time: u64,
    pub text: String,
}

fn number(row: &Row) -> Option<u64> {
    let numbered = serde_json::from_str::<Numbered>(row.get());
    numbered.ok().map(|numbered| numbered.id)
}

fn keep<T>(kept: &mut VecDeque<T>, rows: impl IntoIterator<Item = T>, limit: usize) {
    kept.extend(rows);
    kept.drain(..kept.len().saturating_sub(limit));
}

impl Records {
    /// Nothing is missed or told twice between the two.
    pub fn watch(&self) -> Result<(Vec<u8>, BoxStream<'static, Encoded>), ApiError> {
        let mut kept = lock(&self.kept);
        let snapshot = encode(&Snapshot {
            open: kept.open.values().collect(),
            closed: &kept.closed,
            queries: &kept.queries,
            lines: kept.lines.iter().map(|(_, line)| line).collect(),
            connection_count: kept.connection_count,
            query_count: kept.query_count,
        })?;
        let (client, changes) = channel(BEHIND);
        kept.clients.push(client);
        let viewed = (changes, self.gathering.view());
        let changes = stream::unfold(viewed, |(mut changes, viewing)| async {
            let data = changes.recv().await?;
            Some((Encoded::Event { data, dropped: 0 }, (changes, viewing)))
        });
        let behind = stream::once(async { Encoded::Resync });
        Ok((snapshot, changes.chain(behind).boxed()))
    }

    pub fn gathering(&self) -> &Gathering {
        &self.gathering
    }

    /// What the host itself has to say.
    pub fn say(&self, text: &str) {
        self.add(&Line {
            level: LogLevel::Info,
            time: now(),
            text: format!("[APP] {text}"),
        });
    }

    pub(super) fn add(&self, line: &Line) {
        if let Ok(line) = to_raw_value(line) {
            self.lines(vec![line], true);
        }
    }

    pub(super) fn listed(&self, listed: Listed) {
        lock(&self.kept).listed(listed);
    }

    pub(super) fn changed(&self, change: &Delta, dropped: u64) {
        lock(&self.kept).changed(change, dropped);
    }

    pub(super) fn queries(&self, entries: Vec<Row>, dropped: u64) {
        lock(&self.kept).queries(entries, dropped);
    }

    pub(super) fn lines(&self, entries: Vec<Row>, own: bool) {
        lock(&self.kept).lines(entries, own);
    }

    pub(crate) fn clear(&self) {
        let mut kept = lock(&self.kept);
        kept.forget();
        kept.lines.clear();
        (kept.connection_count, kept.query_count) = (0, 0);
        kept.tell(&Change::Cleared);
    }

    pub(crate) fn start_over(&self) {
        let mut kept = lock(&self.kept);
        kept.open.clear();
        kept.forget();
        kept.tell(&Change::StartedOver);
    }

    pub(super) fn end(&self) {
        let mut kept = lock(&self.kept);
        let open = kept.open.keys().copied().collect::<Vec<_>>();
        kept.close(&open, &Delta::default(), now());
        kept.tell(&Change::Ended);
    }
}

impl Kept {
    /// The open ones stay, as the Core goes on with them.
    fn forget(&mut self) {
        self.closed.clear();
        self.queries.clear();
    }

    fn tell(&mut self, change: &Change) {
        if self.clients.is_empty() {
            return;
        }
        let change = serde_json::to_vec(change).expect("a change has text keys");
        let clients = &mut self.clients;
        clients.retain(|client| client.try_send(change.clone()).is_ok());
    }

    /// The Core may list one it told of already, or will tell of later.
    fn listed(&mut self, listed: Listed) {
        let mut gone = std::mem::take(&mut self.open);
        let mut opened = vec![];
        for row in listed.connections {
            let Some(id) = number(&row) else { continue };
            match gone.remove(&id) {
                Some(known) => drop(self.open.insert(id, known)),
                None => opened.push(row),
            }
        }
        let closed = gone.keys().copied().collect();
        self.open.append(&mut gone);
        let change = Delta {
            opened,
            closed,
            ..Delta::default()
        };
        self.changed(&change, 0);
    }

    fn changed(&mut self, change: &Delta, dropped: u64) {
        self.connection_count += change.opened.len() as u64 + dropped;
        let opened = change.opened.iter();
        let opened = opened.filter_map(|row| Some((number(row)?, row.clone())));
        self.open.extend(opened);
        self.close(&change.closed, change, now());
        self.tell(&Change::Connections { change, dropped });
    }

    fn close(&mut self, ids: &[u64], change: &Delta, closed_at: u64) {
        let ended = change.ended.iter();
        let mut ended: BTreeMap<_, _> = ended.map(|end| (number(end), end)).collect();
        let totals = change.counters.iter();
        let mut totals: BTreeMap<_, _> = totals.map(|total| (total.id, total)).collect();
        let closed = ids.iter().filter_map(|id| {
            Some(Closed {
                info: self.open.remove(id)?,
                closed_at,
                total: totals.remove(id).cloned(),
                end: ended.remove(&Some(*id)).cloned(),
            })
        });
        keep(&mut self.closed, closed, CLOSED_KEPT);
    }

    fn queries(&mut self, entries: Vec<Row>, dropped: u64) {
        self.query_count += entries.len() as u64 + dropped;
        self.tell(&Change::Queries {
            entries: &entries,
            dropped,
        });
        keep(&mut self.queries, entries, QUERIES_KEPT);
    }

    fn lines(&mut self, entries: Vec<Row>, own: bool) {
        self.tell(&Change::Lines {
            entries: &entries,
            own,
        });
        for line in entries {
            let Timed { time } = serde_json::from_str(line.get()).unwrap_or_default();
            let at = self.lines.partition_point(|(earlier, _)| *earlier <= time);
            self.lines.insert(at, (time, line));
        }
        keep(&mut self.lines, [], LINES_KEPT);
    }
}

enum Told<S, E> {
    First(S),
    Then(Vec<E>, u64),
}

impl Engine {
    /// In `seen`.
    pub(crate) async fn keep_records(self: Arc<Self>) {
        let relay = &self.sources.relay;
        let mut sessions = relay.sessions();
        loop {
            sessions.borrow_and_update();
            if let Some(core) = relay.caller() {
                self.seen.start_over();
                let connections = self.read_connections(&core);
                join3(
                    connections,
                    self.read_queries(&core),
                    self.read_lines(&core),
                )
                .await;
                self.seen.end();
            }
            if sessions.changed().await.is_err() {
                return;
            }
        }
    }

    pub(super) fn records(&self) -> &Records {
        &self.sources.records
    }

    pub(super) fn has_own_records(&self) -> bool {
        !Arc::ptr_eq(&self.seen, &self.sources.records)
    }

    async fn read_connections(&self, core: &Caller) {
        let params = json!({"counters": false});
        let records = &self.seen;
        let mut was_listed = false;
        self.read(core, "connection.watch", params, |told| match told {
            Told::First(listed) => {
                if replace(&mut was_listed, true) {
                    self.log("some changes of the connections were lost, so all are listed anew");
                }
                records.listed(listed);
            }
            Told::Then(changes, dropped) => {
                let dropped = std::iter::once(dropped).chain(std::iter::repeat(0));
                for (change, dropped) in changes.iter().zip(dropped) {
                    records.changed(change, dropped);
                }
            }
        })
        .await;
    }

    async fn read_queries(&self, core: &Caller) {
        self.read(core, "dns.watch", json!({}), |told| {
            if let Told::<Json, _>::Then(entries, dropped) = told {
                self.seen.queries(entries, dropped);
            }
        })
        .await;
    }

    async fn read_lines(&self, core: &Caller) {
        let is_on = |shown: &Option<(Settings, String)>| {
            let settings = shown.as_ref().map(|(settings, _)| settings);
            settings.is_some_and(|settings| settings.app()["openLogs"] == true)
        };
        let mut settings = self.sources.settings.subscribe();
        loop {
            let on = is_on(&settings.borrow_and_update());
            let reading = async {
                if !on {
                    return core.gone().await;
                }
                let params = json!({"level": "debug"});
                self.read(core, "log.watch", params, |told| {
                    if let Told::<Json, _>::Then(entries, _) = told {
                        self.seen.lines(entries, false);
                    }
                })
                .await;
            };
            tokio::select! {
                () = reading => return,
                true = async { settings.wait_for(|shown| is_on(shown) != on).await.is_ok() } => {}
            }
        }
    }

    /// To the end of what a Core that is gone still told. An error is logged as it
    /// first comes, since as many as come would push out every other line.
    async fn read<S: DeserializeOwned, E: DeserializeOwned>(
        &self,
        core: &Caller,
        method: &str,
        mut params: Json,
        mut take: impl FnMut(Told<S, E>),
    ) {
        params["maxBatchMs"] = json!(UNSEEN_MS);
        let params = params.to_string();
        let mut refused = String::new();
        loop {
            match core.call(method, &params).opened::<S>().await {
                Ok((first, mut later)) => {
                    refused.clear();
                    first.into_iter().for_each(|first| take(Told::First(first)));
                    let mut turns = self.seen.gathering.follow();
                    loop {
                        tokio::select! {
                            told = later.next_counted() => {
                                let Some((events, dropped)) = told else { break };
                                take(Told::Then(events, dropped));
                                turns.took();
                            }
                            () = turns.next() => later.send_now(),
                        }
                    }
                }
                Err(error) if core.is_attached() => {
                    let error = format!("{method}: {error}");
                    if refused != error {
                        self.log(&error);
                    }
                    refused = error;
                }
                Err(_) => {}
            }
            if !core.may_reopen(REOPEN_AFTER).await {
                return;
            }
        }
    }
}

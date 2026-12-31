//! What is told of traffic, by the host and by the extension alike.

use std::collections::BTreeSet;

use concord_proto::types::{ConnectionInfo, DnsEntry, LogEntry, RuleEntry, RuleMatch};
use serde::Serialize;
use serde_json::json;

use crate::asked::Place;
use crate::groups::refuses;
use crate::kinds::{spelled, written};
use crate::{has, Mask, View, LISTED};

#[derive(Clone, Serialize)]
pub struct Connections {
    pub total: usize,
    pub connections: Vec<Connection>,
}

#[derive(Clone, Serialize)]
pub struct Connection {
    pub id: u64,
    pub started_at: i64,
    /// Null while it is open.
    pub closed_at: Option<i64>,
    pub network: String,
    pub process: Option<String>,
    pub source: String,
    pub host: Option<String>,
    pub ip: Option<String>,
    pub port: u16,
    /// Null where no rule decided.
    pub rule: Option<Rule>,
    /// From the group the rule names to the node.
    pub chain: Vec<String>,
    pub upload: u64,
    pub download: u64,
    pub blocked: bool,
    pub error: Option<String>,
}

/// `index` counts from 0, and is null for a rule within a rule.
#[derive(Clone, Serialize)]
pub struct Rule {
    pub index: Option<u32>,
    #[serde(rename = "type")]
    pub kind: String,
    pub payload: String,
}

#[derive(Clone, Serialize)]
pub struct Lookups {
    pub total: usize,
    pub queries: Vec<Lookup>,
}

#[derive(Clone, Serialize)]
pub struct Lookup {
    pub id: u64,
    pub time: i64,
    pub domain: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub initiator: String,
    pub upstream: Option<String>,
    pub cached: bool,
    pub answers: Vec<String>,
    pub delay: i64,
    pub error: Option<String>,
}

#[derive(Clone, Serialize)]
pub struct Rules {
    pub total: usize,
    pub rules: Vec<ListedRule>,
}

#[derive(Clone, Serialize)]
pub struct ListedRule {
    pub index: u32,
    #[serde(rename = "type")]
    pub kind: String,
    pub payload: String,
    pub target: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub added: Option<Added>,
}

#[derive(Clone, Serialize)]
pub struct Added {
    pub scope: &'static str,
    pub position: usize,
    /// With what the Core does not tell of it, such as `no-resolve`.
    pub rule: String,
}

#[derive(Clone, Serialize)]
pub struct Route {
    pub host: String,
    pub port: u16,
    pub network: String,
    pub ip: Option<String>,
    pub mode: String,
    pub rule: Option<Rule>,
    pub chain: Vec<String>,
    /// Taken not to match, as only a real connection can tell.
    pub unknown: Vec<UnknownRule>,
}

#[derive(Clone, Serialize)]
pub struct UnknownRule {
    pub index: Option<u32>,
    #[serde(rename = "type")]
    pub kind: String,
    pub payload: String,
    pub needs: Vec<String>,
}

#[derive(Clone, Serialize)]
pub struct Line {
    pub level: String,
    pub time: i64,
    pub text: String,
}

#[derive(Serialize)]
pub struct Logs {
    pub core_logs: bool,
    pub total: usize,
    pub lines: Vec<Line>,
}

impl Mask for Rule {
    fn masked(self) -> Self {
        Rule {
            kind: self.kind.masked(),
            payload: self.payload.masked(),
            ..self
        }
    }
}

impl Mask for Connection {
    fn masked(self) -> Self {
        Connection {
            network: self.network.masked(),
            process: self.process.masked(),
            source: self.source.masked(),
            host: self.host.masked(),
            ip: self.ip.masked(),
            rule: self.rule.masked(),
            chain: self.chain.masked(),
            error: self.error.masked(),
            ..self
        }
    }
}

impl Mask for Lookup {
    fn masked(self) -> Self {
        Lookup {
            domain: self.domain.masked(),
            kind: self.kind.masked(),
            initiator: self.initiator.masked(),
            upstream: self.upstream.masked(),
            answers: self.answers.masked(),
            error: self.error.masked(),
            ..self
        }
    }
}

impl Mask for ListedRule {
    fn masked(self) -> Self {
        ListedRule {
            kind: self.kind.masked(),
            payload: self.payload.masked(),
            target: self.target.masked(),
            added: self.added.map(|added| Added {
                rule: added.rule.masked(),
                ..added
            }),
            ..self
        }
    }
}

impl Mask for Line {
    fn masked(self) -> Self {
        Line {
            level: self.level.masked(),
            text: self.text.masked(),
            ..self
        }
    }
}

/// The newest, which come last, and how many there were.
fn newest<T>(mut rows: Vec<T>, limit: Option<usize>) -> (usize, Vec<T>) {
    let total = rows.len();
    rows.drain(..total.saturating_sub(limit.unwrap_or(LISTED)));
    (total, rows)
}

pub fn word(value: impl Serialize) -> String {
    let word = json!(value);
    word.as_str().map(str::to_owned).unwrap_or_default()
}

fn is_answer(rcode: &str) -> bool {
    ["", "NOERROR"].contains(&rcode)
}

pub fn said(text: &str) -> Option<String> {
    (!text.is_empty()).then(|| text.to_owned())
}

impl From<ConnectionInfo> for Connection {
    fn from(info: ConnectionInfo) -> Self {
        let rule = Rule {
            index: info.rule_index,
            kind: spelled(&info.rule),
            payload: written(&info.rule, info.rule_payload),
        };
        let blocked = info.chains.first().is_some_and(|node| refuses(node));
        let failure = info.failure.filter(|_| !blocked);
        Connection {
            id: info.id,
            started_at: info.start,
            closed_at: None,
            network: word(info.network),
            process: info.process,
            source: format!("{}:{}", info.source_ip, info.source_port),
            host: info.host.or(info.sniff_host),
            ip: info.destination_ip,
            port: info.destination_port,
            rule: (!rule.kind.is_empty()).then_some(rule),
            chain: info.chains.into_iter().rev().collect(),
            upload: info.upload,
            download: info.download,
            blocked,
            error: failure.and_then(|failure| said(&failure.message)),
        }
    }
}

impl Connection {
    /// The Core ends one it blocked with an error too, which is no failure.
    pub fn end(&mut self, at: i64, message: &str) {
        self.closed_at = Some(at);
        if !self.blocked && self.error.is_none() {
            self.error = said(message);
        }
    }
}

impl Connections {
    /// One that closed counts as that, though `rows` may have it open too.
    pub fn of(
        rows: Vec<Connection>,
        search: Option<&str>,
        limit: Option<usize>,
        view: View,
    ) -> Self {
        let mut rows = view.row(rows);
        let closed = rows.iter().filter(|row| row.closed_at.is_some());
        let closed: BTreeSet<_> = closed.map(|row| row.id).collect();
        rows.retain(|row| {
            if row.closed_at.is_none() && closed.contains(&row.id) {
                return false;
            }
            let rule = row.rule.iter().flat_map(|rule| [&rule.kind, &rule.payload]);
            let named = [&row.host, &row.ip, &row.process].into_iter().flatten();
            let texts = named.chain(rule).chain(&row.chain).chain([&row.source]);
            has(search, texts.map(String::as_str))
        });
        rows.sort_by_key(|row| (row.started_at, row.id));
        let (total, connections) = newest(rows, limit);
        Connections { total, connections }
    }
}

impl From<DnsEntry> for Lookup {
    fn from(entry: DnsEntry) -> Self {
        Lookup {
            id: entry.id,
            time: entry.time,
            domain: entry.domain,
            kind: entry.query_type,
            initiator: entry.initiator,
            upstream: said(&entry.upstream),
            cached: entry.cached,
            answers: entry.answers,
            delay: entry.delay,
            error: said(&entry.error)
                .or_else(|| Some(entry.rcode).filter(|rcode| !is_answer(rcode))),
        }
    }
}

impl Lookups {
    pub fn of(
        rows: impl IntoIterator<Item = Lookup>,
        search: Option<&str>,
        limit: Option<usize>,
        view: View,
    ) -> Self {
        let fits = |row: &Lookup| {
            let answers = row.answers.iter().map(String::as_str);
            has(search, answers.chain([&*row.domain, &*row.kind]))
        };
        let rows = rows.into_iter().map(|row| view.row(row));
        let rows = rows.filter(fits).collect();
        let (total, queries) = newest(rows, limit);
        Lookups { total, queries }
    }
}

impl From<LogEntry> for Line {
    fn from(entry: LogEntry) -> Self {
        Line {
            level: word(entry.level),
            time: entry.time,
            text: entry.text,
        }
    }
}

impl Logs {
    pub fn of(
        core_logs: bool,
        lines: impl IntoIterator<Item = Line>,
        search: Option<&str>,
        limit: Option<usize>,
        view: View,
    ) -> Self {
        let lines = lines.into_iter().map(|line| view.row(line));
        let lines = lines.filter(|line| has(search, [&*line.text, &*line.level]));
        let (total, lines) = newest(lines.collect(), limit);
        Logs {
            core_logs,
            total,
            lines,
        }
    }
}

impl ListedRule {
    pub fn of(index: u32, rule: RuleEntry) -> Self {
        ListedRule {
            index,
            kind: spelled(&rule.kind),
            payload: written(&rule.kind, rule.payload),
            target: rule.target,
            added: None,
        }
    }

    pub fn has(&self, search: Option<&str>) -> bool {
        has(search, [&*self.kind, &*self.payload, &*self.target])
    }
}

impl Route {
    pub fn of(to: Place, found: RuleMatch) -> Self {
        let rule = Rule {
            index: found.index,
            kind: spelled(&found.rule),
            payload: written(&found.rule, found.payload),
        };
        let unknown = found.unknown.into_iter().map(|rule| UnknownRule {
            index: rule.index,
            kind: spelled(&rule.rule),
            payload: written(&rule.rule, rule.payload),
            needs: rule.needs.into_iter().map(word).collect(),
        });
        Route {
            host: to.host,
            port: to.port,
            network: to.network,
            ip: found.ip,
            mode: word(found.mode),
            rule: (!rule.kind.is_empty()).then_some(rule),
            chain: found.chains.into_iter().rev().collect(),
            unknown: unknown.collect(),
        }
    }
}

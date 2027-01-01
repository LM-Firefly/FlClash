//! What was visited, which is read only where the user allowed it.

use std::sync::Arc;

use concord_proto::types::ConnectionSnapshot;
use query::seen::{word, Connection, Connections, Line, Logs, Lookup, Lookups};
use serde_json::Value as Json;

use super::{Answer, Asker, Search};
use crate::engine::control::Engine;

impl Engine {
    /// As the Core has them now: the records learn an open one's traffic only as it closes.
    pub(in crate::engine) async fn connections_open(&self) -> Answer<Vec<Connection>> {
        let Some(core) = self.sources.relay.caller() else {
            return Ok(vec![]);
        };
        let watch = core.call("connection.watch", r#"{"counters":false}"#);
        let (listed, _) = watch.opened::<ConnectionSnapshot>().await?;
        let listed = listed.map(|listed| listed.connections);
        let open = listed.into_iter().flatten().map(Connection::from);
        Ok(open.collect())
    }

    fn found(&self, rows: Vec<Connection>, by: Asker, of: &Search) -> Answer<Connections> {
        let view = by.sees(self)?;
        let search = of.search.as_deref();
        Ok(Connections::of(rows, search, of.limit, view))
    }

    pub(in crate::engine) async fn open_connections(
        self: &Arc<Self>,
        by: Asker,
        of: Search,
    ) -> Answer<Connections> {
        self.found(self.connections_open().await?, by, &of)
    }

    pub(in crate::engine) async fn all_connections(
        self: &Arc<Self>,
        by: Asker,
        of: Search,
    ) -> Answer<Connections> {
        let mut rows = self.connections_open().await?;
        self.seen.gathering().ask_and_wait().await;
        let past = self.seen.past().into_iter().map(|past| {
            let (total, end) = (past.total, past.end);
            let mut row = Connection::from(past.info);
            if let Some(total) = total {
                (row.upload, row.download) = (total.upload, total.download);
            }
            match end {
                Some(end) => row.end(end.ended_at, &end.message),
                None => row.end(past.closed_at as i64, ""),
            }
            row
        });
        rows.extend(past);
        self.found(rows, by, &of)
    }

    pub(in crate::engine) async fn dns_lookups(
        self: &Arc<Self>,
        by: Asker,
        of: Search,
    ) -> Answer<Lookups> {
        self.seen.gathering().ask_and_wait().await;
        let rows = self.seen.lookups().into_iter().map(Lookup::from);
        let view = by.sees(self)?;
        Ok(Lookups::of(rows, of.search.as_deref(), of.limit, view))
    }

    pub(in crate::engine) async fn log_lines(
        self: &Arc<Self>,
        by: Asker,
        of: Search,
    ) -> Answer<Logs> {
        let (settings, _) = self.sources.shown()?;
        self.seen.gathering().ask_and_wait().await;
        let mut said = self.seen.said();
        if self.has_own_records() {
            said.append(&mut self.records().said());
            said.sort_by_key(|line| line.time);
        }
        let lines = said.into_iter().map(|line| Line {
            level: word(line.level),
            time: line.time as i64,
            text: line.text,
        });
        let core_logs = settings.app()["openLogs"] == Json::Bool(true);
        let search = of.search.as_deref();
        let view = by.sees(self)?;
        Ok(Logs::of(core_logs, lines, search, of.limit, view))
    }
}

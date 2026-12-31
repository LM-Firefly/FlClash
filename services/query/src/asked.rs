//! What is asked of the Core, and with which parameters.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value as Json};

use crate::find::destination;

/// Once another node is picked. Connections would else keep the way they were made on.
pub fn after_pick(closes: bool) -> (&'static str, Json) {
    match closes {
        true => ("connection.close", json!({"all": true})),
        false => ("network.reset", json!({})),
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CloseConnections {
    ids: Option<Vec<u64>>,
    all: Option<bool>,
}

pub const NONE_OPEN: &str = "None of these connections is open";

pub struct Closing {
    pub params: Json,
    asked: Json,
    ids: BTreeSet<u64>,
}

impl CloseConnections {
    pub fn asked(self) -> Result<Closing, &'static str> {
        let (params, asked, ids) = match (self.ids, self.all) {
            (Some(ids), None) if !ids.is_empty() => (json!({ "ids": ids }), json!(ids.len()), ids),
            (None, Some(true)) => (json!({"all": true}), json!("all"), vec![]),
            _ => return Err("Give either ids, one at least, or all as true"),
        };
        let ids = ids.into_iter().collect();
        Ok(Closing { params, asked, ids })
    }
}

impl Closing {
    /// No `closed` where an id is below all of `open`, the newest, and may be one of the `more`.
    pub fn answer(&self, open: impl IntoIterator<Item = u64>, more: usize) -> Option<Json> {
        let open: BTreeSet<_> = open.into_iter().collect();
        let is_unseen = |id: &u64| more > 0 && open.first().is_none_or(|first| id < first);
        let not_open = self.ids.difference(&open).filter(|id| !is_unseen(id));
        let not_open: Vec<_> = not_open.collect();
        let closed = match self.ids.len() {
            0 => open.len() + more,
            count if count == not_open.len() => return None,
            count => count - not_open.len(),
        };
        let mut answer = json!({"asked": self.asked, "not_open": not_open});
        if !self.ids.iter().any(is_unseen) {
            answer["closed"] = closed.into();
        }
        Some(answer)
    }
}

#[derive(Deserialize)]
pub struct Destination {
    address: String,
    port: Option<u16>,
    network: Option<String>,
}

/// Of `rule.match`.
#[derive(Serialize)]
pub struct Place {
    pub host: String,
    pub port: u16,
    pub network: String,
}

impl Destination {
    pub fn place(self) -> Result<Place, &'static str> {
        let found = destination(&self.address);
        let (host, port) = found.ok_or("That is no domain, IP address or URL.")?;
        Ok(Place {
            host: host.to_owned(),
            port: self.port.unwrap_or(port),
            network: self.network.unwrap_or_else(|| "tcp".to_owned()),
        })
    }
}

use concord_common::sync::lock;
use concord_proto::types::{ConnectionCounter, ConnectionEnd, ConnectionInfo, DnsEntry};
use serde::de::DeserializeOwned;

use super::{Line, Records, Row};

pub(in crate::engine) struct Past {
    pub info: ConnectionInfo,
    pub closed_at: u64,
    pub total: Option<ConnectionCounter>,
    pub end: Option<ConnectionEnd>,
}

/// What cannot be read is left out.
fn read<'a, T: DeserializeOwned>(rows: impl IntoIterator<Item = &'a Row>) -> Vec<T> {
    let rows = rows.into_iter();
    rows.filter_map(|row| serde_json::from_str(row.get()).ok())
        .collect()
}

impl Records {
    pub(in crate::engine) fn past(&self) -> Vec<Past> {
        let kept = lock(&self.kept);
        let past = kept.closed.iter().filter_map(|closed| {
            Some(Past {
                info: serde_json::from_str(closed.info.get()).ok()?,
                closed_at: closed.closed_at,
                total: closed.total.clone(),
                end: read(&closed.end).pop(),
            })
        });
        past.collect()
    }

    pub(in crate::engine) fn lookups(&self) -> Vec<DnsEntry> {
        read(&lock(&self.kept).queries)
    }

    pub(in crate::engine) fn said(&self) -> Vec<Line> {
        read(lock(&self.kept).lines.iter().map(|(_, line)| line))
    }
}

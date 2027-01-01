//! Holds what is offered to what can be done.

mod downloads;
mod live;
mod stored;
mod turns;
mod updates;

use std::collections::BTreeSet;

use concord_proto::{ApiError, ErrorData};
use query::offered::{offered, Needs, OFFERED};
use serde_json::{json, Value as Json};

use super::{call, Asker, IS_OFF, NAMES};
use crate::engine::control::find;
use crate::engine::tests::ground::{phone_with, Phone};
use crate::engine::tests::host::opened_at;
use crate::mcp::commands;
use crate::recipe::rows;
use crate::schema::Table;
use crate::settings::edits::Edits;
use crate::tests::commands::fill;

async fn phone_of(rows: &Json) -> Phone {
    let home = tempfile::tempdir().unwrap();
    fill(home.path(), rows);
    let (host, core) = opened_at(&home, None);
    let phone = phone_with((home, host, core)).await;
    let opened = phone.engine().sources.state.run(|_| Ok(()));
    opened.await.unwrap();
    phone
}

async fn trusted(phone: &Phone, is_trusted: bool) {
    let edits = Edits::default().set("/mcp/allowEditing", is_trusted);
    let state = &phone.engine().sources.state;
    state.run(|state| state.edit(edits)).await.unwrap();
}

/// The one a refusal gives, and all of it where it gives none.
fn reason(refused: ApiError) -> String {
    match refused.data {
        ErrorData::Rejected {
            reason: Some(reason),
            ..
        } => reason,
        _ => refused.message,
    }
}

impl Phone {
    async fn rows(&self, table: &'static Table) -> Json {
        let read = self.engine().sources.state.run(|state| {
            let read = crate::rows::read(&state.database.conn, table, "ORDER BY id", []);
            Ok(rows(read?))
        });
        read.await.unwrap().into()
    }
}

#[test]
fn every_feature_has_a_command_and_a_tool() {
    let without_command = OFFERED.iter().filter(|of| find(of.name).is_none());
    let without_command: Vec<_> = without_command.map(|of| of.name).collect();
    assert_eq!(without_command, [""; 0]);
    let of_tools: BTreeSet<_> = commands().into_iter().collect();
    let all: BTreeSet<_> = OFFERED.iter().map(|of| (of.tool, of.name)).collect();
    assert_eq!(of_tools, all);
    let not_offered = NAMES.iter().filter(|name| offered(name).is_none());
    assert_eq!(not_offered.collect::<Vec<_>>(), [&""; 0]);
    assert!(offered("host.quit").is_none(), "it would end MCP itself");
}

#[tokio::test]
async fn without_trust_nothing_that_needs_it_is_done() {
    let phone = phone_of(&json!({})).await;
    let engine = phone.engine();
    let state = async || {
        let changes = engine.sources.state.run(|state| {
            let changes = state.database.conn.total_changes();
            Ok(changes)
        });
        let (settings, _) = engine.sources.shown().unwrap();
        (changes.await.unwrap(), settings.json().clone())
    };
    let before = (state().await, phone.core.seen());
    for name in [
        "asked.core_logs.switch",
        "asked.profiles.create",
        "asked.rule_sets.add",
        "asked.system_proxy.switch",
        "asked.tun.switch",
    ] {
        assert!(offered(name).unwrap().needs == Needs::Trust, "{name}");
    }
    for of in OFFERED.iter().filter(|of| of.needs == Needs::Trust) {
        let asker = Asker::Assistant { until: None };
        let error = call(engine, asker, of.name, json!({})).await.unwrap_err();
        let ErrorData::Rejected { reason, .. } = error.data else {
            panic!("{}: {}", of.name, error.message);
        };
        assert_eq!(reason.as_deref(), Some(IS_OFF), "{}", of.name);
    }
    assert_eq!((state().await, phone.core.seen()), before);
}

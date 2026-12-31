//! How often MCP was asked and by whom, left for the app, which adds it to a count of its own.

use std::fs;
use std::net::IpAddr;
use std::time::Duration;

use mcp::handed::{Counted, CALLS};
use mcp::Ended;
use serde_json::json;
use tokio::time::sleep;

use super::Held;
use crate::run::now;
use crate::store::write_atomic;

const LEFT_EVERY: Duration = Duration::from_secs(60);
const MOST_HELD: usize = 256;
const MOST_FILES: usize = 2000;
/// Every hour of every time zone begins with one.
const SPAN_MS: i64 = 15 * 60 * 1000;

pub(super) async fn keep(held: &Held) {
    loop {
        sleep(LEFT_EVERY).await;
        held.leave_calls();
    }
}

impl Held {
    pub(super) fn count(
        &self,
        client: String,
        ip: IpAddr,
        tool: &str,
        ended: Ended,
        took: Duration,
    ) {
        let (mut client, mut ip) = (client, ip.to_string());
        let at = now() as i64 / SPAN_MS * SPAN_MS;
        let took = took.as_millis() as i64;
        let mut calls = self.calls.borrow_mut();
        let mut same = calls.iter().position(|one| {
            (&*one.client, &*one.ip, &*one.tool, one.ended, one.at)
                == (&*client, &*ip, tool, ended, at)
        });
        if same.is_none() && calls.len() >= MOST_HELD {
            (client, ip) = Default::default();
            same = calls.iter().position(|one| {
                (&*one.client, &*one.ip, &*one.tool, one.ended) == ("", "", tool, ended)
            });
        }
        if let Some(same) = same {
            let same = &mut calls[same];
            same.at = at;
            same.calls += 1;
            same.millis += took;
            same.longest = same.longest.max(took);
        } else {
            calls.push(Counted {
                client,
                ip,
                tool: tool.to_owned(),
                ended,
                at,
                calls: 1,
                millis: took,
                longest: took,
            });
        }
    }

    /// Beside what the app takes away once MCP is off. Goes on counting while there is no room.
    pub(super) fn leave_calls(&self) {
        let mut calls = self.calls.borrow_mut();
        if calls.is_empty() {
            return;
        }
        let left = self.directory.with_file_name(CALLS);
        if fs::read_dir(&left).map_or(0, Iterator::count) >= MOST_FILES {
            return;
        }
        let path = left.join(format!("{}.json", now()));
        match write_atomic(&path, json!(*calls).to_string().as_bytes()) {
            Ok(()) => calls.clear(),
            Err(error) => self.asks.log(&format!("Leaving the count of MCP: {error}")),
        }
    }
}

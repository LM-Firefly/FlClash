//! What the extension asks its Core for by itself, for the app is mostly closed.

use concord_proto::types::{
    DnsQueryResult, MeshStatus, MitmBodyResult, MitmExchangeResult, MitmModuleStatusList,
    MitmQueryAnswer, OutboundIp,
};
use mcp::tools::{self, page};
use mcp::{Ended, Failed};
use query::asked::{CloseConnections, NONE_OPEN};
use query::captures::{self, Part, Read, Search, WRONG_OFFSET};
use query::dns::{asked, Answered};
use query::exits::{self, Found};
use query::{tailnet, View};
use serde::de::{DeserializeOwned, IgnoredAny};
use serde::Deserialize;
use serde_json::{json, Map, Value};

use super::records::CONNECTIONS;
use super::{Called, Held, SHORT};

/// Shows the page that more follows, even past a character cut at the end.
const AHEAD: usize = 4;
const GONE: &str = "The capture no longer holds it. List the captures again.";
const PARTLY: &str = "FlClash is not open, so the rest is left out.";

type Given = Map<String, Value>;
type Answer<T = Value> = Called<T>;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReadCapture {
    id: i64,
    part: Part,
    #[serde(default)]
    offset: usize,
    #[serde(default)]
    base64: bool,
}

#[derive(Deserialize)]
#[serde(tag = "check", rename_all = "snake_case", deny_unknown_fields)]
enum Check {
    ExitIp {
        node: Option<String>,
        group: Option<String>,
    },
    Dns {
        name: String,
        #[serde(rename = "type")]
        kind: Option<String>,
    },
    Tailscale {},
}

/// As the host counts arguments that do not say what to do.
pub(super) fn unclear(why: impl ToString) -> Failed {
    Failed(Ended::Arguments, why.to_string())
}

pub(super) fn read<T: DeserializeOwned>(given: &Given) -> Answer<T> {
    serde_json::from_value(given.clone().into()).map_err(unclear)
}

impl Held {
    pub(super) async fn captures(&self, given: &Given, view: View) -> Answer {
        let params = read::<Search>(given)?.params();
        let found: MitmQueryAnswer = self.ask("mitm.query", &json!(params)).await?;
        Ok(captures::listed(found, None, view))
    }

    pub(super) async fn capture(&self, given: &Given) -> Answer<Vec<String>> {
        let asked: ReadCapture = read(given)?;
        let id = asked.id;
        let found: MitmExchangeResult = self.ask("mitm.exchange", &json!({ "id": id })).await?;
        let exchange = found.result.ok_or(GONE)?;
        if asked.part == Part::Summary {
            let Read { mut head, text } = captures::summary(exchange);
            let text = text.unwrap_or_default();
            let (page, next) = page(&text, asked.offset)?;
            head["size"] = text.len().into();
            head["next_offset"] = json!(next);
            return Ok(vec![head.to_string(), page.to_owned()]);
        }
        let most = match asked.base64 {
            true => captures::PAGE,
            false => tools::PAGE,
        };
        let params = json!({
            "id": id,
            "response": asked.part == Part::Response,
            "offset": asked.offset,
            "length": most + AHEAD,
        });
        let found = self.ask_core::<MitmBodyResult>("mitm.body", &params).await;
        let found = found.map_err(|error| match &*error.code {
            // Of a body it is only this: to decode it takes more than is left.
            "conflict" => SHORT.into(),
            _ => error.message,
        })?;
        let body = found.result.ok_or(GONE)?;
        if asked.offset > 0 && !asked.base64 && captures::is_within_character(&body.data) {
            return Err(WRONG_OFFSET.into());
        }
        let Read { mut head, text } =
            captures::body(asked.part, &exchange, body, asked.offset, asked.base64);
        if head["size"].as_u64() < Some(asked.offset as u64) {
            return Err(WRONG_OFFSET.into());
        }
        let Some(text) = text else {
            return Ok(vec![head.to_string()]);
        };
        let (page, next) = if asked.base64 {
            let (page, _, next) = captures::page(&text, 0)?;
            (page, next)
        } else {
            let (page, next) = page(&text, 0)?;
            (page.to_owned(), next)
        };
        head["next_offset"] = json!(next.map(|next| asked.offset + next));
        Ok(vec![head.to_string(), page])
    }

    pub(super) async fn close_connections(&self, given: &Given) -> Answer {
        let closing = read::<CloseConnections>(given)?.asked().map_err(unclear)?;
        let (open, more) = self.open(CONNECTIONS).await?;
        let answer = closing.answer(open.iter().map(|connection| connection.id), more);
        let answer = answer.ok_or(NONE_OPEN)?;
        self.ask::<IgnoredAny>("connection.close", &closing.params)
            .await?;
        Ok(answer)
    }

    pub(super) async fn clear_dns(&self) -> Answer {
        self.ask::<IgnoredAny>("dns.clearCache", &json!({})).await?;
        Ok(json!({ "cleared": true }))
    }

    pub(super) async fn diagnose(&self, given: &Given, view: View) -> Answer {
        match read(given)? {
            Check::ExitIp { node, group } => {
                let proxy = match (node, group) {
                    (Some(node), group) => self.node(node, group, view).await?,
                    (None, None) => String::new(),
                    (None, Some(_)) => return Err(unclear("A group is only given with a node.")),
                };
                let params = json!(exits::asked(proxy, None));
                let told: OutboundIp = self.ask("probe.outboundIp", &params).await?;
                let found = Found::of(told).map_err(|error| error.message)?;
                Ok(json!(found))
            }
            Check::Dns { name, kind } => {
                let params = json!(asked(name, kind));
                let answered: DnsQueryResult = self.ask("dns.query", &params).await?;
                Ok(json!(Answered::of(answered)))
            }
            Check::Tailscale {} => {
                let params = json!({ "network": "tailscale" });
                let status: MeshStatus = self.ask("mesh.status", &params).await?;
                Ok(tailnet::told(status, view))
            }
        }
    }

    /// Without a version, so that nothing is changed by what is only half told.
    pub(super) async fn modules(&self) -> Answer {
        let found: MitmModuleStatusList = self.ask("mitm.moduleStatus", &json!({})).await?;
        let given = self.given.borrow();
        let modules = given.modules.iter().map(|module| {
            let id = module.id.to_string();
            let status = found.modules.iter().find(|status| status.name == id);
            let off = status.map(|status| json!(status.off));
            json!({
                "name": module.name,
                "id": id,
                "enabled": module.enabled,
                "in_force": status.map(|status| status.in_force),
                "off_by": off.map(|off| off["reason"].clone()),
            })
        });
        Ok(json!({ "modules": modules.collect::<Vec<_>>(), "note": PARTLY }))
    }
}

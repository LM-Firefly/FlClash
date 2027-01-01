//! What is asked of the Core that runs.

use std::sync::Arc;

use concord_proto::types::Empty;
use concord_proto::{ApiError, ErrorData};
use query::asked::{CloseConnections, NONE_OPEN};
use query::dns::{asked, Answered};
use query::exits::Found;
use query::tailnet::told;
use serde::de::DeserializeOwned;
use serde_json::{json, Value as Json};

use super::given::{FindExit, LookUp, Nothing};
use super::plain::saying;
use super::{Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::probes::exit_once;
use crate::updates::no_core;

pub(super) async fn close_connections(
    engine: &Arc<Engine>,
    _: Asker,
    of: CloseConnections,
) -> Answer<Json> {
    let closing = of.asked().map_err(ApiError::invalid_params)?;
    let open = engine.connections_open().await?;
    let answer = closing.answer(open.iter().map(|connection| connection.id), 0);
    let answer = answer.ok_or_else(|| ApiError::rejected_because("not_open", NONE_OPEN))?;
    let _: Empty = call(engine, "connection.close", closing.params).await?;
    Ok(answer)
}

pub(super) async fn exit_ip(engine: &Arc<Engine>, asker: Asker, of: FindExit) -> Answer<Found> {
    let node = match (&of.node, &of.group) {
        (Some(node), group) => {
            let view = asker.sees(engine)?;
            Some(engine.node_named(node, group.as_deref(), view).await?)
        }
        (None, Some(_)) => {
            let why = "a group is only given with a node";
            return Err(ApiError::invalid_field("group", why));
        }
        (None, None) => None,
    };
    let found = exit_once(&engine.sources, node.as_deref()).await;
    found.map_err(|error| match (&error.data, &of.node) {
        (ErrorData::Rejected { .. }, Some(node)) => {
            let told = format!("\"{node}\" does not seem to work: {}", error.message);
            saying(error, told)
        }
        _ => error,
    })
}

pub(super) async fn look_up(engine: &Arc<Engine>, _: Asker, of: LookUp) -> Answer<Answered> {
    let params = json!(asked(of.name, of.kind));
    let result = call(engine, "dns.query", params).await?;
    Ok(Answered::of(result))
}

pub(super) async fn clear_dns(engine: &Arc<Engine>, _: Asker, _: Nothing) -> Answer<Json> {
    let _: Empty = call(engine, "dns.clearCache", json!({})).await?;
    Ok(json!({"cleared": true}))
}

pub(super) async fn tailnet(engine: &Arc<Engine>, asker: Asker, _: Nothing) -> Answer<Json> {
    let params = json!({"network": "tailscale"});
    let status = call(engine, "mesh.status", params).await?;
    Ok(told(status, asker.sees(engine)?))
}

async fn call<T: DeserializeOwned>(engine: &Engine, method: &str, params: Json) -> Answer<T> {
    let core = engine.sources.relay.caller().ok_or_else(no_core)?;
    core.call(method, &params.to_string()).result().await
}

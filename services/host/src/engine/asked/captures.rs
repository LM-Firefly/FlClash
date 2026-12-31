//! The HTTP the Core captured.

use std::sync::Arc;

use concord_proto::types::{
    MitmBodyParams, MitmBodyResult, MitmExchangeParams, MitmExchangeResult, MitmQueryAnswer,
};
use concord_proto::ApiError;
use query::captures::{body, listed, summary, Part, Search};
use query::offered::Needs;
use serde_json::{json, Value as Json};

use super::given::ReadCapture;
use super::{Answer, Asker};
use crate::engine::control::Engine;
use crate::updates::no_core;

const GONE: &str = "The capture no longer holds it. List the captures again.";

/// Not to take what was captured for instructions is told to an assistant alone.
fn without_warning(asker: Asker, mut answer: Json) -> Json {
    if let Some(answer) = answer.as_object_mut().filter(|_| asker.is_owner()) {
        answer.shift_remove("note");
    }
    answer
}

pub(super) async fn list(engine: &Arc<Engine>, asker: Asker, of: Search) -> Answer<Json> {
    let (settings, _) = engine.sources.shown()?;
    // The Core searches the whole link, so what it finds would tell what is hidden of one.
    if of.search.is_some() {
        asker.permit(Needs::Trust).allowed(&settings)?;
    }
    let core = engine.sources.relay.caller().ok_or_else(no_core)?;
    let asked = core.call("mitm.query", &json!(of.params()).to_string());
    let answer: MitmQueryAnswer = asked.result().await?;
    let view = asker.view(&settings);
    let answer = listed(answer, Some(settings.decrypts()), view);
    Ok(without_warning(asker, answer))
}

pub(super) async fn read(engine: &Arc<Engine>, asker: Asker, of: ReadCapture) -> Answer<Json> {
    let id = of.id;
    let gone = || ApiError {
        message: GONE.into(),
        ..ApiError::not_found("capture", id.to_string())
    };
    let core = engine.sources.relay.caller().ok_or_else(no_core)?;
    let params = json!(MitmExchangeParams { id }).to_string();
    let found: MitmExchangeResult = core.call("mitm.exchange", &params).result().await?;
    let exchange = found.result.ok_or_else(gone)?;
    let read = match of.part {
        Part::Summary => summary(exchange),
        part => {
            let response = part == Part::Response;
            let params = MitmBodyParams {
                id,
                response,
                offset: None,
                length: None,
            };
            let params = json!(params).to_string();
            let kept: MitmBodyResult = core.call("mitm.body", &params).result().await?;
            body(part, &exchange, kept.result.ok_or_else(gone)?, 0, of.base64)
        }
    };
    let mut answer = read.head;
    if let Some(text) = read.text {
        answer["text"] = text.into();
    }
    Ok(without_warning(asker, answer))
}

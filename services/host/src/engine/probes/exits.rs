//! Asks the Core for the address traffic leaves by and for how a service answers it.

use std::time::Duration;

use concord_proto::types::{OutboundIp, ServiceList, ServicesParams};
use concord_proto::ApiError;
use query::exits::{asked, exit_of, EXIT_WITHIN};
use serde::de::DeserializeOwned;
use serde::Serialize;

use super::routed::{Found, Kept, Route, Target, Told, TIMEOUT};
use crate::engine::outbound_ip::look_up;
use crate::engine::sources::Sources;
use crate::relay::Caller;
use crate::updates::no_core;

const DIRECT: &str = "DIRECT";
const SERVICE_WITHIN: Duration = Duration::from_secs(10);

pub(super) async fn ask(
    sources: &Sources,
    target: &Target,
    route: Route,
    kept: Option<Kept>,
) -> Result<Told, ApiError> {
    match target {
        Target::Service(name) => {
            let proxy = if route.is_proxied { "" } else { DIRECT };
            let params = ServicesParams {
                proxy: proxy.to_owned(),
                names: vec![name.clone()],
                timeout: Some(SERVICE_WITHIN.as_millis() as u64),
            };
            let core = core_of(sources, route.session).ok_or_else(no_core)?;
            let ServiceList { items } = call(&core, "probe.services", &params).await?;
            let item = items.into_iter().find(|item| item.name == *name);
            Ok(item.map_or_else(Told::default, |item| Told {
                under: Some((item.epoch, item.version)),
                timed_out: item.status == TIMEOUT,
                found: Some(Found::Check(item)),
                ..Told::default()
            }))
        }
        Target::Outbound(node) => {
            let reuse = kept.as_ref().map(|kept| kept.route.clone());
            let told = outbound(sources, node, route.session, route.is_proxied, reuse).await?;
            let under = Some((told.epoch, told.version));
            if let Some(kept) = kept.filter(|_| told.reused) {
                return Ok(Told {
                    found: Some(kept.found),
                    route: Some(kept.route),
                    under,
                    ..Told::default()
                });
            }
            let exit = match &told.error {
                None => exit_of(&told.url, &told.body),
                Some(_) => None,
            };
            Ok(Told {
                found: exit.map(Found::Exit),
                under,
                route: told.route,
                node: told.chains.into_iter().next(),
                // A tunnel on its way down can hold up the first lookup without a Core.
                timed_out: route.session.is_some() && told.error.as_deref() == Some(TIMEOUT),
            })
        }
    }
}

fn core_of(sources: &Sources, session: Option<u64>) -> Option<Caller> {
    let core = sources.relay.caller();
    core.filter(|core| Some(core.session()) == session)
}

/// Without a session there is no Core, and the host asks by itself.
pub(super) async fn outbound(
    sources: &Sources,
    node: &str,
    session: Option<u64>,
    is_proxied: bool,
    reuse: Option<String>,
) -> Result<OutboundIp, ApiError> {
    let goes_direct = node.is_empty() && !is_proxied;
    let proxy = if goes_direct { DIRECT } else { node };
    let params = asked(proxy.to_owned(), reuse);
    match (core_of(sources, session), session) {
        (Some(core), _) => call(&core, "probe.outboundIp", &params).await,
        (None, Some(_)) => Err(no_core()),
        (None, None) => Ok(look_up(&sources.net, &params.urls, EXIT_WITHIN).await),
    }
}

async fn call<T: DeserializeOwned>(
    core: &Caller,
    method: &str,
    params: &impl Serialize,
) -> Result<T, ApiError> {
    let params = serde_json::to_string(params).expect("a call has text keys");
    core.call(method, &params).result().await
}

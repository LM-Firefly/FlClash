//! What the config has, as the Core that has it says or, where none has, as the
//! host does from the final config.

use std::sync::Arc;

use concord_message::{decode, encode, Encoded, Reply, StreamReply};
use concord_proto::types::{Empty, ProviderInfo, ProviderNameParams};
use concord_proto::ApiError;
use futures_util::stream::{self, StreamExt};
use serde::Serialize;
use serde_json::value::{to_raw_value, RawValue};

use super::control::Engine;
use crate::making::Listed;
use crate::relay::{Caller, PROXIES};
use crate::run::applying::gone;
use crate::run::status::Lister;
use crate::worker::closed;

type Answer<T> = Result<T, ApiError>;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Provided<'a> {
    #[serde(flatten)]
    listed: &'a ProviderInfo,
    awaits_core: bool,
}

#[derive(Serialize)]
struct ProvidedList<'a> {
    providers: Vec<Provided<'a>>,
}

impl<'a> Provided<'a> {
    fn of(all: &Listed, listed: &'a ProviderInfo) -> Self {
        Provided {
            listed,
            awaits_core: all.awaits_core(listed),
        }
    }
}

impl Engine {
    pub async fn list(
        self: &Arc<Self>,
        list: &'static str,
        params: Option<&RawValue>,
    ) -> Answer<Reply> {
        let mut closing = self.closing.subscribe();
        let listing = async {
            while let Some(core) = self.lister(Lister::Later).await {
                let told = relayed(&core, list, params).await;
                if told.is_ok() || core.is_attached() {
                    return told;
                }
            }
            self.listed(list, params).await
        };
        tokio::select! {
            told = listing => told,
            _ = closing.wait_for(|closing| *closing) => Err(closed()),
        }
    }

    pub(super) async fn update_listed(self: Arc<Self>, named: ProviderNameParams) -> Answer<()> {
        let named = to_raw_value(&named).map_err(|error| ApiError::internal(error.to_string()))?;
        self.list("provider.update", Some(&named)).await.map(drop)
    }

    /// Once it is no longer `last`: the Core, or none for the host.
    async fn lister(&self, last: Lister) -> Option<Caller> {
        let (shown, relay) = (self.core.run().shown(), &self.sources.relay);
        let (mut edits, mut sessions) = (shown.edits(), relay.sessions());
        loop {
            let core = relay.caller();
            let lister = shown.status().lister(core.as_ref().map(Caller::session));
            if lister != last {
                return core.filter(|_| lister == Lister::Core);
            }
            tokio::select! {
                _ = edits.changed() => {}
                _ = sessions.changed() => {}
                () = gone(core.as_ref()) => {}
            }
        }
    }

    async fn listed(
        self: &Arc<Self>,
        list: &'static str,
        params: Option<&RawValue>,
    ) -> Answer<Reply> {
        let mut changes = self.sources.changes.subscribe();
        let listed = self.sources.listed().await?;
        if list != "provider.update" {
            self.get_missing(&listed).await;
        }
        Ok(match list {
            PROXIES => {
                let engine = self.clone();
                let until_other = async move {
                    tokio::select! {
                        _ = changes.changed() => {}
                        _ = engine.lister(Lister::Host) => {}
                    }
                    Encoded::Resync
                };
                Reply::Stream(StreamReply {
                    options: decode(params)?,
                    snapshot: Some(encode(&listed.proxies)?),
                    events: stream::once(until_other).boxed(),
                    due: Arc::default(),
                })
            }
            "provider.get" => {
                let named: ProviderNameParams = decode(params)?;
                let found = listed.provider(&named);
                let found = found.ok_or_else(|| ApiError::not_found("provider", named.name));
                Reply::Unary(encode(&Provided::of(&listed, found?))?)
            }
            "provider.update" => {
                self.update_provider(listed, decode(params)?).await?;
                Reply::Unary(encode(&Empty {})?)
            }
            _ => {
                let providers = listed.providers.iter();
                let providers = providers.map(|provider| Provided::of(&listed, provider));
                let providers = providers.collect();
                Reply::Unary(encode(&ProvidedList { providers })?)
            }
        })
    }
}

async fn relayed(core: &Caller, list: &str, params: Option<&RawValue>) -> Answer<Reply> {
    let bytes = |told: Box<RawValue>| told.get().as_bytes().to_vec();
    if list != PROXIES {
        let asked = core.call(list, params.map_or("{}", RawValue::get));
        return asked.result().await.map(bytes).map(Reply::Unary);
    }
    // The client's credit is the host's to spend: a Core opened with none sends nothing.
    let (snapshot, watch) = core.call(list, "{}").opened().await?;
    let events = stream::unfold(Some(watch), move |watch| async move {
        let mut watch = watch?;
        let Some((batch, dropped)) = watch.next_counted().await else {
            return Some((vec![Encoded::Resync], None));
        };
        let dropped = std::iter::once(dropped).chain(std::iter::repeat(0));
        let events = batch.into_iter().zip(dropped);
        let events = events.map(|(event, dropped)| Encoded::Event {
            data: bytes(event),
            dropped,
        });
        Some((events.collect(), Some(watch)))
    });
    Ok(Reply::Stream(StreamReply {
        options: decode(params)?,
        snapshot: snapshot.map(bytes),
        events: events.flat_map(stream::iter).boxed(),
        due: Arc::default(),
    }))
}

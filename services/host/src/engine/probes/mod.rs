//! What the open pages show of the way out, asked again as it goes stale. One task holds
//! all of it and is told by messages, in the order the clients sent them.

mod exits;
mod quality;
mod route;
mod routed;
#[cfg(test)]
mod tests;

use std::collections::{BTreeMap, BTreeSet};
use std::future::{pending, Future};
use std::sync::Arc;
use std::time::Duration;

use concord_message::decode;
use concord_proto::types::ServiceItem;
use concord_proto::ApiError;
use futures_util::future::{BoxFuture, FutureExt};
use query::exits::Exit;
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use tokio::sync::mpsc::{unbounded_channel, UnboundedReceiver, UnboundedSender};
use tokio::task::{AbortHandle, Id, JoinSet};
use tokio::time::{sleep_until, Instant};

use super::sources::Sources;
use crate::api::Topic;
#[cfg(test)]
use crate::api::{CommandSpec, SchemaOf, TopicSpec};
use crate::ip_qualities::{self, IpQuality};
use crate::topics::Topics;
#[cfg(queried)]
use crate::updates::no_core;
use crate::worker::closed;
use quality::Failure;
use route::Heard;
use routed::{Found, Kept, Progress, Route, Routed, Target, Told};

/// Asked once, for who has no page open to show it, and kept nowhere.
#[cfg(queried)]
pub(crate) async fn exit_once(
    sources: &Sources,
    node: Option<&str>,
) -> Result<query::exits::Found, ApiError> {
    let (session, is_proxied) = route::now(sources).await?;
    if node.is_some() && session.is_none() {
        return Err(no_core());
    }
    let node = node.unwrap_or_default();
    let told = exits::outbound(sources, node, session, is_proxied, None).await?;
    query::exits::Found::of(told)
}

pub(crate) const WATCH: &str = "probe.watch";
pub(crate) const REFRESH: &str = "probe.refresh";
pub(crate) const RESUMED: &str = "probe.resumed";

const fn topic<'a>() -> Topic<Shown<'a>> {
    Topic::new("probes")
}

#[cfg(test)]
pub(crate) fn topics() -> Vec<TopicSpec> {
    vec![topic().spec()]
}

#[cfg(test)]
pub(crate) fn specs() -> Vec<CommandSpec> {
    let targets: SchemaOf = |all| all.subschema_for::<Targets>();
    let nothing: SchemaOf = |all| all.subschema_for::<()>();
    let named = [(REFRESH, targets), (RESUMED, nothing), (WATCH, targets)];
    let answer = nothing;
    let specs = named.map(|(name, params)| CommandSpec {
        name,
        params,
        answer,
    });
    specs.into()
}

/// Within this a page that is opened again shows the failure, and asks nothing.
const FAILURE_LASTS: Duration = Duration::from_secs(5 * 60);

pub(crate) struct Probes(UnboundedSender<Message>);

pub(super) struct Messages(UnboundedReceiver<Message>);

enum Message {
    /// All that this client shows now, in place of what it said before.
    Watch(u64, Targets),
    Refresh(Targets),
    Left(u64),
    /// The app came to the front.
    Resumed,
    NetworkChanged,
    /// The user has a group use another node.
    Picked,
}

#[derive(Default, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(default)]
struct Targets {
    /// Whether the client can be seen.
    shown: bool,
    services: BTreeSet<String>,
    outbounds: BTreeSet<String>,
    /// The addresses.
    qualities: BTreeSet<String>,
}

impl Targets {
    fn routed(&self) -> impl Iterator<Item = Target> + '_ {
        let services = self.services.iter().cloned().map(Target::Service);
        services.chain(self.outbounds.iter().cloned().map(Target::Outbound))
    }
}

type Checked = Result<(IpQuality, Duration), Vec<Failure>>;

trait Asks: Send + Sync {
    /// With how long the answer holds.
    fn quality(&self, ip: String, skips_stored: bool) -> BoxFuture<'static, Checked>;
    /// Tells the route there is, then each that follows.
    fn route(&self, heard: UnboundedSender<Heard>) -> BoxFuture<'static, ()>;
    fn routed(&self, target: Target, route: Route, kept: Option<Kept>) -> BoxFuture<'static, Told>;
}

struct Checks<A> {
    asks: A,
    topics: Arc<Topics>,
    watched: BTreeMap<u64, Targets>,
    qualities: BTreeMap<String, Quality>,
    asking: JoinSet<Checked>,
    routed: Routed,
}

struct Quality {
    /// Stays while it is asked for again, and when that fails.
    last: Option<IpQuality>,
    stage: Stage,
}

enum Stage {
    Asking(AbortHandle),
    Found {
        until: Instant,
    },
    Failed {
        failures: Vec<Failure>,
        until: Instant,
    },
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "Probes"))]
struct Shown<'a> {
    services: BTreeMap<&'a str, ServiceEntry<'a>>,
    outbounds: BTreeMap<&'a str, ExitEntry<'a>>,
    qualities: BTreeMap<&'a str, ShownQuality<'a>>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct ServiceEntry<'a> {
    state: Progress,
    found: Option<&'a ServiceItem>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct ExitEntry<'a> {
    state: Progress,
    found: Option<&'a Exit>,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "IpQualityCheck")
)]
struct ShownQuality<'a> {
    /// Stays while it is asked for again, and when that fails.
    quality: Option<&'a IpQuality>,
    #[serde(flatten)]
    stage: ShownStage<'a>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(tag = "state", rename_all = "snake_case")]
enum ShownStage<'a> {
    Asking,
    Found,
    Failed { failures: &'a [Failure] },
}

impl Probes {
    pub(super) fn new() -> (Self, Messages) {
        let (sender, receiver) = unbounded_channel();
        (Probes(sender), Messages(receiver))
    }

    pub fn call(&self, client: u64, name: &str, params: Option<&RawValue>) -> Result<(), ApiError> {
        let message = match name {
            WATCH => Message::Watch(client, decode(params)?),
            REFRESH => Message::Refresh(decode(params)?),
            RESUMED => Message::Resumed,
            _ => return Err(ApiError::unsupported_method(name)),
        };
        self.0.send(message).map_err(|_| closed())
    }

    pub fn left(&self, client: u64) {
        let _ = self.0.send(Message::Left(client));
    }

    pub fn network_changed(&self) {
        let _ = self.0.send(Message::NetworkChanged);
    }

    pub fn picked(&self) {
        let _ = self.0.send(Message::Picked);
    }
}

/// The topic is there once this returns, before the work begins.
pub(super) fn check(
    sources: Arc<Sources>,
    topics: Arc<Topics>,
    messages: Messages,
) -> impl Future<Output = ()> + Send {
    Checks::new(sources, topics).run(messages)
}

impl<A: Asks> Checks<A> {
    fn new(asks: A, topics: Arc<Topics>) -> Self {
        let checks = Checks {
            asks,
            topics,
            watched: BTreeMap::new(),
            qualities: BTreeMap::new(),
            asking: JoinSet::new(),
            routed: Routed::default(),
        };
        checks.show();
        checks
    }

    async fn run(mut self, mut messages: Messages) {
        loop {
            let due = self.due().into_iter().chain(self.routed.due()).min();
            let due = async {
                match due {
                    Some(due) => sleep_until(due).await,
                    None => pending().await,
                }
            };
            tokio::select! {
                Some(message) = messages.0.recv() => self.take(message),
                Some(done) = self.asking.join_next_with_id() => match done {
                    Ok((id, checked)) => self.settle(id, checked),
                    Err(error) => self.settle(error.id(), Err(vec![])),
                },
                event = self.routed.next() => self.routed.take(event),
                () = due => {}
            }
            self.follow();
            self.show();
        }
    }

    fn take(&mut self, message: Message) {
        match message {
            Message::Watch(client, targets) => {
                self.watched.insert(client, targets);
            }
            Message::Left(client) => {
                self.watched.remove(&client);
            }
            Message::Resumed => self.routed.resumed(),
            Message::NetworkChanged => self.routed.network_changed(),
            Message::Picked => self.routed.picked(),
            Message::Refresh(targets) => {
                self.routed.refresh(targets.routed());
                for ip in targets.qualities {
                    let held = self.qualities.get(&ip).map(|held| &held.stage);
                    if !matches!(held, Some(Stage::Asking(_))) {
                        self.ask(ip, true);
                    }
                }
            }
        }
    }

    fn ask(&mut self, ip: String, skips_stored: bool) {
        let asked = self.asks.quality(ip.clone(), skips_stored);
        let stage = Stage::Asking(self.asking.spawn(asked));
        let last = self.qualities.remove(&ip).and_then(|held| held.last);
        self.qualities.insert(ip, Quality { last, stage });
    }

    /// One that nobody waits for any more is none of these.
    fn settle(&mut self, id: Id, checked: Checked) {
        let is_asked =
            |held: &&mut Quality| matches!(&held.stage, Stage::Asking(task) if task.id() == id);
        let Some(held) = self.qualities.values_mut().find(is_asked) else {
            return;
        };
        let now = Instant::now();
        held.stage = match checked {
            Ok((quality, lasts)) => {
                held.last = Some(quality);
                Stage::Found { until: now + lasts }
            }
            Err(failures) => Stage::Failed {
                failures,
                until: now + FAILURE_LASTS,
            },
        };
    }

    /// Lets go of what nobody watches, and asks for what is missing or ran out.
    fn follow(&mut self) {
        let now = Instant::now();
        let watched = self.watched.values().flat_map(|of| &of.qualities);
        let watched: BTreeSet<String> = watched.cloned().collect();
        self.qualities.retain(|ip, held| match &held.stage {
            _ if watched.contains(ip) => true,
            Stage::Asking(task) => {
                task.abort();
                false
            }
            Stage::Found { until } | Stage::Failed { until, .. } => *until > now,
        });
        for ip in watched {
            match self.qualities.get(&ip).map(|held| &held.stage) {
                None => self.ask(ip, false),
                Some(Stage::Found { until }) if *until <= now => self.ask(ip, true),
                Some(_) => {}
            }
        }
        let is_shown = self.watched.values().any(|of| of.shown);
        let routed = self.watched.values().flat_map(Targets::routed).collect();
        self.routed.follow(&self.asks, is_shown, &routed);
    }

    /// A failure that is watched stays past its time.
    fn due(&self) -> Option<Instant> {
        let now = Instant::now();
        let held = self.qualities.values().filter_map(|held| match held.stage {
            Stage::Asking(_) => None,
            Stage::Found { until } => Some(until),
            Stage::Failed { until, .. } => Some(until).filter(|until| *until > now),
        });
        held.min()
    }

    fn show(&self) {
        let shown = self.qualities.iter().map(|(ip, held)| {
            let stage = match &held.stage {
                Stage::Asking(_) => ShownStage::Asking,
                Stage::Found { .. } => ShownStage::Found,
                Stage::Failed { failures, .. } => ShownStage::Failed { failures },
            };
            let quality = held.last.as_ref();
            (ip.as_str(), ShownQuality { quality, stage })
        });
        let (mut services, mut outbounds) = (BTreeMap::new(), BTreeMap::new());
        for (target, state, found) in self.routed.shown() {
            match target {
                Target::Service(name) => {
                    let found = found.and_then(Found::check);
                    services.insert(name.as_str(), ServiceEntry { state, found });
                }
                Target::Outbound(node) => {
                    let found = found.and_then(Found::exit);
                    outbounds.insert(node.as_str(), ExitEntry { state, found });
                }
            }
        }
        let shown = Shown {
            services,
            outbounds,
            qualities: shown.collect(),
        };
        self.topics
            .publish(BTreeMap::from([topic().showing(&shown)]));
    }
}

impl Asks for Arc<Sources> {
    fn route(&self, heard: UnboundedSender<Heard>) -> BoxFuture<'static, ()> {
        route::follow(self.clone(), heard).boxed()
    }

    fn routed(&self, target: Target, route: Route, kept: Option<Kept>) -> BoxFuture<'static, Told> {
        let sources = self.clone();
        let told = async move {
            let told = exits::ask(&sources, &target, route, kept).await;
            told.unwrap_or_else(|error| {
                (sources.log)(&format!("{target:?} was not checked: {error}"));
                Told::default()
            })
        };
        told.boxed()
    }

    fn quality(&self, ip: String, skips_stored: bool) -> BoxFuture<'static, Checked> {
        let sources = self.clone();
        let checked = async move {
            let log = |what: &str, error| (sources.log)(&format!("{what} an IP quality: {error}"));
            if !skips_stored {
                let wanted = ip.clone();
                let stored = sources
                    .state
                    .run(move |state| Ok(ip_qualities::fresh(&state.database.conn, &wanted)?));
                match stored.await {
                    Ok(Some(stored)) => return Ok(stored),
                    Ok(None) => {}
                    Err(error) => log("read", error),
                }
            }
            let found = quality::look_up(&ip, |url| quality::read(&sources.net, url)).await;
            let found = found.inspect_err(|failures| {
                (sources.log)(&format!("no IP quality of {ip}: {failures:?}"));
            })?;
            let row = found.clone();
            let kept = sources
                .state
                .change(move |state| state.write(|tx, _| ip_qualities::put(tx, &row)));
            if let Err(error) = kept.await {
                log("keep", error);
            }
            Ok((found, ip_qualities::LASTS))
        };
        checked.boxed()
    }
}

//! Changes of the tailnet that may cut what goes over it, for which the user
//! is asked first. Nothing is kept while they are: what they agreed to comes
//! back with the change, and is judged again.

use std::collections::BTreeSet;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::sync::Arc;

use concord_proto::types::{MeshLoginBy, MeshLoginParams, MeshNetwork, MeshState, MeshStatus};
use concord_proto::ApiError;
use rusqlite::Connection;
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{json, Map, Value as Json};

use super::control::Engine;
use super::previews;
use crate::api::commands;
use crate::queries::Empty;
use crate::record::{Edit, Record};
use crate::run::applying::Turn;
use crate::run::is_session_ended;
use crate::run::status::{runs_as_set, Applied, CoreState};
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::settings::effects::Effects;
use crate::state::State;
use crate::Result;

const DIALER: &str = "tailscale-dialer-proxy";

type Answer<T> = std::result::Result<T, ApiError>;

commands! {
    "tailnet.change": Change => Changed = change_in_turn;
    "tailnet.default_hostname": Empty => String = |engine, _| async move {
        Ok(engine.sources.host.hostname.clone())
    };
    "tailnet.login": Login => () = |engine, asked| async move {
        let network = MeshNetwork::Tailscale;
        let by = MeshLoginParams { network, by: asked.by };
        engine.ask_core("mesh.login", json!(by)).await
    };
    "tailnet.logout": Empty => () = |engine, _| async move {
        engine.ask_core("mesh.logout", json!({"network": "tailscale"})).await
    };
    "tailnet.set_exit": Exit => bool = set_exit_in_turn;
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Login {
    by: MeshLoginBy,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "TailnetChanged")
)]
struct Changed {
    question: Option<Question>,
}

pub(crate) fn default_hostname(device_names: &[String]) -> String {
    let mut labels = device_names.iter().map(|name| dns_label(name));
    let named = labels.find(|label| label.contains(|c: char| c.is_ascii_lowercase()));
    named.unwrap_or_default()
}

/// `SanitizeLabel` of tailscale's util/dnsname/dnsname.go.
fn dns_label(name: &str) -> String {
    let units: Vec<u16> = name.encode_utf16().take(63).collect();
    let name = String::from_utf16_lossy(&units);
    let name = name.trim_matches(|c: char| !c.is_ascii_alphanumeric());
    let label = name.replace([' ', '.', '@', '_'], "-");
    let kept = |c: &char| c.is_ascii_alphanumeric() || *c == '-';
    label
        .chars()
        .filter(kept)
        .collect::<String>()
        .to_ascii_lowercase()
}

async fn change_in_turn(engine: Arc<Engine>, asked: Change) -> Answer<Changed> {
    let turn = engine.core.run().turn().await?;
    let mut core = CoreSays::read(&engine, &turn).await;
    if let Some(dialer) = asked.dialer().filter(|dialer| dialer.name.is_some()) {
        core.dialers = previews::dialers(&*engine.sources, dialer.profile).await?;
    }
    let sources = engine.sources.clone();
    let judged = sources.state.change(move |state| {
        let before = state.settings();
        let outcome = change(state, &asked, &core.running(&engine))?;
        if let Outcome::Written(effects) = outcome {
            engine.settings_changed(state, &before, effects);
        }
        Ok(outcome)
    });
    let question = match judged.await? {
        Outcome::Ask(question) => Some(question),
        Outcome::Written(_) | Outcome::Left => None,
    };
    Ok(Changed { question })
}

/// Answers whether it was set, once the Core runs with it.
async fn set_exit_in_turn(engine: Arc<Engine>, exit: Exit) -> Answer<bool> {
    let turn = engine.core.run().turn().await?;
    let core = CoreSays::read(&engine, &turn).await;
    let (sources, addr) = (engine.sources.clone(), exit.addr().to_owned());
    let setting = engine.clone();
    let set = sources.state.change(move |state| {
        let settings = state.settings();
        let before = set_exit(state, &exit, &core.running(&setting))?;
        // The apply comes in this turn.
        setting.settings_changed(state, &settings, Effects::default());
        Ok(before)
    });
    let Some(before) = set.await? else {
        return Ok(false);
    };
    let Err(error) = turn.apply().await else {
        return Ok(true);
    };
    if !is_session_ended(&error) {
        let undone = sources.state.change(move |state| {
            let settings = state.settings();
            let applied = engine.core.run().shown().status().applied;
            let effects = undo_exit(state, &addr, &before, &applied)?;
            engine.settings_changed(state, &settings, effects);
            Ok(())
        });
        undone.await?;
    }
    Err(error)
}

/// What takes a while to be told, before a change is judged.
struct CoreSays {
    session: Option<u64>,
    status: Option<MeshStatus>,
    dialers: BTreeSet<String>,
}

impl CoreSays {
    async fn read(engine: &Engine, turn: &Turn) -> Self {
        let mut says = CoreSays {
            session: None,
            status: None,
            dialers: BTreeSet::new(),
        };
        if let Some(core) = turn.core() {
            says.session = Some(core.session());
            match core.call("mesh.status", "{}").result().await {
                Ok(status) => says.status = Some(status),
                Err(error) => (engine.sources.log)(&format!("mesh.status: {error}")),
            }
        }
        says
    }

    /// Among the state's commands, as a start and a stop are.
    fn running(self, engine: &Engine) -> Running {
        let run = engine.core.run();
        let (listening, status) = (run.listening(), run.shown().status());
        let is_there = status.core == CoreState::Connected && self.session == Some(status.session);
        let applied = status.applied.tailnet().filter(|_| is_there);
        let (asked, started_at) = listening.mark();
        Running {
            applied: applied.map(|tailnet| tailnet.settings.clone()),
            via: applied.and_then(|tailnet| tailnet.dialer.clone()),
            status: self.status,
            idle: engine.begun.borrow().is_some() && listening.is_idle(),
            run: (status.session, asked, started_at),
            default_hostname: engine.sources.host.hostname.clone(),
            dialers: self.dialers,
        }
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "TailnetChange"))]
pub(crate) struct Change {
    #[serde(deserialize_with = "object")]
    pub seen: Json,
    #[serde(flatten)]
    pub what: What,
    pub agreed: Option<Question>,
}

fn object<'de, D: Deserializer<'de>>(given: D) -> std::result::Result<Json, D::Error> {
    Map::deserialize(given).map(Json::Object)
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) enum What {
    Set(Map<String, Json>),
    Dialer(Dialer),
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "TailnetDialer"))]
pub(crate) struct Dialer {
    pub profile: i64,
    pub seen: Option<String>,
    pub name: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "TailnetQuestion")
)]
pub(crate) struct Question {
    pub phase: Option<MeshState>,
    pub disabling: bool,
    pub new_identity: bool,
    /// The rest is not for the user: a change of it is another matter than the
    /// one they agreed to.
    ground: String,
    node: Option<Node>,
}

type Node = (String, Option<String>);

#[derive(Clone)]
pub(crate) struct Running {
    /// None while it is not known what the Core runs.
    pub applied: Option<Json>,
    pub via: Option<String>,
    pub status: Option<MeshStatus>,
    /// Nothing runs, and nothing is about to.
    pub idle: bool,
    /// Another one is another Core, or a start or a stop since.
    pub run: (u64, u64, Option<u64>),
    pub default_hostname: String,
    pub dialers: BTreeSet<String>,
}

#[derive(Debug, PartialEq)]
pub(crate) enum Outcome {
    Written(Effects),
    Ask(Question),
    /// It is not as the user saw it any more.
    Left,
}

/// Judges and writes in one step, so nothing comes between.
pub(super) fn change(state: &mut State, change: &Change, running: &Running) -> Result<Outcome> {
    let settings = state.settings();
    let current = settings.tailscale().json();
    if let Some(dialer) = change.dialer() {
        let row = Record::find(&state.database.conn, &PROFILES, dialer.profile)?;
        let row = row.filter(|_| settings.current_profile() == Some(dialer.profile));
        let saved = row.map(|row| row.json("overrides").unwrap_or_default());
        let as_seen = saved.is_some_and(|saved| saved[DIALER].as_str() == dialer.seen.as_deref());
        let name = dialer.name.as_ref();
        if !as_seen || name.is_some_and(|name| !running.dialers.contains(name)) {
            return Ok(Outcome::Left);
        }
    }
    if !change.applies_to(current) {
        return Ok(Outcome::Left);
    }
    let next = change.made_to(current);
    let question = running.question(change, current, &next);
    if let Some(agreed) = &change.agreed {
        let moved = agreed.node.is_some() && agreed.node != question.node;
        if agreed.ground != question.ground || moved {
            return Ok(Outcome::Left);
        }
    }
    let enabled = is_enabled(current);
    if (enabled || is_enabled(&next))
        && !running.is_unaffected(&next, change.dialer())
        && change.agreed.as_ref() != Some(&question)
    {
        return Ok(Outcome::Ask(question));
    }
    let dialer = match &change.what {
        What::Dialer(dialer) => dialer,
        What::Set(set) => {
            let edits = set.iter().fold(Edits::default(), |edits, (key, value)| {
                edits.set(&format!("/tailscale/{key}"), value.clone())
            });
            return Ok(Outcome::Written(state.edit(edits)?));
        }
    };
    let (mut set, mut unset) = (Map::new(), Vec::new());
    let path = format!("overrides/{DIALER}");
    match &dialer.name {
        Some(name) => drop(set.insert(path, json!(name))),
        None => unset.push(path),
    }
    let expect = Map::new();
    let edit = Edit { expect, set, unset };
    state.write(|tx: &Connection, _| {
        let mut row = Record::read(tx, &PROFILES, dialer.profile)?;
        row.apply(&edit, &[])?;
        row.write(tx)
    })?;
    Ok(Outcome::Written(Effects {
        apply: enabled,
        ..Effects::default()
    }))
}

impl Change {
    fn dialer(&self) -> Option<&Dialer> {
        match &self.what {
            What::Dialer(dialer) => Some(dialer),
            What::Set(_) => None,
        }
    }

    fn applies_to(&self, current: &Json) -> bool {
        let proposed = self.made_to(&self.seen);
        let bound = is_enabled(&self.seen)
            || is_enabled(current)
            || proposed["exitNode"] != self.seen["exitNode"];
        let is_as_seen = match &self.what {
            What::Set(set) => {
                let is_same = |key| current.get(key).is_some_and(|held| self.seen[key] == *held);
                proposed != self.seen && set.keys().all(is_same)
            }
            What::Dialer(_) => is_enabled(current) == is_enabled(&self.seen),
        };
        is_as_seen && (!bound || registration(current) == registration(&self.seen))
    }

    fn made_to(&self, settings: &Json) -> Json {
        let mut made = settings.clone();
        if let What::Set(set) = &self.what {
            for (key, value) in set {
                made[key] = value.clone();
            }
        }
        made
    }
}

impl Running {
    fn question(&self, change: &Change, current: &Json, next: &Json) -> Question {
        let applied = self.applied.as_ref();
        let status = self.status.as_ref();
        let status =
            status.filter(|_| applied.is_some_and(|applied| runs_as_set(applied, current)));
        let agreed = change.agreed.as_ref();
        let via = change.dialer().and(self.via.as_ref());
        let ground = json!([
            self.run,
            applied.map(registration),
            registration(current),
            via
        ]);
        let mut hasher = DefaultHasher::new();
        ground.to_string().hash(&mut hasher);
        Question {
            phase: status.map(|status| status.state),
            disabling: !is_enabled(next),
            new_identity: registration(applied.unwrap_or(current)) != registration(next),
            ground: format!("{:x}", hasher.finish()),
            node: match status {
                Some(status) => Some(node(status)),
                None => agreed.and_then(|agreed| agreed.node.clone()),
            },
        }
    }

    fn is_unaffected(&self, next: &Json, dialer: Option<&Dialer>) -> bool {
        let Some(applied) = &self.applied else {
            return self.idle;
        };
        if self.idle || !is_enabled(applied) {
            return true;
        }
        let moved = dialer.is_some_and(|dialer| dialer.name != self.via);
        let node = |settings| self.node_of(settings);
        !moved && node(applied).is_some_and(|node| self.node_of(next) == Some(node))
    }

    /// None when it cannot be told from another.
    fn node_of(&self, settings: &Json) -> Option<Json> {
        let mut node = settings.clone();
        node["inbound"] = Json::Null;
        if node["hostname"] == "" {
            node["hostname"] = self.default_hostname.as_str().into();
        }
        (node["hostname"] != "").then_some(node)
    }
}

fn is_enabled(settings: &Json) -> bool {
    settings["enable"] == true
}

fn registration(settings: &Json) -> [&Json; 3] {
    ["controlUrl", "authKey", "ephemeral"].map(|key| &settings[key])
}

fn node(status: &MeshStatus) -> Node {
    let own = status.own.as_ref();
    (status.name.clone(), own.map(|own| own.id.clone()))
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Exit {
    pub seen: Json,
    pub node: Node,
    pub peer: Option<Peer>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "ExitPeer"))]
pub(crate) struct Peer {
    pub id: String,
    pub addr: String,
}

/// Answers the exit before, None where nothing is set. An apply is to follow.
pub(super) fn set_exit(
    state: &mut State,
    exit: &Exit,
    running: &Running,
) -> Result<Option<String>> {
    let settings = state.settings();
    let current = settings.tailscale();
    if *current.json() != exit.seen || !running.offers(exit) {
        return Ok(None);
    }
    state.edit(Edits::default().set("/tailscale/exitNode", exit.addr()))?;
    let before = current.text("exitNode");
    Ok(Some(before.to_owned()))
}

/// Leaves an exit the Core may have taken, and one chosen since.
pub(super) fn undo_exit(
    state: &mut State,
    set: &str,
    before: &str,
    applied: &Applied,
) -> Result<Effects> {
    let is_known = !matches!(applied, Applied::Unknown | Applied::Nothing);
    if !is_known || state.settings().tailscale()["exitNode"] != set {
        return Ok(Effects::default());
    }
    Ok(state.edit(Edits::default().set("/tailscale/exitNode", before))?)
}

impl Exit {
    fn addr(&self) -> &str {
        self.peer.as_ref().map_or("", |peer| &peer.addr)
    }
}

impl Running {
    fn offers(&self, exit: &Exit) -> bool {
        let (Some(applied), Some(status)) = (&self.applied, &self.status) else {
            return false;
        };
        let offered = |peer: &Peer| {
            let mut peers = status.peers.iter().filter(|other| other.id == peer.id);
            peers.any(|other| other.online && other.exit_option && other.addrs.contains(&peer.addr))
        };
        runs_as_set(applied, &exit.seen)
            && status.state == MeshState::Running
            && node(status) == exit.node
            && exit.peer.as_ref().is_none_or(offered)
    }
}

use std::collections::{BTreeMap, VecDeque};
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use concord_common::sync::lock;
use concord_proto::types::{FaultService, ServiceFault, Warning};
use concord_proto::ApiError;
use serde::Serialize;
use serde_json::{json, Value as Json};
use tokio::sync::watch;

use crate::api::Topic;
#[cfg(test)]
use crate::api::TopicSpec;
use crate::making::LeftOut;
use crate::on_demand::{Network, Rule};
use crate::topics::Topics;

/// A client away for longer than this many has missed the oldest.
const NOTICES: usize = 20;
/// The name of the fault where the Core cannot listen for the system's proxy.
pub(crate) const SYSTEM_PROXY: &str = "system-proxy";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "CoreStatus"))]
#[serde(rename_all = "lowercase")]
pub(crate) enum CoreState {
    #[default]
    Disconnected,
    Connecting,
    Connected,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(tag = "state", rename_all = "lowercase")]
pub(crate) enum Applied {
    #[default]
    Nothing,
    /// The last apply failed and may have been taken, another Core has taken
    /// over, or this one had a config when it was found.
    Unknown,
    /// The empty config.
    Fallback,
    Profile {
        id: Option<i64>,
        summary: Option<Summary>,
        #[serde(skip)]
        tailnet: Arc<Tailnet>,
        #[serde(skip)]
        own: Option<Arc<Json>>,
    },
}

/// How much of each the config has.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "AppliedSummary")
)]
pub(crate) struct Summary {
    pub groups: usize,
    pub proxies: usize,
    pub rules: usize,
    pub mitm: bool,
}

/// Why something did not start, or went.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct RunFailure {
    pub code: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    /// The system's error where a policy of it refused the launch.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_error: Option<i32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fault: Option<ServiceFault>,
}

impl RunFailure {
    pub fn of(code: &str) -> Self {
        RunFailure {
            code: Some(code.into()),
            ..Self::default()
        }
    }

    pub fn fault(fault: ServiceFault) -> Self {
        RunFailure {
            fault: Some(fault),
            ..Self::of("fault")
        }
    }
}

impl From<RunFailure> for Json {
    fn from(why: RunFailure) -> Self {
        json!(why)
    }
}

impl Applied {
    pub fn tailnet(&self) -> Option<&Tailnet> {
        match self {
            Applied::Profile { tailnet, .. } => Some(tailnet),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(tag = "state", rename_all = "lowercase")]
#[cfg_attr(
    not(desktop),
    expect(dead_code, reason = "only a desktop asks the user, or can fail")
)]
pub(crate) enum Takeover {
    #[default]
    Off,
    Pending,
    On,
    Failed {
        why: RunFailure,
    },
}

impl Takeover {
    pub fn is_failed(&self) -> bool {
        matches!(self, Takeover::Failed { .. })
    }

    pub fn end(&mut self) {
        if *self == Takeover::On {
            *self = Takeover::Off;
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) enum Requests {
    #[default]
    Direct,
    Core,
    Nowhere,
}

#[derive(Debug, Default, PartialEq)]
pub(crate) struct Tailnet {
    pub settings: Json,
    pub dialer: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "RunStatus"))]
pub(crate) struct Status {
    pub core: CoreState,
    /// Another number is another Core, whose `core.hello` is to be asked for.
    pub session: u64,
    pub stopped_by: Option<RunFailure>,
    /// Why the last start failed.
    #[serde(skip)]
    pub not_started: Option<ApiError>,
    #[serde(skip)]
    pub not_applied: Option<ApiError>,
    pub running: bool,
    /// Whether the app asked the system for a start or a stop, and has not
    /// said yet what came of it.
    pub pending_run: Option<bool>,
    /// The Core listens, behind what the system is to have up for it.
    pub ready: bool,
    /// What the system set up is not what a start would have it set up now.
    pub stale: bool,
    #[cfg_attr(test, schemars(extend("format" = "unix-ms")))]
    pub started_at: Option<u64>,
    pub suspended: bool,
    /// The rules pause it here. A system that starts the tunnel may be behind them.
    #[serde(skip)]
    pub to_pause: bool,
    pub network: Option<Network>,
    pub resumed: bool,
    pub can_resume: bool,
    /// None where a start sets up no tunnel, which it may wait long for.
    #[serde(skip)]
    pub tunnel_up: Option<bool>,
    #[serde(skip)]
    pub requests: Requests,
    /// The Core still listens while the run is paused, and sends everything direct.
    #[serde(skip)]
    pub direct: bool,
    #[serde(skip)]
    pub direct_turns: u64,
    /// As the Core last took it.
    #[serde(skip)]
    pub went: Way,
    #[serde(skip)]
    pub stays_up: bool,
    /// Where the Core listens for what the system sends its proxy.
    #[serde(skip)]
    pub system_proxy: Option<SocketAddr>,
    pub applying: bool,
    pub applied: Applied,
    #[serde(skip)]
    pub loaded: bool,
    /// Another number is another apply, after which lists are to be read again.
    pub applies: u64,
    /// Another number is another edit of what a config is made of, while no Core is there.
    pub config_edits: u64,
    #[serde(flatten)]
    pub left_out: LeftOut,
    pub warnings: Vec<Warning>,
    /// Those that failed and never loaded, not those still on their way.
    pub unloaded_rule_sets: Vec<String>,
    pub faults: Vec<ServiceFault>,
    /// On once the Core is given one, which has it only while it listens.
    pub tun: Takeover,
    pub proxy: Takeover,
    /// The system has what this run set, whatever `proxy` says of the last change.
    pub proxy_is_ours: bool,
    pub tailnet_applied: bool,
    #[serde(skip)]
    pub tailnet_wanted: Json,
    /// Edits of the current profile are left that the Core does not run.
    pub unapplied: bool,
    /// Of the current profile as it is stored, from `Setup::own`.
    #[serde(skip)]
    pub own: Option<Arc<Json>>,
    /// The `own` a config was last made of, whatever came of it.
    #[serde(skip)]
    pub tried: Option<Arc<Json>>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Lister {
    Core,
    Host,
    /// A Core is on its way to a config. Whatever ends that is an edit, or the Core's end.
    Later,
}

/// What the tray shows of it.
#[derive(Clone, Debug, Default, PartialEq)]
pub(crate) struct Look {
    pub started_at: Option<u64>,
    pub suspended: bool,
    pub network: Option<Network>,
    pub tun_failed: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Way {
    pub direct: bool,
    pub turns: u64,
}

impl Status {
    pub fn way(&self) -> Way {
        Way {
            direct: self.direct,
            turns: self.direct_turns,
        }
    }

    /// They go direct only before any config: the empty one refuses them, which is told.
    fn has_routes(&self) -> bool {
        self.running && self.applied != Applied::Nothing
    }

    pub fn takes_requests(&self) -> bool {
        self.has_routes() && !self.suspended && self.tunnel_up != Some(false)
    }

    /// Whatever else has the port would be given the credential.
    pub fn check_port(&self) -> Result<(), ApiError> {
        if self.applied == Applied::Fallback {
            return Err(ApiError::conflict("no_rules", "the Core runs no config"));
        }
        let mut faults = self.faults.iter();
        let fault = faults.find(|fault| match self.system_proxy {
            Some(_) => fault.name == SYSTEM_PROXY,
            None => fault.service == FaultService::Mixed,
        });
        fault.map_or(Ok(()), |fault| Err(unreachable_port(&fault.message)))
    }

    fn requests(&self) -> Requests {
        match self.takes_requests() {
            false => Requests::Direct,
            true if self.core == CoreState::Connected && self.check_port().is_ok() => {
                Requests::Core
            }
            true => Requests::Nowhere,
        }
    }

    pub fn core_connects(&mut self) {
        self.core = CoreState::Connecting;
    }

    pub fn core_opens(&mut self, session: u64) {
        self.went = self.way();
        self.session = session;
        self.stopped_by = None;
        self.forget_core();
    }

    pub fn core_opened(&mut self, has_config: bool, applying: bool) {
        self.core = CoreState::Connected;
        self.loaded = has_config;
        self.applying = applying;
        if has_config {
            self.applied = Applied::Unknown;
        }
    }

    pub fn core_stopped(&mut self, why: RunFailure) {
        self.core = CoreState::Disconnected;
        self.stopped_by = Some(why);
    }

    /// It was gone before it was opened, and no other is on its way.
    pub fn core_unreached(&mut self) {
        if self.core == CoreState::Connecting {
            self.core = CoreState::Disconnected;
        }
    }

    /// One being replaced goes on being shown as connecting.
    pub fn core_gone(&mut self) {
        if self.core == CoreState::Connected {
            self.core = CoreState::Disconnected;
        }
        self.forget_core();
    }

    /// Leaves out what only the Core that is gone could say. Until the next one
    /// has a config, downloads fail rather than go direct while it is to run.
    fn forget_core(&mut self) {
        self.applied = match self.has_routes() {
            true => Applied::Unknown,
            false => Applied::Nothing,
        };
        self.applying = false;
        self.loaded = false;
        self.left_out = LeftOut::default();
        self.warnings.clear();
        self.unloaded_rule_sets.clear();
        self.faults.clear();
        self.tun.end();
    }

    pub fn lister(&self, attached: Option<u64>) -> Lister {
        let is_opened = attached == Some(self.session);
        match self.core {
            CoreState::Connecting => Lister::Later,
            _ if attached.is_none() => Lister::Host,
            CoreState::Connected if is_opened && self.loaded => Lister::Core,
            CoreState::Connected if is_opened && !self.applying => Lister::Host,
            CoreState::Disconnected if is_opened && self.stopped_by.is_some() => Lister::Host,
            _ => Lister::Later,
        }
    }

    fn derive(&mut self) {
        let here = self
            .network
            .as_ref()
            .filter(|_| self.running && self.to_pause);
        self.can_resume = here.is_some_and(Network::has_name);
        self.requests = self.requests();
        let applied = self.applied.tailnet();
        self.tailnet_applied =
            applied.is_some_and(|applied| runs_as_set(&applied.settings, &self.tailnet_wanted));
        self.unapplied = self.core == CoreState::Connected
            && match &self.applied {
                Applied::Nothing => false,
                // A Core just opened is about to be given one.
                Applied::Unknown => !self.applying,
                Applied::Fallback => true,
                Applied::Profile { own, .. } => *own != self.own,
            };
    }
}

pub(crate) fn unreachable_port(why: &str) -> ApiError {
    ApiError::rejected_because("request_connection", why)
}

/// Whether the node is up as it is set, but for what is set while it runs.
pub(crate) fn runs_as_set(applied: &Json, wanted: &Json) -> bool {
    let mut settings = wanted.as_object().into_iter().flatten();
    wanted["enable"] == true
        && settings.all(|(key, value)| {
            ["exitNode", "inbound"].contains(&key.as_str()) || applied[key] == *value
        })
}

#[derive(Clone, Copy, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "snake_case")]
#[cfg_attr(
    not(desktop),
    expect(dead_code, reason = "some go wrong only on a desktop")
)]
pub(crate) enum NoticeKind {
    ActionFailed,
    ApplyFailed,
    CoreFailed,
    CoreLost,
    DownloadFailed,
    PickFailed,
    PortRefused,
    ProxyFailed,
    SaveFailed,
    SettingsFailed,
    StartFailed,
    StopFailed,
    TunFailed,
    UpdateFailed,
}

#[derive(Clone, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "RunNotice"))]
pub(crate) struct Notice {
    pub id: u64,
    pub kind: NoticeKind,
    /// In the user's language, to be shown where the app is not.
    pub text: String,
    /// A `RunFailure`, the error of a command, a port or a list of errors.
    pub detail: Json,
}

const RUN: Topic<Status> = Topic::new("run");
const NOTICED: Topic<VecDeque<Notice>> = Topic::new("notices");

#[cfg(test)]
pub(crate) fn topics() -> Vec<TopicSpec> {
    vec![RUN.spec(), NOTICED.spec()]
}

/// The topics `run`, and `notices`, each of which a client shows once. Both are
/// there from the start, as a client opens only when it has every topic.
pub(crate) struct Shown {
    topics: Arc<Topics>,
    state: Mutex<(Status, VecDeque<Notice>)>,
    applies: watch::Sender<u64>,
    connected: watch::Sender<Option<u64>>,
    ready: watch::Sender<bool>,
    listens: watch::Sender<bool>,
    direct: watch::Sender<bool>,
    look: watch::Sender<Look>,
    edits: watch::Sender<()>,
    /// The last notice.
    noticed: watch::Sender<u64>,
    log: Log,
    words: Words,
}

pub(crate) type Log = Box<dyn Fn(&str) + Send + Sync>;
pub(crate) type Words = Box<dyn Fn(NoticeKind, &Json) -> String + Send + Sync>;

impl Shown {
    pub fn new(topics: Arc<Topics>, log: Log, words: Words) -> Self {
        let shown = Shown {
            topics,
            state: Mutex::default(),
            applies: watch::Sender::default(),
            connected: watch::Sender::default(),
            ready: watch::Sender::default(),
            listens: watch::Sender::default(),
            direct: watch::Sender::default(),
            look: watch::Sender::default(),
            edits: watch::Sender::default(),
            noticed: watch::Sender::default(),
            log,
            words,
        };
        shown.edit(|_| {});
        shown.on_demand(None, false);
        shown.publish(NOTICED.showing(&VecDeque::new()));
        shown
    }

    pub fn log(&self, line: &str) {
        (self.log)(line);
    }

    pub fn status(&self) -> Status {
        lock(&self.state).0.clone()
    }

    pub fn edit(&self, change: impl FnOnce(&mut Status)) {
        let mut state = lock(&self.state);
        change(&mut state.0);
        state.0.derive();
        self.publish(RUN.showing(&state.0));
        tell(&self.applies, state.0.applies);
        let connected = state.0.core == CoreState::Connected;
        tell(&self.connected, connected.then_some(state.0.session));
        tell(&self.ready, state.0.ready);
        tell(&self.listens, state.0.running && !state.0.suspended);
        tell(&self.direct, state.0.direct);
        let look = Look {
            started_at: state.0.started_at,
            suspended: state.0.suspended,
            network: state.0.network.clone(),
            tun_failed: state.0.tun.is_failed(),
        };
        tell(&self.look, look);
        self.edits.send_replace(());
    }

    pub fn edits(&self) -> watch::Receiver<()> {
        self.edits.subscribe()
    }

    /// Changes when the Core took a config, be it the empty one.
    pub fn applies(&self) -> watch::Receiver<u64> {
        self.applies.subscribe()
    }

    /// The session with a Core that is set up.
    pub fn connected(&self) -> watch::Receiver<Option<u64>> {
        self.connected.subscribe()
    }

    pub fn ready(&self) -> watch::Receiver<bool> {
        self.ready.subscribe()
    }

    #[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
    pub fn look(&self) -> watch::Receiver<Look> {
        self.look.subscribe()
    }

    /// Whether the user has the Core listen and the network is not excluded.
    pub fn listens(&self) -> watch::Receiver<bool> {
        self.listens.subscribe()
    }

    pub fn direct(&self) -> watch::Receiver<bool> {
        self.direct.subscribe()
    }

    pub fn on_demand(&self, rules: Option<&[Rule]>, paused: bool) {
        let shown = rules.map(|rules| json!({"rules": rules, "paused": paused}));
        self.publish(("on_demand", json!(shown).to_string()));
    }

    pub fn notice(&self, kind: NoticeKind, detail: impl Into<Json>) {
        let detail = detail.into();
        let text = (self.words)(kind, &detail);
        let (_, notices) = &mut *lock(&self.state);
        let id = notices.back().map_or(1, |last| last.id + 1);
        notices.push_back(Notice {
            id,
            kind,
            text,
            detail,
        });
        if notices.len() > NOTICES {
            notices.pop_front();
        }
        self.publish(NOTICED.showing(notices));
        self.noticed.send_replace(id);
    }

    #[cfg_attr(
        not(desktop),
        expect(dead_code, reason = "only a desktop notifies by itself")
    )]
    pub fn noticed(&self) -> watch::Receiver<u64> {
        self.noticed.subscribe()
    }

    #[cfg_attr(
        not(desktop),
        expect(dead_code, reason = "only a desktop notifies by itself")
    )]
    pub fn notices_after(&self, last: u64) -> Vec<Notice> {
        let (_, notices) = &*lock(&self.state);
        let later = notices.iter().filter(|notice| notice.id > last);
        later.cloned().collect()
    }

    /// With the kind of the error and where it is, which the app words.
    pub fn failed(&self, kind: NoticeKind, error: &ApiError) {
        if matches!(kind, NoticeKind::StartFailed) {
            lock(&self.state).0.not_started = Some(error.clone());
        }
        self.notice(kind, json!(error.to_object()));
    }

    fn publish(&self, shown: (&'static str, String)) {
        self.topics.publish(BTreeMap::from([shown]));
    }
}

fn tell<T: PartialEq>(told: &watch::Sender<T>, now: T) {
    told.send_if_modified(|last| {
        let changed = *last != now;
        *last = now;
        changed
    });
}

pub(crate) fn now() -> u64 {
    let since = SystemTime::now().duration_since(UNIX_EPOCH);
    since.unwrap_or_default().as_millis() as u64
}

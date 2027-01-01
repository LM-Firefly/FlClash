mod applying;
mod calls;
mod collector;
pub(crate) mod core;
mod events;
mod gathering;
mod listening;
mod status;
mod sync;

use std::collections::BTreeMap;
use std::future::ready;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{GeneralState, Picks, ResourcePhase, ServiceFault, UsageBatch, Warning};
use concord_proto::ApiError;
use futures_util::future::{BoxFuture, FutureExt};
use serde_json::{json, Value as Json};
use tokio::sync::watch;
use tokio::task::JoinHandle;

use self::core::Script;
use super::applying::Run;
use super::gathering::Gathering;
use super::replay::Record;
use super::status::{NoticeKind, Status, Summary};
use super::{Composed, Inputs, Made, Rights, Saved, Syncing, Write};
use crate::making::LeftOut;
use crate::relay::{Caller, CorePort, Relay};
use crate::topics::Topics;
use crate::updates::no_core;

/// The settings a test gives.
pub(crate) struct Settings {
    pub current_profile: AtomicI64,
    pub made: Mutex<Result<Made, ApiError>>,
    pub picks: Arc<Mutex<BTreeMap<(i64, String), String>>>,
    pub saved: Mutex<Picks>,
    /// Up to which of those `picks` has, by profile.
    pub collected: Arc<Mutex<BTreeMap<i64, u64>>>,
    pub adopted: Mutex<Vec<GeneralState>>,
    /// How many changes of the Core's were saved at once.
    pub batches: Mutex<Vec<usize>>,
    pub refuses_port: bool,
    /// Nothing can be saved.
    pub fails: AtomicBool,
    pub closes_connections: bool,
    pub records_usage: AtomicBool,
    /// The ids of the usage batches.
    pub stored: Mutex<Vec<u64>>,
    /// No batch is stored while this is held.
    pub storing: watch::Sender<bool>,
    pub wants_tun: AtomicBool,
    pub listens: bool,
    pub starts_run: bool,
    /// What makes a config is not there.
    pub unmade: AtomicBool,
    pub composed: AtomicUsize,
    /// How often the rule sets were recorded.
    pub recorded: AtomicUsize,
    pub download_failed: Mutex<Option<ApiError>>,
    pub ignored_inbounds: AtomicU64,
    /// No config is made while this is held.
    pub held: watch::Sender<bool>,
    pub gathering: Gathering,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            current_profile: AtomicI64::new(7),
            made: Mutex::new(Ok(made("made", ""))),
            picks: Arc::default(),
            saved: Mutex::default(),
            collected: Arc::default(),
            adopted: Mutex::default(),
            batches: Mutex::default(),
            refuses_port: false,
            fails: AtomicBool::new(false),
            closes_connections: false,
            records_usage: AtomicBool::new(false),
            stored: Mutex::default(),
            storing: watch::Sender::new(false),
            wants_tun: AtomicBool::new(false),
            listens: true,
            starts_run: true,
            unmade: AtomicBool::new(false),
            composed: AtomicUsize::new(0),
            recorded: AtomicUsize::new(0),
            download_failed: Mutex::default(),
            ignored_inbounds: AtomicU64::new(0),
            held: watch::Sender::new(false),
            gathering: Gathering::default(),
        }
    }
}

pub(crate) fn made(digest: &str, rest: &str) -> Made {
    Made {
        sha256: digest.into(),
        beside: rest.into(),
    }
}

fn full() -> ApiError {
    ApiError::unavailable("storage", "the disk is full")
}

impl Inputs for Settings {
    fn gathering(&self) -> &Gathering {
        &self.gathering
    }

    async fn compose(&self, tun: bool, sync: Syncing) -> Result<Composed, ApiError> {
        self.collect(sync, true).await;
        let profile = self.current_profile.load(Ordering::Relaxed);
        let _ = self.held.subscribe().wait_for(|held| !held).await;
        if self.unmade.load(Ordering::Relaxed) {
            return Err(no_core());
        }
        let number = self.composed.fetch_add(1, Ordering::Relaxed) + 1;
        Ok(Composed {
            profile: Some(profile),
            apply_params: json!({"config": number, "tun": tun}).to_string(),
            picks: BTreeMap::new(),
            patch_when_unchanged: json!({"beside": number}).to_string(),
            made: lock(&self.made).clone(),
            stamps: String::new(),
            general: Json::Null,
            summary: Some(Summary {
                groups: 0,
                proxies: 0,
                rules: number,
                mitm: false,
            }),
            bypasses: None,
            tailnet: Arc::default(),
            own: None,
            left_out: LeftOut {
                ignored_inbounds: self.ignored_inbounds.load(Ordering::Relaxed),
                ..LeftOut::default()
            },
            download_failed: lock(&self.download_failed).clone(),
        })
    }

    fn changed(&self) {}

    fn words(&self, _: NoticeKind, _: &Json) -> String {
        String::new()
    }

    async fn discard(&self) {}

    async fn patch_params(&self, tun: bool) -> String {
        json!({"tun": tun}).to_string()
    }

    fn init_params(&self) -> String {
        json!({"home": "here"}).to_string()
    }

    fn pick(&self, profile: i64, group: &str, proxy: &str, saved: Saved) {
        if self.fails.load(Ordering::Relaxed) {
            return saved(Err(full()));
        }
        let before = lock(&self.picks).insert((profile, group.into()), proxy.into());
        saved(Ok(before.unwrap_or_default()));
    }

    async fn undo_pick(
        &self,
        profile: i64,
        group: &str,
        proxy: &str,
        before: &str,
    ) -> Result<(), ApiError> {
        let mut picks = lock(&self.picks);
        if let Some(picked) = picks.get_mut(&(profile, group.into())) {
            if picked == proxy {
                *picked = before.into();
            }
        }
        Ok(())
    }

    fn note_geo(&self, _: Option<(String, ResourcePhase, String)>) {}

    async fn record_rule_sets(&self) {
        self.recorded.fetch_add(1, Ordering::Relaxed);
    }

    fn adopt(
        &self,
        changes: Vec<Write>,
        sync: Syncing,
    ) -> BoxFuture<'static, Result<Option<u16>, ApiError>> {
        if self.fails.load(Ordering::Relaxed) {
            return ready(Err(full())).boxed();
        }
        lock(&self.batches).push(changes.len());
        let (mut port, mut picked) = (None, vec![]);
        for change in changes {
            match change {
                Write::Picks(picks) => picked.push((picks, true)),
                Write::LastPicks(picks) => picked.push((picks, false)),
                Write::General(general) => {
                    port = Some(general.mixed_port);
                    lock(&self.adopted).push(*general);
                }
            }
        }
        let port = port.filter(|_| self.refuses_port);
        let (picks, collected) = (self.picks.clone(), self.collected.clone());
        // The caller holds `sync` until it waits.
        async move {
            for (made, waits) in picked {
                take(&picks, &collected, &made, &sync, waits);
            }
            Ok(port)
        }
        .boxed()
    }

    fn collect(&self, sync: Syncing, waits: bool) -> BoxFuture<'static, ()> {
        take(
            &self.picks,
            &self.collected,
            &lock(&self.saved),
            &sync,
            waits,
        );
        ready(()).boxed()
    }

    fn adopted(&self) -> BoxFuture<'static, ()> {
        ready(()).boxed()
    }

    fn starts_run(&self) -> bool {
        self.starts_run
    }

    fn replay(&self) -> Option<String> {
        None
    }

    fn record(&self) -> Option<&Record> {
        None
    }

    fn may_pause(&self) -> bool {
        false
    }

    fn may_listen(&self) -> bool {
        self.listens
    }

    fn wants_tun(&self) -> bool {
        self.wants_tun.load(Ordering::Relaxed)
    }

    fn closes_connections(&self) -> bool {
        self.closes_connections
    }

    fn records_usage(&self) -> bool {
        self.records_usage.load(Ordering::Relaxed)
    }

    /// Goes on when no longer waited for, as the thread that stores does.
    async fn store_usage(&self, batch: UsageBatch) -> Result<(), ApiError> {
        let _ = self.storing.subscribe().wait_for(|held| !held).await;
        if self.fails.load(Ordering::Relaxed) {
            return Err(full());
        }
        lock(&self.stored).push(batch.id);
        Ok(())
    }
}

/// What the Core has picked in `G` of the config of profile 7.
fn picks(seq: u64, proxy: &str) -> Picks {
    Picks {
        label: Some("7".into()),
        seq,
        selection: [("G".into(), proxy.into())].into(),
        changed: [("G".into(), seq)].into(),
    }
}

fn take(
    own: &Mutex<BTreeMap<(i64, String), String>>,
    collected: &Mutex<BTreeMap<i64, u64>>,
    picks: &Picks,
    sync: &Syncing,
    waits: bool,
) {
    let label = picks.label.as_deref();
    let Some(profile) = label.and_then(|label| label.parse().ok()) else {
        return;
    };
    let mut collected = lock(collected);
    let from = collected.entry(profile).or_default();
    let is_picking = |group: &str| lock(sync).is_picking(profile, group);
    let later = picks.changed.iter().filter(|(_, at)| **at > *from);
    let (picking, others): (Vec<_>, Vec<_>) = later.partition(|(group, _)| is_picking(group));
    let first = picking.iter().map(|(_, at)| **at).min().filter(|_| waits);
    let upto = first.map_or(picks.seq.max(*from), |at| at - 1);
    for (group, _) in others.into_iter().filter(|(_, at)| **at <= upto) {
        let proxy = picks.selection.get(group).cloned();
        lock(own).insert((profile, group.clone()), proxy.unwrap_or_default());
    }
    *from = upto;
}

impl Settings {
    /// What is picked in `G`.
    pub fn picked(&self, profile: i64) -> Option<String> {
        lock(&self.picks).get(&(profile, "G".into())).cloned()
    }
}

#[derive(Default)]
struct Allowed {
    faults: Mutex<Vec<ServiceFault>>,
}

impl Rights for Allowed {
    async fn may_have_tun(&self, wanted: bool) -> bool {
        wanted
    }

    fn tun_failed(&self, fault: &ServiceFault) {
        lock(&self.faults).push(fault.clone());
    }
}

struct Bench {
    run: Run<Settings>,
    rights: Arc<Allowed>,
    core: Arc<Script>,
    inputs: Arc<Settings>,
    topics: Arc<Topics>,
    port: CorePort,
    serving: Option<JoinHandle<()>>,
}

fn bench(settings: Settings) -> Bench {
    let (relay, port) = Relay::open();
    let (inputs, topics) = (Arc::new(settings), Arc::<Topics>::default());
    let rights = Arc::<Allowed>::default();
    let log = Box::new(|line: &str| eprintln!("{line}"));
    Bench {
        run: Run::start_worker(
            inputs.clone(),
            rights.clone(),
            (),
            relay,
            topics.clone(),
            log,
        ),
        rights,
        core: Arc::default(),
        inputs,
        topics,
        port,
        serving: None,
    }
}

impl Bench {
    /// Another Core, once the last is gone.
    async fn attach(&mut self) -> Caller {
        self.lose().await;
        self.serving = Some(core::attach(&mut self.port, &self.core).await);
        self.run.caller().unwrap()
    }

    async fn lose(&mut self) {
        self.core.end();
        if let Some(serving) = self.serving.take() {
            serving.await.unwrap();
        }
    }

    /// A Core that has taken its first config.
    async fn open(&mut self) {
        let core = self.attach().await;
        self.run.open(core).await.unwrap();
        quiet().await;
        self.core.seen();
    }

    fn status(&self) -> Status {
        self.run.shown().status()
    }

    /// Of an error, its message.
    fn notices(&self) -> Vec<(String, Json)> {
        let (published, _) = self.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        let notices = published["topics"]["notices"].as_array().cloned();
        let notices = notices.unwrap_or_default().into_iter();
        notices
            .map(|mut notice| {
                let kind = notice["kind"].as_str().unwrap().to_owned();
                let detail = &mut notice["detail"];
                let is_error = detail.get("data").is_some();
                let told = if is_error {
                    &mut detail["message"]
                } else {
                    detail
                };
                (kind, told.take())
            })
            .collect()
    }
}

/// Under a paused clock this passes at once, after all that can run has run.
pub(crate) async fn quiet() {
    after(1).await;
}

async fn after(milliseconds: u64) {
    tokio::time::sleep(Duration::from_millis(milliseconds)).await;
}

fn warning(code: &str) -> Warning {
    let warning =
        json!({"level": "warning", "code": code, "path": "/rules/0", "message": "unused"});
    serde_json::from_value(warning).unwrap()
}

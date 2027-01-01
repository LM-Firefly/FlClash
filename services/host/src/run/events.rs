use std::future::pending;
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{
    CoreEvent, EngineStatus, FaultService, GeneralState, ProviderList, ResourceKind, ResourcePhase,
    ServiceFault, WarningList,
};
use concord_proto::{ApiError, ErrorData};
use futures_util::future::BoxFuture;
use serde_json::Value as Json;
use tokio::time::{sleep_until, Instant};

use super::applying::Shared;
use super::status::{NoticeKind, SYSTEM_PROXY};
use super::sync::{Change, Sync, Write};
use super::{Inputs, Rights};
use crate::relay::{Caller, Watch};

const REOPEN_AFTER: Duration = Duration::from_millis(50);
/// Providers load one by one after an apply, each with an event.
const LOADED_AFTER: Duration = Duration::from_millis(600);

/// Takes in what the Core does by itself, until it is gone.
pub(super) async fn follow<I: Inputs>(
    core: Caller,
    shared: Arc<Shared<I>>,
    rights: Arc<impl Rights>,
) {
    tokio::join!(changes(&core, &shared), faults(&core, &shared, &*rights));
}

async fn changes<I: Inputs>(core: &Caller, shared: &Shared<I>) {
    loop {
        let opened = core.call("events.watch", r#"{"state":true}"#);
        match opened.opened::<Json>().await {
            Ok((_, events)) => {
                shared.inputs.note_geo(None);
                take_in(core, shared, events).await;
            }
            Err(error) => shared.shown.log(&format!("events.watch: {error}")),
        }
        if !core.may_reopen(REOPEN_AFTER).await {
            shared.inputs.note_geo(None);
            return;
        }
    }
}

async fn take_in<I: Inputs>(core: &Caller, shared: &Shared<I>, mut events: Watch) {
    let mut baseline = ask(core, shared);
    let mut warnings_at = None;
    let mut rule_sets_at = Some(Instant::now());
    let mut unloaded_at = Some(Instant::now() + LOADED_AFTER);
    loop {
        tokio::select! {
            events = events.next_counted::<CoreEvent>() => {
                let Some((events, dropped)) = events else {
                    warnings(core, shared).await;
                    return;
                };
                if dropped > 0 {
                    shared.inputs.note_geo(None);
                }
                let mut changes = vec![];
                for event in events {
                    match event {
                        CoreEvent::StateChanged { seq, origin, change } => {
                            changes.push(Change { seq, origin, kind: change });
                        }
                        CoreEvent::ResourceUpdate {
                            kind: ResourceKind::Geo,
                            name,
                            phase,
                            error,
                        } => shared.inputs.note_geo(Some((name, phase, error))),
                        CoreEvent::ResourceUpdate {
                            kind,
                            phase: ResourcePhase::Updated,
                            ..
                        } => {
                            let at = Some(Instant::now() + LOADED_AFTER);
                            match kind {
                                ResourceKind::ProxyProvider => warnings_at = at,
                                ResourceKind::RuleProvider => {
                                    (rule_sets_at, unloaded_at) = (at, at);
                                }
                                ResourceKind::Geo | ResourceKind::MitmModule => {}
                            }
                        }
                        CoreEvent::ResourceUpdate {
                            kind: ResourceKind::RuleProvider,
                            phase: ResourcePhase::Failed,
                            ..
                        } => unloaded_at = Some(Instant::now() + LOADED_AFTER),
                        _ => {}
                    }
                }
                save(shared, |sync| {
                    changes.into_iter().filter_map(|change| sync.take(change)).collect()
                })
                .await;
            }
            state = answer(&mut baseline) => {
                let Some((number, _)) = baseline.take() else {
                    continue;
                };
                match state {
                    Ok(state) => save(shared, |sync| sync.settle(number, state)).await,
                    // Before the first apply, which asks for the next.
                    Err(ApiError { data: ErrorData::Conflict { .. }, .. }) => {}
                    Err(error) => shared.shown.log(&format!("config.general: {error}")),
                }
            }
            () = shared.reread.notified() => {
                baseline = ask(core, shared);
                unloaded_at = Some(Instant::now() + LOADED_AFTER);
            }
            () = due(warnings_at) => {
                warnings_at = None;
                warnings(core, shared).await;
            }
            () = due(rule_sets_at) => {
                rule_sets_at = None;
                shared.inputs.record_rule_sets().await;
            }
            () = due(unloaded_at) => {
                unloaded_at = None;
                unloaded(core, shared).await;
            }
        }
    }
}

type General = Result<GeneralState, ApiError>;
type Baseline<'a> = Option<(u64, BoxFuture<'a, General>)>;

fn ask<'a, I: Inputs>(core: &'a Caller, shared: &'a Shared<I>) -> Baseline<'a> {
    let number = lock(&shared.sync).resync()?;
    let state = core.call("config.general", "{}").result();
    Some((number, Box::pin(state)))
}

async fn answer(baseline: &mut Baseline<'_>) -> General {
    match baseline {
        Some((_, state)) => state.await,
        None => pending().await,
    }
}

pub(super) async fn save<I: Inputs>(
    shared: &Shared<I>,
    take: impl FnOnce(&mut Sync) -> Vec<Write>,
) {
    let saving = {
        // Until it has its place among the writes, or a pick would come between.
        let mut sync = lock(&shared.sync);
        let writes = take(&mut sync);
        if writes.is_empty() {
            return;
        }
        shared.inputs.adopt(writes, shared.sync.clone())
    };
    match saving.await {
        Ok(None) => {}
        Ok(Some(port)) => {
            shared.shown.notice(NoticeKind::PortRefused, port);
            shared.edited();
        }
        Err(error) => shared.shown.failed(NoticeKind::SaveFailed, &error),
    }
}

async fn faults<I: Inputs>(core: &Caller, shared: &Shared<I>, rights: &impl Rights) {
    loop {
        let opened = core.call("engine.state", "{}").opened::<EngineStatus>();
        if let Ok((mut latest, mut states)) = opened.await {
            loop {
                if let Some(state) = latest {
                    note(core, shared, rights, state.faults);
                }
                let Some(mut next) = states.next().await else {
                    break;
                };
                latest = next.pop();
            }
        }
        if !core.may_reopen(REOPEN_AFTER).await {
            return;
        }
    }
}

fn note<I: Inputs>(
    core: &Caller,
    shared: &Shared<I>,
    rights: &impl Rights,
    faults: Vec<ServiceFault>,
) {
    let minds_tun = shared.inputs.minds_tun();
    // The VPN sends the apps to the system's proxy, whether the Core is there or not.
    let is_fatal = |fault: &&ServiceFault| {
        fault.name == SYSTEM_PROXY || minds_tun && fault.service == FaultService::Tun
    };
    if let Some(fault) = faults.iter().find(is_fatal) {
        rights.tun_failed(fault);
    }
    shared.shown.edit(|status| {
        if core.is_attached() {
            status.faults = faults;
        }
    });
}

pub(super) async fn warnings<I>(core: &Caller, shared: &Shared<I>) {
    let list = core
        .call("core.lastWarnings", "{}")
        .result::<WarningList>()
        .await;
    match list {
        Ok(WarningList { warnings }) => shared.shown.edit(|status| {
            if core.is_attached() {
                status.warnings = warnings;
            }
        }),
        Err(error) => shared.shown.log(&format!("core.lastWarnings: {error}")),
    }
}

/// Tells of the rule sets that never loaded, whose rules match nothing. The user has no name for
/// a module's.
async fn unloaded<I>(core: &Caller, shared: &Shared<I>) {
    let list = core.call("provider.list", "{}").result::<ProviderList>();
    let providers = match list.await {
        Ok(list) => list.providers.into_iter(),
        Err(error) => return shared.shown.log(&format!("provider.list: {error}")),
    };
    let unloaded =
        providers.filter(|it| it.load_error.is_some() && it.count == 0 && !it.from_module);
    let names = unloaded.map(|it| it.name).collect();
    shared.shown.edit(|status| {
        if core.is_attached() {
            status.unloaded_rule_sets = names;
        }
    });
}

pub(super) async fn due(at: Option<Instant>) {
    match at {
        Some(at) => sleep_until(at).await,
        None => pending().await,
    }
}

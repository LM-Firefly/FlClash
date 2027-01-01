use std::future::Future;
use std::sync::Arc;

use concord_config::mitm::module::ListEdit;
use serde_json::Value as Json;
use tokio::sync::watch;

use super::sources::Sources;
use crate::desktop::network::NetworkService;
use crate::desktop::proxy::{ProxyFailure, ProxySettings};
use crate::desktop::Platform;
use crate::recipe::modules::edited;
use crate::run::status::{NoticeKind, RunFailure, Shown, Takeover};
use crate::settings::Settings;
use crate::worker::Work;

/// Keeps the system's proxy what the run and the settings say. One change is
/// under way at a time, and only the latest goal follows it.
pub(crate) struct SystemProxy {
    goal: Arc<watch::Sender<Goal>>,
    service: watch::Sender<Option<NetworkService>>,
    done: watch::Receiver<bool>,
    _work: Work,
}

#[derive(Clone, PartialEq)]
struct Goal {
    on: bool,
    /// None until the settings are read.
    proxy: Option<ProxySettings>,
    ended: bool,
}

struct Applier<P> {
    platform: Arc<P>,
    shown: Arc<Shown>,
    goal: watch::Receiver<Goal>,
    service: watch::Receiver<Option<NetworkService>>,
    done: watch::Sender<bool>,
}

impl SystemProxy {
    pub fn start_worker<P: Platform>(
        platform: Arc<P>,
        sources: Arc<Sources>,
        shown: Arc<Shown>,
    ) -> Self {
        let (goal, seen) = watch::channel(Goal {
            on: false,
            proxy: None,
            ended: false,
        });
        let goal = Arc::new(goal);
        let (service, primary) = watch::channel(None);
        let (told, done) = watch::channel(false);
        let applier = Applier {
            platform,
            shown: shown.clone(),
            goal: seen,
            service: primary,
            done: told,
        };
        let following = follow(goal.clone(), sources, shown.listens());
        let work = async move {
            tokio::join!(following, applier.work());
        };
        SystemProxy {
            goal,
            service,
            done,
            _work: Work::start(work),
        }
    }

    /// The same goal, told again, is tried again where it failed.
    pub fn retry(&self) {
        self.goal.send_modify(|_| {});
    }

    pub fn moved_to(&self, service: Option<NetworkService>) {
        self.service.send_replace(service);
    }

    /// Is done once what this run set was cleared or could not be. Nothing sets
    /// it after this.
    pub fn end(&self) -> impl Future<Output = ()> + Send + 'static {
        // Told again, a clear that failed is tried again.
        self.goal.send_modify(|goal| goal.ended = true);
        let mut done = self.done.clone();
        async move {
            let _ = done.wait_for(|done| *done).await;
        }
    }
}

async fn follow(
    goal: Arc<watch::Sender<Goal>>,
    sources: Arc<Sources>,
    mut listens: watch::Receiver<bool>,
) {
    let (mut settings, mut bypasses) = (sources.settings.subscribe(), sources.bypasses.subscribe());
    loop {
        let listens_now = *listens.borrow_and_update();
        let edit = bypasses.borrow_and_update().clone();
        let wanted = settings
            .borrow_and_update()
            .as_ref()
            .map(|(settings, _)| wanted(settings, edit.as_ref()));
        goal.send_if_modified(|goal| {
            let (is_on, proxy) = wanted.unzip();
            let next = Goal {
                on: listens_now && is_on == Some(true),
                proxy: proxy.or_else(|| goal.proxy.clone()),
                ended: goal.ended,
            };
            let changes = *goal != next;
            *goal = next;
            changes
        });
        let changed = tokio::select! {
            changed = listens.changed() => changed,
            changed = bypasses.changed() => changed,
            changed = settings.changed() => changed,
        };
        if changed.is_err() {
            return;
        }
    }
}

fn wanted(settings: &Settings, edit: Option<&ListEdit>) -> (bool, ProxySettings) {
    let (network, patch) = (settings.network(), settings.patch());
    let hosts = network["bypassDomain"].as_array().into_iter().flatten();
    let hosts = hosts.filter_map(Json::as_str).map(str::to_owned).collect();
    let edit = edit.filter(|_| settings.decrypts());
    let port = patch["mixed-port"].as_u64();
    let script = network["pacScript"].as_str();
    let proxy = ProxySettings {
        port: port.and_then(|port| port.try_into().ok()).unwrap_or(0),
        bypass_domain: match edit {
            None => hosts,
            Some(edit) => edited(hosts, edit),
        },
        pac_script: script
            .filter(|_| network["pacMode"] == true)
            .map(str::to_owned),
    };
    (network["systemProxy"] == true, proxy)
}

impl<P: Platform> Applier<P> {
    async fn work(mut self) {
        self.clear_unserved().await;
        let mut held: Option<ProxySettings> = None;
        let mut served = vec![];
        // Stays so when a later change of it fails.
        let mut is_ours = false;
        loop {
            let Goal { on, proxy, ended } = self.goal.borrow_and_update().clone();
            if let (Some(proxy), true) = (proxy, on && !ended) {
                let is_held = held.as_ref() == Some(&proxy);
                let only = self.newcomer(&served).filter(|_| is_held);
                if !is_held || only.is_some() {
                    // Told first, for an app whose host is ended halfway.
                    self.show(Takeover::Pending, true);
                    served.extend(only.clone());
                    let set = self.platform.set_proxy(proxy.clone(), only).await;
                    is_ours |= !matches!(&set, Err(failure) if failure.is_unchanged);
                    let set = set.map(|all| {
                        if !is_held {
                            served = all;
                        }
                    });
                    let failed = self.told(set);
                    held = failed.is_none().then_some(proxy);
                    let shown = failed.map_or(Takeover::On, |why| Takeover::Failed { why });
                    self.show(shown, is_ours);
                }
            } else {
                self.show(Takeover::Off, is_ours);
                if is_ours {
                    held = None;
                    let cleared = self.platform.clear_proxy().await;
                    is_ours = self.told(cleared).is_some();
                    self.show(Takeover::Off, is_ours);
                }
            }
            self.done.send_replace(ended);
            tokio::select! {
                changed = self.goal.changed() => if changed.is_err() {
                    return;
                },
                Ok(()) = self.service.changed(), if held.is_some() => {}
            }
        }
    }

    /// The service with the default route, if it came after those `served`. One in
    /// another network location could not be cleared from this one.
    fn newcomer(&mut self, served: &[NetworkService]) -> Option<NetworkService> {
        let service = self.service.borrow_and_update().clone()?;
        let is_here = served.iter().any(|one| one.location == service.location);
        (is_here && !served.contains(&service)).then_some(service)
    }

    async fn clear_unserved(&mut self) {
        let is_known = |goal: &Goal| goal.ended || goal.proxy.is_some();
        let known = self.goal.wait_for(is_known).await;
        let Some((false, Some(proxy))) = known.ok().map(|goal| (goal.ended, goal.proxy.clone()))
        else {
            return;
        };
        let port = proxy.port.try_into().unwrap_or(0);
        if let Err(failure) = self.platform.clear_unserved_proxy(port).await {
            let reason = failure.message;
            let line = format!("clear a system proxy left behind failed: {reason}");
            self.shown.log(&line);
        }
    }

    fn show(&self, proxy: Takeover, is_ours: bool) {
        self.shown.edit(|status| {
            status.proxy = proxy;
            status.proxy_is_ours = is_ours;
        });
    }

    fn told(&self, changed: Result<(), ProxyFailure>) -> Option<RunFailure> {
        let failure = changed.err()?;
        let reason = failure.message;
        let code = failure.needs_admin.then(|| "proxy_needs_admin".into());
        self.shown
            .log(&format!("update system proxy failed: {reason}"));
        let why = RunFailure {
            code,
            message: Some(reason),
            ..RunFailure::default()
        };
        self.shown.notice(NoticeKind::ProxyFailed, why.clone());
        Some(why)
    }
}

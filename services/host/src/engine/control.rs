use std::collections::BTreeMap;
use std::future::Future;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};

use concord_common::sync::lock;
use concord_message::{decode, encode};
use concord_proto::ApiError;
use futures_util::future::{join, ready, BoxFuture, FutureExt};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use tokio::runtime::Handle;
use tokio::sync::{watch, Notify};
use tokio::task::JoinHandle;

use super::app::{self, App, Resident};
use super::app_update::{self, AppUpdate, Replaces};
#[cfg(desktop)]
use super::asked;
#[cfg(any(test, extension))]
use super::asked::Results;
use super::backups::{self, Backups};
#[cfg(desktop)]
use super::cli;
use super::default_network::{self, DefaultNetwork};
use super::delays::{self, Delays};
use super::fetching;
use super::ground::{self, Service};
use super::params::Params;
use super::previews;
use super::probes::{self, Probes};
use super::records::Records;
use super::running;
use super::saves;
use super::sources::{Alone, Sources};
use super::system_work;
use super::tailnet;
#[cfg(desktop)]
use super::trust;
use super::vpn::VpnOptions;
use crate::backup::web_dav::is_same_account;
#[cfg(desktop)]
use crate::desktop::cli::{CliInstall, CliStep};
#[cfg(desktop)]
use crate::desktop::network::NetworkService;
#[cfg(desktop)]
use crate::desktop::trust::TrustStore;
#[cfg(any(test, extension))]
use crate::handed;
use crate::icon_cache::IconCache;
use crate::making::Writes;
use crate::mcp;
use crate::on_demand::{Network, WifiSsidPermission};
use crate::queries::Empty;
use crate::recipe::HostKind;
use crate::relay::Relay;
use crate::run::applying::Run;
use crate::run::listening::Seen;
use crate::run::replay::Record;
use crate::settings::edits::Edits;
use crate::settings::effects::Effects;
use crate::settings::Settings;
use crate::state::{answer, State};
use crate::topics::Topics;
use crate::updates::{Due, Updates};
use crate::worker::closed;

/// The topic of whether the system is to start the app at boot.
const AT_BOOT: &str = "starts_at_boot";

pub(crate) type Done = BoxFuture<'static, Result<(), ApiError>>;

pub(super) type Answer = BoxFuture<'static, Result<Vec<u8>, ApiError>>;

pub(crate) type Command = Box<dyn FnOnce(&Arc<Engine>, Option<Box<RawValue>>) -> Answer + Send>;

/// Whose Core it is decides what can be asked of it.
pub(crate) trait Starts: Send + Sync {
    fn run(&self) -> &Run<Sources>;
    fn abilities(&self) -> &'static [&'static str];
    /// Has the Core run the config without listening.
    fn connect(&self);
    fn start(&self) -> Result<(), ApiError>;
    fn stop(&self) -> Result<(), ApiError>;
    fn restart(&self) -> Done;
    fn apply(&self, force: bool) -> Done {
        self.run().apply(force).boxed()
    }
    fn switched(&self) {
        self.run().switched();
    }
    fn tun_turned_on(&self) {
        self.run().edited();
    }
    /// Tries what failed again, while its setting stays on.
    /// Without asking the user for it.
    fn may_have_tun(&self) -> BoxFuture<'static, bool> {
        ready(false).boxed()
    }
    fn retry_tun(&self) {}
    fn retry_proxy(&self) {}
    /// The network service that has the default route now, on macOS.
    #[cfg(desktop)]
    fn proxy_service(&self, _: Option<NetworkService>) {}
    fn reach(&self, _: Option<Endpoint>) {}
    /// Only a desktop has the host ask for it.
    fn wifi_permission(&self, _asks: bool) -> BoxFuture<'static, Option<WifiSsidPermission>> {
        ready(None).boxed()
    }
    #[cfg(desktop)]
    fn trust_store(&self) -> Result<Arc<dyn TrustStore>, ApiError> {
        Err(ApiError::unsupported_method("trust"))
    }
    #[cfg(desktop)]
    fn cli(&self, _: CliStep) -> BoxFuture<'static, Result<CliInstall, ApiError>> {
        ready(Err(ApiError::unsupported_method("cli"))).boxed()
    }
    /// None where the app cannot be replaced from here.
    fn replacer(&self) -> Option<&dyn Replaces> {
        None
    }
    fn collect_usage(&self);
    fn record_usage(&self, on: bool);
    /// Clears the system's proxy, which is not set again.
    fn end_proxy(&self) -> BoxFuture<'static, ()> {
        ready(()).boxed()
    }
    /// Fails where a Core it is to end may go on.
    fn end(&self) -> Done {
        self.run().end().map(Ok).boxed()
    }
}

/// Has the Core run what the app's state says, and does what clients ask of it.
pub(crate) struct Engine {
    pub(crate) sources: Arc<Sources>,
    pub(crate) topics: Arc<Topics>,
    /// What a client that asks for access records is told of. On Android it is apart from
    /// `Sources::records`, as the app adds the Core's to those by itself.
    pub(crate) seen: Arc<Records>,
    pub(super) core: Box<dyn Starts>,
    pub(super) updates: Updates<Arc<Sources>>,
    pub icons: Arc<IconCache>,
    pub(super) backups: Backups,
    pub(super) app_update: AppUpdate,
    #[cfg(any(test, extension))]
    pub(super) results: Results,
    pub(crate) probes: Probes,
    pub(super) default_network: DefaultNetwork,
    pub(super) begun: watch::Sender<Option<Begin>>,
    pub(super) options: Arc<VpnOptions>,
    pub(crate) service: Arc<Service>,
    pub(super) closing: watch::Sender<bool>,
    leaving: AtomicBool,
    /// The next `run.begin` starts the run whatever the settings say.
    pub(crate) resumes: AtomicBool,
    /// The app may read the name of the Wi-Fi now, or no longer.
    pub(super) wifi_permission: Notify,
    pub(super) delays: Delays,
    pub(super) recordings: Arc<watch::Sender<usize>>,
    pub(super) autostart_asked: watch::Sender<u64>,
    /// Another app is there to be shown what the system has now.
    #[cfg(desktop)]
    pub(crate) app_came: Notify,
    pub(crate) app: watch::Sender<App>,
    /// None where the host ends with the app.
    pub(crate) resident: OnceLock<Resident>,
    end_tray: OnceLock<Box<dyn Fn() -> BoxFuture<'static, ()> + Send + Sync>>,
    /// The state's thread, where edits are done, is outside of it.
    runtime: Handle,
}

#[derive(Clone, Copy, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(super) struct Begin {
    #[serde(default)]
    pub after_crash: bool,
}

#[derive(Default, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(super) struct Start {
    #[serde(default)]
    quiet: bool,
    #[serde(flatten)]
    alone: Alone,
}

#[derive(Clone, PartialEq, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "TunnelAddress"))]
pub(crate) struct Endpoint {
    pub address: String,
    pub token: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(super) struct Observed {
    /// None while it is stopped.
    #[cfg_attr(test, schemars(extend("format" = "unix-ms")))]
    started_at: Option<u64>,
    #[serde(default)]
    tunnel_up: bool,
    /// The `number` of the config the app started it with.
    started_with: Option<u64>,
    endpoint: Option<Endpoint>,
    #[serde(default)]
    paused: bool,
    network: Option<Network>,
    #[serde(default)]
    resumed: bool,
    /// From an app whose system judges the network: whether it holds the tunnel
    /// down. The pause, the network and what was resumed are then not told.
    held: Option<bool>,
}

pub(crate) fn find(name: &str) -> Option<Command> {
    Some(match name {
        "records.log" => Box::new(|engine, line| {
            let added = decode(line.as_deref()).map(|line| engine.records().add(&line));
            ready(added.map(|()| answer(engine.topics.rev(), b"null"))).boxed()
        }),
        "mitm.make_ca" => ask(|engine, Empty {}| async move { engine.make_ca().await }),
        "settings.edit" => tell(Engine::edit),
        "ui.gone" => tell(Engine::app_gone),
        "run.compose" => ask(previews::compose),
        _ => {
            let others = [
                #[cfg(desktop)]
                asked::find,
                app::find,
                app_update::find,
                backups::find,
                default_network::find,
                delays::find,
                tailnet::find,
                fetching::find,
                ground::find,
                previews::find,
                running::find,
                system_work::find,
                #[cfg(desktop)]
                cli::find,
                #[cfg(desktop)]
                trust::find,
            ];
            return others.iter().find_map(|find| find(name));
        }
    })
}

/// In its turn among the state's commands, for until the database is open there
/// are no settings to run the Core with.
pub(super) fn tell<P: DeserializeOwned + 'static>(
    act: impl FnOnce(&Arc<Engine>, &mut State, P) -> Result<(), ApiError> + Send + 'static,
) -> Command {
    Box::new(|engine, params| {
        let (engine, state) = (engine.clone(), engine.sources.state.clone());
        let told = state.run(move |state| {
            state.run(|state| {
                act(&engine, state, decode(params.as_deref())?)?;
                Ok(b"null".to_vec())
            })
        });
        told.boxed()
    })
}

/// As `tell`, and answers once it is done, which it also is when the client
/// that asked is gone.
pub(crate) fn ask<P, R, W>(act: impl FnOnce(Arc<Engine>, P) -> W + Send + 'static) -> Command
where
    P: DeserializeOwned + 'static,
    R: Serialize + Send + 'static,
    W: Future<Output = Result<R, ApiError>> + Send + 'static,
{
    Box::new(|engine, params| {
        let (engine, topics) = (engine.clone(), engine.topics.clone());
        let state = engine.sources.state.clone();
        let asked = state.run(move |_| {
            let done = act(engine.clone(), decode(params.as_deref())?);
            Ok(engine.spawn(done))
        });
        let done = async move {
            let done = asked.await?.await;
            let done = done.map_err(|error| ApiError::internal(error.to_string()))?;
            let done = done.ok_or_else(closed)??;
            Ok(answer(topics.rev(), &encode(&done)?))
        };
        done.boxed()
    })
}

impl Engine {
    pub fn start(
        sources: Arc<Sources>,
        topics: Arc<Topics>,
        updates: PathBuf,
        core: impl FnOnce(Arc<Sources>, Arc<Topics>, Arc<Service>) -> Box<dyn Starts>,
    ) -> Arc<Self> {
        let options = Arc::new(VpnOptions::new(sources.clone(), topics.clone()));
        let service = Arc::new(Service::new(options.clone(), topics.clone()));
        let core = core(sources.clone(), topics.clone(), service.clone());
        let shown = core.run().shown().clone();
        let _ = sources.status.set(shown.clone());
        let (probes, probed) = Probes::new();
        let seen = match sources.host.kind() {
            HostKind::Desktop => sources.records.clone(),
            _ => Arc::default(),
        };
        let engine = Arc::new(Engine {
            icons: IconCache::new(sources.icons.clone(), sources.net.clone()),
            backups: Backups::default(),
            app_update: AppUpdate::new(updates, &sources.host, core.replacer()),
            #[cfg(any(test, extension))]
            results: Results::default(),
            probes,
            default_network: DefaultNetwork::default(),
            updates: Updates::new(sources.clone()),
            sources,
            topics,
            seen,
            core,
            begun: watch::Sender::new(None),
            options,
            service,
            closing: watch::Sender::new(false),
            leaving: AtomicBool::new(false),
            resumes: AtomicBool::new(false),
            wifi_permission: Notify::new(),
            delays: Delays::default(),
            recordings: Arc::default(),
            autostart_asked: watch::Sender::default(),
            #[cfg(desktop)]
            app_came: Notify::new(),
            app: watch::Sender::default(),
            resident: OnceLock::new(),
            end_tray: OnceLock::new(),
            runtime: Handle::current(),
        });
        engine.backups.publish(&engine.topics);
        engine.app_update.publish(&engine.topics);
        engine.spawn(probes::check(
            engine.sources.clone(),
            engine.topics.clone(),
            probed,
        ));
        engine.spawn(engine.clone().sweep_updates());
        // Before the VPN options: an extension takes some without rules for on demand off.
        let ruled = engine.clone();
        drop(engine.sources.collect_but(|_, _| false, true));
        drop(engine.sources.state.run(move |state| {
            let on_demand = state.settings().on_demand();
            ruled.core.run().listening().on_demand(on_demand);
            ruled.show_boot(&state.settings());
            if ruled.outlives_app() {
                ruled.show_look(state)?;
            }
            Ok(())
        }));
        if engine.sources.host.kind() == HostKind::Desktop {
            engine.spawn(engine.clone().keep_records());
            #[cfg(any(test, queried))]
            engine.spawn(mcp::serve(engine.clone()));
        } else {
            engine.spawn(engine.clone().follow_vpn_options(shown.clone()));
            #[cfg(any(test, extension))]
            engine.spawn(handed::hand_over(engine.clone(), shown.clone()));
            #[cfg(any(extension, all(test, unix)))]
            engine.spawn(mcp::do_errands(engine.clone(), shown.clone()));
        }
        if engine.outlives_app() {
            engine.spawn(engine.clone().follow_look());
            #[cfg(any(test, queried))]
            engine.spawn(join(
                mcp::serve(engine.clone()),
                mcp::keep_records(engine.clone()),
            ));
        }
        engine.spawn(engine.clone().follow_own());
        engine.spawn(engine.clone().forget_other_profiles());
        engine.spawn(engine.clone().read_module_icons());
        engine.spawn(engine.clone().retry_unreached(shown.clone()));
        engine.spawn(engine.clone().check_what_is_due(shown.clone()));
        #[cfg(desktop)]
        engine.spawn(engine.clone().check_trust_by_itself(shown.connected()));
        engine.spawn(engine.clone().follow_pauses(shown.direct()));
        engine
    }

    /// None once the engine is closed, which breaks `work` off.
    pub(super) fn spawn<T: Send + 'static>(
        &self,
        work: impl Future<Output = T> + Send + 'static,
    ) -> JoinHandle<Option<T>> {
        let mut closing = self.closing.subscribe();
        self.runtime.spawn(async move {
            tokio::select! {
                biased;
                _ = closing.wait_for(|closing| *closing) => None,
                done = work => Some(done),
            }
        })
    }

    #[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
    pub(super) fn show_tray(
        &self,
        showing: impl Future<Output = ()> + Send + 'static,
        end: impl Fn() -> BoxFuture<'static, ()> + Send + Sync + 'static,
    ) {
        let _ = self.end_tray.set(Box::new(end));
        self.runtime.spawn(showing);
    }

    /// Takes it away, after which nothing in it does anything.
    fn end_tray(&self) -> BoxFuture<'static, ()> {
        self.end_tray
            .get()
            .map_or_else(|| ready(()).boxed(), |end| end())
    }

    pub fn abilities(&self) -> &'static [&'static str] {
        self.core.abilities()
    }

    /// The Core in the app, where another one routes the traffic.
    pub fn reader(&self) -> Option<&Relay> {
        self.sources.reader.as_ref()
    }

    pub fn close(&self, step: impl Fn(&str) + Clone + Send + 'static) -> Done {
        // The app may be ended before the Core has.
        let saved = self.sources.state.run(|state| Ok(state.flush()?));
        self.closing.send_replace(true);
        drop(self.core.end_proxy());
        let (sources, ended) = (self.sources.clone(), self.core.end());
        let (tray_gone, tray_step, save_step) = (self.end_tray(), step.clone(), step.clone());
        let ended = async move {
            let ended = ended.await;
            step("the Core has ended");
            ended
        };
        let tray_gone = async move {
            tray_gone.await;
            tray_step("the tray is gone");
        };
        let closed = async move {
            sources.end_downloads().await;
            if let Err(error) = saved.await {
                (sources.log)(&format!("save the settings: {error}"));
            }
            save_step("the settings are saved");
            let (ended, ()) = join(ended, tray_gone).await;
            ended
        };
        closed.boxed()
    }

    /// The Core may go on after a close that failed, whatever its status says.
    pub fn while_open(&self) -> Result<&dyn Starts, ApiError> {
        match *self.closing.borrow() {
            true => Err(closed()),
            false => Ok(&*self.core),
        }
    }

    #[cfg_attr(
        not(desktop),
        expect(dead_code, reason = "only a desktop acts without the app")
    )]
    pub(super) fn is_leaving(&self) -> bool {
        self.leaving.load(Ordering::Relaxed)
    }

    pub fn is_running(&self) -> bool {
        self.core.run().shown().status().running
    }

    /// The service of an Android app goes on with it.
    pub fn outlives_app(&self) -> bool {
        self.sources.host.kind() == HostKind::Android
    }

    /// The next may open before `ui.gone` is told of this one, or without it.
    pub fn app_left(&self) {
        self.begun.send_replace(None);
    }

    /// Until it closes, the app may still save its last settings.
    pub fn leave(&self, proxy_cleared: impl FnOnce() + Send + 'static) {
        self.leaving.store(true, Ordering::Relaxed);
        drop(self.end_tray());
        let cleared = self.core.end_proxy();
        self.runtime.spawn(async move {
            cleared.await;
            proxy_cleared();
        });
    }

    pub fn log(&self, message: &str) {
        (self.sources.log)(message);
    }

    pub fn writes(&self) -> Writes {
        self.sources.host.writes.clone()
    }

    /// Once it is closed: resolves when no request and no backup can write any
    /// more.
    pub async fn ended(&self) {
        self.sources.net.ended().await;
        self.backups.ended().await;
    }

    pub fn end_proxy(&self) -> BoxFuture<'static, ()> {
        self.core.end_proxy()
    }

    async fn follow_pauses(self: Arc<Self>, mut direct: watch::Receiver<bool>) {
        while direct.changed().await.is_ok() {
            self.core.run().edited();
        }
    }

    /// Also where no app has begun, which then finds the run as it is.
    pub(super) fn start_run(
        self: &Arc<Self>,
        state: &mut State,
        start: Start,
    ) -> Result<(), ApiError> {
        let core = self.while_open()?;
        self.show_tailnet(&state.settings());
        if start.quiet && self.core.run().shown().status().running {
            return Ok(());
        }
        let mut alone = lock(&self.sources.alone);
        *alone = Alone {
            has_app: alone.has_app,
            ..start.alone
        };
        if alone.trusted_ca.as_deref() == Some("") {
            // The app may find it trusted again, and is to have it used then.
            self.sources.record.iter().for_each(Record::clear);
        }
        drop(alone);
        self.start_as(core, start.quiet)
    }

    fn start_as(&self, core: &dyn Starts, quiet: bool) -> Result<(), ApiError> {
        core.run().shown().edit(|status| status.not_started = None);
        self.service.start(quiet);
        core.start()
    }

    pub(super) fn toggle_run(
        self: &Arc<Self>,
        state: &mut State,
        start: Start,
    ) -> Result<(), ApiError> {
        match self.core.run().shown().status().running {
            true => self.while_open()?.stop(),
            false => self.start_run(state, start),
        }
    }

    /// The run goes on without the app.
    fn app_gone(self: &Arc<Self>, _: &mut State, _: Empty) -> Result<(), ApiError> {
        self.begun.send_replace(None);
        self.default_network.app_gone();
        lock(&self.sources.alone).has_app = false;
        Ok(())
    }

    /// Later ones are from a client that came back.
    pub(super) fn begin(self: &Arc<Self>, state: &mut State, begin: Begin) -> Result<(), ApiError> {
        if self.begun.send_replace(Some(begin)).is_some() {
            return Ok(());
        }
        lock(&self.sources.alone).has_app = true;
        let settings = state.settings();
        self.show_tailnet(&settings);
        if !begin.after_crash {
            self.core.run().claim();
        }
        let resumes = self.resumes.swap(false, Ordering::Relaxed);
        match resumes || settings.app()["autoRun"] == true {
            _ if begin.after_crash => {
                self.core.run().hold();
                self.core.connect();
            }
            true if self
                .while_open()
                .and_then(|core| self.start_as(core, false))
                .is_ok() => {}
            _ => self.core.connect(),
        }
        Ok(())
    }

    /// The first config is not run before the app has begun.
    pub(super) fn switched(&self) {
        if self.begun.borrow().is_some() {
            self.core.switched();
        }
    }

    pub(super) fn observed(
        self: &Arc<Self>,
        _: &mut State,
        observed: Observed,
    ) -> Result<(), ApiError> {
        let run = self.core.run();
        run.started_with(observed.started_with);
        run.listening().observed(Seen {
            since: observed.started_at,
            paused: observed.paused,
            network: observed.network,
            resumed: observed.resumed,
            tunnel_up: observed.tunnel_up,
            // An iPhone takes its VPN down.
            stays_up: self.sources.host.os == "ohos",
            held: observed.held,
        });
        self.core.reach(observed.endpoint);
        Ok(())
    }

    pub(super) fn edit(self: &Arc<Self>, state: &mut State, edits: Edits) -> Result<(), ApiError> {
        self.while_open()?;
        let before = state.settings();
        let effects = state.edit(edits)?;
        self.settings_changed(state, &before, effects);
        Ok(())
    }

    /// The setting may already be on, where the system has it off.
    pub(super) fn set_autostart(
        self: Arc<Self>,
        enabled: bool,
    ) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        let engine = self.clone();
        let edited = self.sources.state.change(move |state| {
            let edits = Edits::default().set("/appSettingProps/autoLaunch", enabled);
            Ok(engine.edit(state, edits)?)
        });
        async move {
            edited.await?;
            self.autostart_asked.send_modify(|asked| *asked += 1);
            Ok(())
        }
    }

    pub(super) fn settings_changed(
        self: &Arc<Self>,
        state: &mut State,
        before: &Settings,
        effects: Effects,
    ) {
        let settings = state.settings();
        let turned = |on: fn(&Settings) -> bool| on(&settings) && !on(before);
        if turned(|settings| settings.patch()["mode"] == "global") {
            let shown = state.write(|tx, _| saves::show_global(tx, &settings));
            if let Err(error) = shown {
                (self.sources.log)(&format!("the global group is not shown: {error}"));
            }
        }
        let account = |settings: &Settings| settings.web_dav().clone();
        if !is_same_account(&account(&settings), &account(before)) {
            self.backups.forget_account(&self.topics);
        }
        let run = self.core.run();
        self.show_tailnet(&settings);
        self.show_boot(&settings);
        if turned(|settings| settings.decrypts()) {
            let engine = self.clone();
            self.spawn(async move { engine.check(Due::Modules).await });
        }
        if settings.records_usage() != before.records_usage() {
            self.core.record_usage(settings.records_usage());
        }
        if effects.listening {
            run.listening().on_demand(settings.on_demand());
        }
        if turned(Settings::asks_for_tun) {
            self.core.tun_turned_on();
        } else if effects.patch {
            run.edited();
        }
        let [table, now] = [before, &settings].map(|settings| {
            let params = Params {
                settings,
                credential: "",
                developer_build: self.sources.host.developer_build,
            };
            params.tailscale_inbound(&[])
        });
        if effects.switched {
            self.switched();
        } else if table != now {
            run.apply_at_once();
        } else if effects.apply {
            run.apply_later(false);
        }
    }

    /// Queued before it returns, so picks are done in the order they are made.
    pub(super) fn pick(
        self: &Arc<Self>,
        profile: i64,
        group: String,
        proxy: String,
    ) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        let (engine, picked) = (self.clone(), self.core.run().pick(profile, group, proxy));
        async move {
            picked.await?;
            engine.probes.picked();
            Ok(())
        }
    }

    fn show_tailnet(&self, settings: &Settings) {
        let wanted = settings.tailscale().json().clone();
        let shown = self.core.run().shown();
        shown.edit(|status| status.tailnet_wanted = wanted);
    }

    /// On a desktop `autostart::follow` sees to it.
    fn show_boot(&self, settings: &Settings) {
        if self.sources.host.kind() == HostKind::Android {
            let is_on = self.sources.starts_itself && settings.starts_by_itself();
            self.topics
                .publish(BTreeMap::from([(AT_BOOT, is_on.to_string())]));
        }
    }
}

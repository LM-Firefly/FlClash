use std::path::PathBuf;
use std::sync::{Arc, Weak};

use concord_proto::ApiError;
use futures_util::future::{ready, BoxFuture, FutureExt};
use tokio::sync::watch;

use super::app::{Asked, Resident};
use super::app_update::Replaces;
use super::autostart;
use super::control::{Done, Engine, Starts};
use super::hotkeys;
use super::links;
use super::network;
use super::notices;
use super::sources::Sources;
use super::system_proxy::SystemProxy;
use super::tray;
use crate::desktop::cli::{self, CliInstall, CliStep};
use crate::desktop::helper::Helper;
use crate::desktop::launch::Launchers;
use crate::desktop::network::NetworkService;
use crate::desktop::run::{Desktop, Parts};
use crate::desktop::trust::{Store, TrustStore};
use crate::desktop::{address, Means, Places, Platform};
use crate::on_demand::WifiSsidPermission;
use crate::relay::CorePort;
use crate::run::applying::Run;
use crate::{Device, Host};

pub(crate) struct Computer<P> {
    pub core: Desktop<Sources, P>,
    /// None in a developer's build, which leaves that of the installed app alone.
    pub proxy: Option<SystemProxy>,
    pub platform: Arc<P>,
    pub replacer: Option<Box<dyn Replaces>>,
    /// Where the Core and the other programs of the app are.
    pub programs: PathBuf,
}

#[cfg(target_os = "macos")]
fn replacer<P: Platform>(platform: Arc<P>, app: PathBuf) -> Option<Box<dyn Replaces>> {
    let bundle = super::app_update::macos::Bundle::of(platform, &app)?;
    Some(Box::new(bundle))
}

#[cfg(windows)]
fn replacer<P: Platform>(platform: Arc<P>, app: PathBuf) -> Option<Box<dyn Replaces>> {
    Some(Box::new(super::app_update::windows::Setup {
        platform,
        app,
    }))
}

#[cfg(target_os = "linux")]
fn replacer<P: Platform>(_: Arc<P>, _: PathBuf) -> Option<Box<dyn Replaces>> {
    None
}

impl<P: Platform> Starts for Computer<P> {
    fn run(&self) -> &Run<Sources> {
        self.core.run()
    }

    fn abilities(&self) -> &'static [&'static str] {
        &["start", "restart"]
    }

    fn connect(&self) {
        self.core.connect();
    }

    fn start(&self) -> Result<(), ApiError> {
        self.core.start();
        Ok(())
    }

    fn stop(&self) -> Result<(), ApiError> {
        self.core.stop();
        Ok(())
    }

    fn restart(&self) -> Done {
        self.core.restart().boxed()
    }

    fn tun_turned_on(&self) {
        self.core.tun_turned_on();
    }

    fn may_have_tun(&self) -> BoxFuture<'static, bool> {
        self.core.is_authorized().boxed()
    }

    fn retry_tun(&self) {
        self.core.retry_tun();
    }

    fn retry_proxy(&self) {
        self.proxy.iter().for_each(SystemProxy::retry);
    }

    fn proxy_service(&self, service: Option<NetworkService>) {
        if let Some(proxy) = &self.proxy {
            proxy.moved_to(service);
        }
    }

    fn wifi_permission(&self, asks: bool) -> BoxFuture<'static, Option<WifiSsidPermission>> {
        let platform = self.platform.clone();
        async move { Some(platform.wifi_permission(asks).await) }.boxed()
    }

    fn trust_store(&self) -> Result<Arc<dyn TrustStore>, ApiError> {
        Ok(Arc::new(Store::new(self.platform.clone())))
    }

    fn cli(&self, step: CliStep) -> BoxFuture<'static, Result<CliInstall, ApiError>> {
        let (platform, programs) = (self.platform.clone(), self.programs.clone());
        async move { cli::take(&*platform, &programs, step).await }.boxed()
    }

    fn replacer(&self) -> Option<&dyn Replaces> {
        self.replacer.as_deref()
    }

    fn collect_usage(&self) {
        self.core.collector().take();
    }

    fn record_usage(&self, on: bool) {
        self.core.collector().record(on);
    }

    fn end(&self) -> Done {
        let (run, closed) = (self.core.end_run(), self.core.close());
        let ended = async move {
            run.await;
            let left = || ApiError::unavailable("core", "the Core did not end");
            closed.await.then_some(()).ok_or_else(left)
        };
        ended.boxed()
    }

    fn end_proxy(&self) -> BoxFuture<'static, ()> {
        match &self.proxy {
            Some(proxy) => proxy.end().boxed(),
            None => ready(()).boxed(),
        }
    }
}

impl Host {
    pub fn run_core<P: Platform>(
        &self,
        device: Device,
        port: CorePort,
        places: Places,
        platform: P,
    ) {
        let platform = Arc::new(platform);
        let (logger, system, own) = (platform.clone(), platform.clone(), platform.clone());
        let hello = self.core_hello(device.debug);
        let is_installed = !device.developer_build;
        let name = places.app.file_stem().unwrap_or_default();
        let name = name.to_string_lossy().into_owned();
        let by_helper = platform.means() == Means::Helper && is_installed;
        let log = Box::new(move |line: &str| logger.log(line));
        let replacer = replacer(platform.clone(), places.app.clone());
        let programs = places.core.parent().unwrap_or(&places.core).to_owned();
        self.run_with(device, None, log, |sources, topics, _| {
            let helper = Arc::new(Helper::new(platform.clone(), places.clone()));
            let address = address();
            let inputs = sources.clone();
            let core = Desktop::start_worker(Parts {
                launch: Launchers {
                    platform: platform.clone(),
                    helper: helper.clone(),
                    core: places.core.clone(),
                    address: address.clone(),
                    by_helper,
                },
                relay: sources.relay.clone(),
                inputs,
                topics,
                platform,
                places,
                helper,
                port,
                address,
                hello,
                check_pid: cfg!(windows),
                timeouts: Default::default(),
            });
            let proxy = is_installed.then(|| {
                let shown = core.run().shown().clone();
                SystemProxy::start_worker(system.clone(), sources, shown)
            });
            Box::new(Computer {
                core,
                proxy,
                platform: own,
                replacer,
                programs,
            })
        });
        if let Some(engine) = self.engine.get() {
            let (refuses, refused) = watch::channel(Default::default());
            let (shows, at_login) = watch::channel(None);
            engine.spawn(network::follow(engine.clone(), system.clone()));
            if engine.sources.starts_itself && system.can_autostart() {
                engine.spawn(autostart::follow(engine.clone(), system.clone(), shows));
            }
            if is_installed {
                engine.spawn(hotkeys::follow(engine.clone(), system.clone(), refuses));
                engine.spawn(links::claim(engine.begun.subscribe(), system.clone()));
            }
            if let Some(quits) = &self.quits {
                self.outlast_app(engine, system.clone(), quits.clone());
            }
            tray::start(engine, system, name, refused, at_login);
        }
    }

    fn outlast_app<P: Platform>(
        &self,
        engine: &Arc<Engine>,
        system: Arc<P>,
        quits: watch::Sender<bool>,
    ) {
        let starter = system.clone();
        let resident = Resident {
            quits,
            start: Box::new(move || starter.start_app()),
        };
        let _ = engine.resident.set(resident);
        let asked = Arc::downgrade(engine);
        self.passwords().when_alone(move || {
            if let Some(engine) = Weak::upgrade(&asked) {
                engine.tell_app(Asked::ShowWindow);
            }
        });
        engine.spawn(notices::follow(engine.clone(), system));
    }
}

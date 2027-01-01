//! One run of the extension: one process, one Core, one `concord_listen`. It
//! starts, is up and ends, only in that order, and its end is the only way out
//! of the process, whatever ended it.

use std::cell::RefCell;
use std::fs::File;
use std::future::{pending, Future};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::pin::pin;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc as blocking, Arc};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;
use serde_json::json;
use serde_json::value::RawValue;
use tokio::sync::mpsc::{self, UnboundedReceiver, UnboundedSender};
use tokio::sync::Notify;
use tokio::task::{spawn_local, JoinHandle};
use tokio::time::{interval_at, sleep, sleep_until, timeout, Instant};

use crate::assistant::Assistant;
use crate::core::Core;
use crate::error::{Result, RunError};
use crate::network::{outside, resolvers, Link, Physical, Reported, Update};
use crate::on_demand::{Change, OnDemand};
use crate::platform::{Ask, Asks, Inbox, Message, Platform};
use crate::proxy;
use crate::session::{Events, Session};
use crate::store::{Device, Failure, Reason, Run, Store};
use crate::system::System;
use crate::usage::Usage;

const START_LIMIT: Duration = Duration::from_secs(60);
const USAGE_EVERY: Duration = Duration::from_secs(15 * 60);
const SETTLE: Duration = Duration::from_millis(200);
/// `MEMORY_LEVEL_LOW` of HarmonyOS, and `MEMORY_LEVEL_MODERATE`, as `VpnAbility.ets` tells them.
const SHORT_OF_MEMORY: i32 = 1;

#[derive(Deserialize)]
pub(crate) struct Input {
    /// The directory the app and the extension share.
    pub shared: PathBuf,
    /// Read before the tunnel is up, after which the system's resolver is the
    /// tunnel's own.
    pub network: Option<Physical>,
    pub request: Option<String>,
}

struct Extension {
    system: System,
    shared: PathBuf,
    core: Rc<dyn Core>,
    asks: Rc<Asks>,
    store: Rc<RefCell<Store>>,
    stopping: Arc<AtomicBool>,
    changes: UnboundedSender<Change>,
    session: RefCell<Option<Rc<Session>>>,
}

struct Up {
    session: Rc<Session>,
    usage: Usage,
    faults: Events,
    port: Option<JoinHandle<()>>,
    /// What the Core was started with.
    resolvers: Vec<String>,
    dns: Vec<String>,
    assistant: Assistant,
    stop: Rc<Notify>,
}

enum End {
    Asked,
    Stopped(blocking::Sender<()>, Option<RunError>),
    Lost(RunError),
}

#[derive(Deserialize)]
struct EngineState {
    faults: Option<Vec<Fault>>,
}

#[derive(Deserialize)]
struct Fault {
    service: String,
    message: String,
}

/// Returns only where `Platform::exit` does.
pub(crate) async fn run(
    input: Input,
    system: System,
    core: Rc<dyn Core>,
    platform: Rc<dyn Platform>,
    inbox: Inbox,
) {
    let Inbox {
        mut messages,
        stopping,
    } = inbox;
    let (changes, ruled) = mpsc::unbounded_channel();
    let extension = Extension {
        system,
        store: Rc::new(RefCell::new(Store::new(&input.shared))),
        shared: input.shared,
        core,
        asks: Rc::new(Asks::new(platform)),
        stopping,
        changes,
        session: RefCell::default(),
    };
    // Before anything a stop can cut short, so that no id is left for a later
    // start to take.
    let (epoch, request, taken) = extension.take_request(input.request);
    let network = input.network;
    let mut current = network.clone();
    let started = match taken {
        Ok(()) => {
            let launch = extension.launch(epoch, request.clone(), network.clone(), ruled);
            extension
                .starting(launch, &mut current, &mut messages)
                .await
        }
        Err(error) => Err(End::Lost(error)),
    };
    let (up, end) = match started {
        Ok(mut up) => {
            let end = extension
                .follow(&mut up, network, current, &mut messages)
                .await;
            (Some(up), end)
        }
        Err(end) => (None, end),
    };
    extension.end(end, up, epoch, request, &mut messages).await;
}

pub(crate) fn starts_again(system: System, store: &Store) -> bool {
    system == System::Ios && store.is_on_demand()
}

impl Extension {
    fn take_request(&self, given: Option<String>) -> (u64, Option<String>, Result<()>) {
        let opened = self.store.borrow_mut().open(now());
        let (epoch, opened) = match opened {
            Ok(epoch) => (epoch, Ok(())),
            Err(error) => (0, Err(error)),
        };
        // The request of an iOS start is at hand whatever else fails.
        match (self.system, opened) {
            (System::Ios, opened) => {
                let given = given.or_else(|| self.store.borrow().held_start());
                (epoch, given, opened)
            }
            (System::Ohos, Err(error)) => (epoch, None, Err(error)),
            (System::Ohos, Ok(())) => match self.store.borrow().take_request() {
                Ok(request) => (epoch, request, Ok(())),
                Err(error) => (epoch, None, Err(error)),
            },
        }
    }

    async fn starting(
        &self,
        launch: impl Future<Output = Result<Up>>,
        current: &mut Option<Physical>,
        messages: &mut UnboundedReceiver<Message>,
    ) -> std::result::Result<Up, End> {
        let mut launch = pin!(launch);
        let mut late = pin!(sleep(START_LIMIT));
        loop {
            tokio::select! {
                biased;
                Some(message) = messages.recv() => match message {
                    Message::Stop(recorded, lost) => return Err(End::Stopped(recorded, lost)),
                    Message::TakeUsage => self.asks.tell(Ask::UsageKept),
                    Message::Network(next) => *current = next,
                    other => self.meanwhile(other),
                },
                up = &mut launch => return up.map_err(End::Lost),
                () = &mut late => {
                    let late = "The tunnel did not come up in time";
                    return Err(End::Lost(RunError::new("timeout", late)));
                }
            }
        }
    }

    async fn launch(
        &self,
        epoch: u64,
        request: Option<String>,
        network: Option<Physical>,
        ruled: UnboundedReceiver<Change>,
    ) -> Result<Up> {
        let limits = self.system.limits();
        if self.system == System::Ohos {
            self.asks.ask(Ask::Attach { epoch }).await?;
        }
        let apply = match &request {
            Some(request) => self.store.borrow().take_start(request)?,
            None => RawValue::from_string(r#"{"source":{"replay":{}}}"#.into())?,
        };
        let standing = self.store.borrow().standing()?;
        let device: Device = serde_json::from_str(standing.network.get())?;
        let resolvers = self.resolvers(network.as_ref(), &device.dns);
        self.core.start()?;
        let session = Session::open(self.core.clone(), limits.call).await?;
        self.session.replace(Some(session.clone()));

        let steps = async {
            let home = json!({ "home": self.shared.join("home") });
            session.call("core.init", Some(&home)).await?;
            let known = Update {
                dns_servers: Some(resolvers.clone()),
                interface_changed: false,
                link: self.link_of(network.as_ref()),
            };
            session.call("network.update", Some(&known)).await?;
            session
                .call_within("config.apply", Some(&*apply), limits.apply)
                .await?;
            let general = session.general().await?;
            if general.fell_back == Some(true) {
                return Err(RunError::new("config", "The Core did not take the config"));
            }

            // iOS has rules of its own, which start and stop the extension.
            let mut on_demand = (self.system == System::Ohos).then(|| {
                OnDemand::new(
                    session.clone(),
                    self.asks.clone(),
                    self.store.clone(),
                    standing.on_demand,
                    network.clone(),
                )
            });
            if let Some(on_demand) = &mut on_demand {
                on_demand.start().await?;
            }

            let establish = Ask::Establish {
                network: &standing.network,
                port: general.mixed_port,
            };
            let established = self.asks.ask(establish).await?;
            let none = || RunError::new("descriptor", "The tunnel has no descriptor");
            let handle = self.core.adopt(established.descriptor.ok_or_else(none)?);
            if handle == 0 {
                return Err(RunError::new("core", "The Core did not take the tunnel"));
            }
            let mut tun = json!({
                "source": {"kind": "inherited", "handle": handle},
                "mtu": device.mtu,
                "address": device.addresses,
                "dns": device.hijacked_dns,
                "refuseIpv6": device.refuse_ipv6,
            });
            if !device.congestion_controller.is_empty() {
                tun["congestionController"] = device.congestion_controller.into();
            }
            session.call("tun.start", Some(&tun)).await?;
            session.call("engine.start", None::<&()>).await?;
            let mut faults = session.watch("engine.state", json!({})).await?;
            if let Some(state) = faults.try_recv() {
                inspect(&state)?;
            }

            // The stop is on its way, and nothing below may follow it.
            if self.stopping.load(Ordering::SeqCst) {
                pending::<()>().await;
            }
            // Nothing below waits, so the run is up as a whole or not at all.
            let token = token()?;
            let listening = self.core.listen(&self.shared.join("c.sock"), &token);
            if listening != 0 {
                let message = format!("The Core does not listen ({listening})");
                return Err(RunError::new("listen", message));
            }
            let started_at = now();
            self.store.borrow_mut().up(Run {
                epoch,
                request,
                token,
                started_at,
                network: standing.revision,
                on_demand: on_demand.as_ref().map(OnDemand::state),
                mcp_fault: None,
            })?;
            self.asks.tell(Ask::Up);
            let usage = Usage::new(&self.shared, session.clone());
            if let Some(on_demand) = on_demand {
                spawn_local(on_demand.follow(ruled));
            }
            let is_proxied = self.system == System::Ios && device.http_proxy.is_some();
            let port = is_proxied.then(|| {
                let asks = self.asks.clone();
                let port = general.mixed_port;
                spawn_local(proxy::follow(session.clone(), asks, standing.network, port))
            });
            Ok((usage, faults, port, started_at))
        };
        let (usage, faults, port, started_at) = tokio::select! {
            biased;
            () = session.gone() => return Err(core_ended()),
            steps = steps => steps?,
        };
        let stop = Rc::new(Notify::new());
        let assistant = Assistant::new(
            &self.shared,
            session.clone(),
            self.asks.clone(),
            started_at,
            self.store.clone(),
            self.system,
            stop.clone(),
        );
        Ok(Up {
            assistant,
            stop,
            session,
            usage,
            faults,
            port,
            resolvers,
            dns: device.dns,
        })
    }

    async fn follow(
        &self,
        up: &mut Up,
        started_in: Option<Physical>,
        mut current: Option<Physical>,
        messages: &mut UnboundedReceiver<Message>,
    ) -> End {
        let id = started_in.as_ref().and_then(|network| network.id);
        let link = self.link_of(started_in.as_ref());
        let reported = Reported::new(up.resolvers.clone(), id, link);
        let reported = Rc::new(RefCell::new(reported));
        let mut settled = (current != started_in).then(Instant::now);
        let mut collect = interval_at(Instant::now() + USAGE_EVERY, USAGE_EVERY);
        self.standing_changed(up);
        loop {
            tokio::select! {
                biased;
                Some(message) = messages.recv() => match message {
                    Message::Stop(recorded, lost) => return End::Stopped(recorded, lost),
                    Message::Network(next) => {
                        current = next;
                        settled = Some(Instant::now() + SETTLE);
                    }
                    Message::StandingChanged => self.standing_changed(up),
                    Message::TakeUsage => self.take_usage(&up.usage),
                    Message::Sleep => self.close_idle(up.session.clone()),
                    other => {
                        if self.system == System::Ohos
                            && matches!(other, Message::Pressure(SHORT_OF_MEMORY..))
                        {
                            up.assistant.forget();
                        }
                        self.meanwhile(other);
                    }
                },
                () = up.session.gone() => return End::Lost(core_ended()),
                () = up.stop.notified() => return End::Asked,
                Some(state) = up.faults.recv() => {
                    if let Err(fault) = inspect(&state) {
                        return End::Lost(fault);
                    }
                }
                () = sleep_until(settled.unwrap_or_else(Instant::now)), if settled.is_some() => {
                    settled = None;
                    if self.system == System::Ios {
                        up.assistant.listen_again();
                    }
                    self.report(up, reported.clone(), current.as_ref());
                    let _ = self.changes.send(Change::Moved(current.clone()));
                }
                _ = collect.tick() => self.attempt("Taking usage", up.usage.take()),
            }
        }
    }

    /// On iOS the Core reads the interface and the router itself.
    fn link_of(&self, network: Option<&Physical>) -> Link {
        match self.system {
            System::Ios => Link::default(),
            System::Ohos => Link::of(network),
        }
    }

    fn resolvers(&self, physical: Option<&Physical>, tunnel: &[String]) -> Vec<String> {
        let Some(physical) = physical else {
            return vec![];
        };
        match self.system {
            System::Ios => physical.dns.clone(),
            System::Ohos => resolvers(physical, tunnel, |name| {
                self.asks.platform.interface_index(name)
            }),
        }
    }

    fn report(&self, up: &Up, reported: Rc<RefCell<Reported>>, current: Option<&Physical>) {
        let id = current.and_then(|current| current.id);
        let told = self.resolvers(current, &up.dns);
        let link = self.link_of(current);
        let (system, tunnel) = (self.system, up.dns.clone());
        let (session, asks) = (up.session.clone(), self.asks.clone());
        self.attempt("Reporting the network", async move {
            let dns = match system {
                System::Ohos => Some(told),
                System::Ios => {
                    let read = asks.ask(Ask::ReadNetwork).await?;
                    outside(read.dns.unwrap_or_default(), &tunnel)
                }
            };
            let update = reported.borrow_mut().next(dns, id, link);
            if let Some(update) = update {
                session.call("network.update", Some(&update)).await?;
            }
            Ok(())
        });
    }

    /// The first reason is the run's. It is on disk before anything here can be
    /// cut short.
    async fn end(
        &self,
        end: End,
        up: Option<Up>,
        epoch: u64,
        request: Option<String>,
        messages: &mut UnboundedReceiver<Message>,
    ) {
        let limits = self.system.limits();
        self.asks.platform.exit_within(limits.exit);
        if let Some(port) = up.as_ref().and_then(|up| up.port.as_ref()) {
            port.abort();
        }
        let (mut error, recorded) = match end {
            End::Stopped(recorded, lost) => {
                // On demand, the system takes the run down for the network.
                let ruled = starts_again(self.system, &self.store.borrow());
                (lost.filter(|_| !ruled), Some(recorded))
            }
            End::Asked => (None, None),
            End::Lost(error) => (Some(error), None),
        };
        let written = if up.is_some() {
            let reason = match error {
                None => Reason::Stopped,
                Some(_) => Reason::Lost,
            };
            let code = error.as_ref().map(|error| &*error.code);
            self.store.borrow_mut().end(epoch, reason, code)
        } else {
            let cancelled = || RunError::new("cancelled", "The start was cancelled");
            let error = error.get_or_insert_with(cancelled);
            let failure = Failure {
                request,
                code: error.code.clone().into_owned(),
                message: error.message.clone(),
            };
            self.store.borrow_mut().fail(failure)
        };
        if let Err(error) = written {
            let message = format!("Recording the end: {}", error.message);
            self.asks.log(&message);
        }
        if let Some(recorded) = recorded {
            let _ = recorded.send(());
        }
        self.asks.tell(Ask::Changed);

        let usage = up.map(|up| up.usage);
        let mut leave = pin!(async {
            if let Some(usage) = &usage {
                self.within(limits.last_usage, usage.finish()).await;
            }
            let last = Ask::Leave {
                code: error.as_ref().map(|error| &*error.code),
                message: error.as_ref().map(|error| &*error.message),
            };
            match limits.leave {
                Some(limit) => {
                    let left = async { self.asks.ask(last).await.map(drop) };
                    self.within(limit, left).await;
                }
                None => {
                    self.asks.tell(last);
                    pending::<()>().await;
                }
            }
        });
        loop {
            tokio::select! {
                biased;
                Some(message) = messages.recv() => match message {
                    Message::Stop(recorded, _) => {
                        let _ = recorded.send(());
                    }
                    Message::TakeUsage => match &usage {
                        Some(usage) => self.take_usage(usage),
                        None => self.asks.tell(Ask::UsageKept),
                    },
                    other => self.meanwhile(other),
                },
                () = &mut leave => break,
            }
        }
        self.asks.platform.exit();
    }

    /// What every phase takes the same way.
    fn meanwhile(&self, message: Message) {
        match message {
            Message::Answer(id, answer) => self.asks.answered(id, answer),
            Message::Resume(on) => {
                let _ = self.changes.send(Change::Resume(on));
            }
            Message::Pressure(level) if !self.core.pressure(level) => {
                if let Some(session) = self.session.borrow().clone() {
                    self.attempt("Reporting memory pressure", async move {
                        let level = json!({ "level": level });
                        session
                            .call("core.setPressure", Some(&level))
                            .await
                            .map(drop)
                    });
                }
            }
            Message::Sleep => self.asks.tell(Ask::Slept),
            Message::Unreadable(error) => {
                let message = format!("The platform's message: {error}");
                self.asks.log(&message);
            }
            _ => {}
        }
    }

    fn standing_changed(&self, up: &Up) {
        up.assistant.follow();
        let standing = self.store.borrow().standing();
        match standing {
            Ok(standing) => {
                let _ = self.changes.send(Change::Ruled(standing.on_demand));
                self.attempt("Switching usage", up.usage.record(standing.statistics));
            }
            Err(error) => {
                let message = format!("Reading the standing input: {}", error.message);
                self.asks.log(&message);
            }
        }
    }

    /// For the app, which is told once it is kept or could not be.
    fn take_usage(&self, usage: &Usage) {
        let taken = usage.take();
        let asks = self.asks.clone();
        spawn_local(async move {
            if let Err(error) = taken.await {
                asks.log(&format!("Taking usage: {}", error.message));
            }
            asks.tell(Ask::UsageKept);
        });
    }

    fn close_idle(&self, session: Rc<Session>) {
        let asks = self.asks.clone();
        self.attempt("Closing idle connections", async move {
            let closed = session.call("network.closeIdle", None::<&()>).await;
            asks.tell(Ask::Slept);
            closed.map(drop)
        });
    }

    fn attempt(&self, what: &'static str, work: impl Future<Output = Result<()>> + 'static) {
        let asks = self.asks.clone();
        spawn_local(async move {
            if let Err(error) = work.await {
                asks.log(&format!("{what}: {}", error.message));
            }
        });
    }

    async fn within(&self, limit: Duration, work: impl Future<Output = Result<()>>) {
        let failed = match timeout(limit, work).await {
            Ok(Ok(())) => return,
            Ok(Err(error)) => error.message,
            Err(_) => format!("No answer in {} ms", limit.as_millis()),
        };
        self.asks.log(&format!("Ending the run: {failed}"));
    }
}

fn inspect(state: &RawValue) -> Result<()> {
    let state = serde_json::from_str::<EngineState>(state.get());
    let faults = state.ok().and_then(|state| state.faults);
    match faults
        .into_iter()
        .flatten()
        .find(|fault| fault.service == "tun")
    {
        Some(fault) => Err(RunError::new("tun", fault.message)),
        None => Ok(()),
    }
}

fn core_ended() -> RunError {
    RunError::new("core", "The Core ended the session")
}

/// What the app shows the Core to be served: 128 bits, in lowercase hex.
fn token() -> Result<String> {
    let mut bytes = [0u8; 16];
    File::open(Path::new("/dev/urandom"))?.read_exact(&mut bytes)?;
    Ok(bytes.iter().map(|byte| format!("{byte:02x}")).collect())
}

pub(crate) fn now() -> u64 {
    let since = SystemTime::now().duration_since(UNIX_EPOCH);
    since.map_or(0, |since| since.as_millis() as u64)
}

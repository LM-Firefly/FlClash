use std::collections::BTreeMap;
use std::future::Future;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex, OnceLock, Weak};
use std::time::{SystemTime, UNIX_EPOCH};
use std::{fs, io};

use concord_common::sync::lock;
use concord_message::{
    decode, encode, Call, Incoming, MessageChannel, MessageReader, MessageWriter, Reply, SendError,
    Server, Service, StreamReply,
};
use concord_proto::types::{HelloParams, Limits, WatchOptions};
use concord_proto::{ApiError, ErrorData, Exec};
use door::Launch;
use futures_util::future::{ready, BoxFuture, FutureExt};
use rusqlite::Connection;
use serde::Serialize;
use serde_json::json;
use serde_json::value::RawValue;
use tokio::sync::mpsc::{channel, unbounded_channel, Sender};
use tokio::sync::watch;

use crate::database::{self, read_only};
use crate::engine::control::{self, Engine, Starts};
use crate::engine::default_network::NETWORK;
use crate::engine::feed::{ASKED, STREAMS};
use crate::engine::ground;
use crate::engine::probes;
use crate::engine::records::Records;
use crate::engine::running::{AUTOSTART, HOTKEYS};
use crate::engine::sources::Sources;
use crate::engine::tailnet::default_hostname;
use crate::exit::Exit;
use crate::files;
#[cfg(any(test, extension))]
use crate::handed::HANDED;
use crate::icon_cache::Icons;
#[cfg(any(test, queried))]
use crate::mcp::FAULT;
use crate::methods::{self, Method};
use crate::net::Net;
use crate::passwords::Passwords;
use crate::recipe::{HostFacts, HostKind};
use crate::relay::{Client, CorePort, Relay, EITHER, FIRST_STATE_SUB};
use crate::run::replay::Record;
use crate::run::status::Applied;
use crate::settings::store::{self, SettingsStore, DAMAGED};
use crate::state::{answer, Shown, State};
use crate::topics::Topics;
use crate::usage::Usage;
use crate::worker::{closed, Worker};
use crate::{Device, Home};

const PROTOCOL: u32 = 1;
const HELLO: &str = "host.hello";
const WATCH: &str = "state.watch";
const ERASE: &str = "state.erase";
const RESET: &str = "settings.reset";
const PASSWORD: &str = "run.password";
/// Apps of any two versions may meet, so its form is not to change.
const QUIT: &str = "host.quit";

/// Each start of the app says it once, so whoever did is there to be asked for a password.
const BEGIN: &str = "run.begin";
const START: &str = "run.start";
const PROBES: [&str; 3] = [probes::WATCH, probes::REFRESH, probes::RESUMED];

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
enum Phase {
    /// Creating or upgrading the database, which may take a while.
    Opening,
    Ready,
    Failed,
    /// Closed or erased; another host may open the directory.
    Closed,
}

type Log = Arc<dyn Fn(&str) + Send + Sync>;

/// Owns the app's state and answers every client's calls, passing on those for
/// the Core.
pub struct Host {
    /// Tells a client whether the revisions it holds are from this run.
    run: String,
    pub(crate) build: String,
    home: Home,
    records: Arc<Records>,
    log: Log,
    phase: Arc<Mutex<Phase>>,
    topics: Arc<Topics>,
    pub(crate) settings: Shown,
    /// Where the settings are.
    kept: store::Own,
    pub(crate) state: Arc<Worker<State>>,
    pub(crate) reader: Arc<Worker<Connection>>,
    pub(crate) usage: Arc<Worker<Usage>>,
    icons: Arc<Worker<Icons>>,
    relay: Relay,
    passwords: Passwords,
    pub(crate) engine: OnceLock<Arc<Engine>>,
    exit: Arc<Exit>,
    /// Of a process that goes on without the app, and is ended by a call.
    pub(crate) quits: Option<watch::Sender<bool>>,
    launch: OnceLock<Vec<u8>>,
}

impl Host {
    /// Answers at once; calls wait until the database in `home` is open.
    pub fn start(
        home: &Home,
        build: &str,
        store: SettingsStore,
        log: Box<dyn Fn(&str) + Send + Sync>,
        quits: Option<watch::Sender<bool>>,
    ) -> io::Result<(Arc<Self>, CorePort)> {
        let records = Arc::new(Records::default());
        let log: Log = {
            let records = records.clone();
            Arc::new(move |line| {
                records.say(line);
                log(line);
            })
        };
        let phase = Arc::new(Mutex::new(Phase::Opening));
        let topics = Arc::new(Topics::default());
        let settings = Shown::default();
        let kept = store.own.clone();
        let (opened, ready) = mpsc::channel();
        let state = {
            let (home, phase, topics) = (home.clone(), phase.clone(), topics.clone());
            let (shown, log) = (settings.clone(), log.clone());
            let log = Box::new(move |line: &str| log(line));
            Worker::start("state", move || {
                // It fails where there is no such directory yet.
                let _ = files::clear_temp(&home.files);
                // Versions that unpacked a backup beside the database left these.
                for name in ["backup.zip", "restore"] {
                    let _ = files::remove(&home.data.join(name));
                }
                let state = State::open_with(&home, topics, store, log, shown);
                let state = state.map_err(ApiError::from);
                *lock(&phase) = match state {
                    Ok(_) => Phase::Ready,
                    Err(_) => Phase::Failed,
                };
                let _ = opened.send(state.as_ref().err().cloned());
                state
            })?
        };
        let read = home.clone();
        let reader = Worker::start("state-reader", move || match ready.recv() {
            Ok(None) => Ok(read_only(&read)?),
            Ok(Some(error)) => Err(error),
            Err(_) => Err(ApiError::internal("the state's thread ended")),
        })?;
        let usage = Usage::new(home, topics.clone());
        let usage = Worker::start("usage", || Ok(usage))?;
        let icons = Icons::new(home);
        let icons = Worker::start("icons", || Ok(icons))?;
        let started = SystemTime::now().duration_since(UNIX_EPOCH);
        let (relay, core) = Relay::open();
        let host = Host {
            run: format!("{:x}", started.unwrap_or_default().as_nanos()),
            build: build.into(),
            home: home.clone(),
            records,
            log,
            phase,
            passwords: Passwords::new(topics.clone()),
            topics,
            settings,
            kept,
            state: Arc::new(state),
            reader: Arc::new(reader),
            usage: Arc::new(usage),
            icons: Arc::new(icons),
            relay,
            engine: OnceLock::new(),
            exit: Arc::default(),
            quits,
            launch: OnceLock::new(),
        };
        Ok((Arc::new(host), core))
    }

    /// To be called once, before a client is served.
    pub(crate) fn run_with(
        &self,
        device: Device,
        reader: Option<Relay>,
        log: Box<dyn Fn(&str) + Send + Sync>,
        core: impl FnOnce(Arc<Sources>, Arc<Topics>, Arc<ground::Service>) -> Box<dyn Starts>,
    ) {
        let launch = Launch {
            version: self.build.clone(),
            home: self.home.clone(),
            device,
        };
        if self.quits.is_some() {
            let launch = serde_json::to_vec(&launch).expect("a launch has text keys");
            let _ = self.launch.set(launch);
        }
        let device = launch.device;
        let own_app = device.own_app.clone();
        #[cfg(any(test, extension))]
        let has_extension = HostKind::of(&device.os) == HostKind::Tunnel;
        #[cfg(any(test, extension))]
        let shared = device.kept_usage.as_ref().filter(|_| has_extension);
        #[cfg(any(test, extension))]
        let shared = shared.and_then(|kept| Some(kept.parent()?.to_owned()));
        drop(self.usage.run(move |usage| {
            usage.own_app = Some(device.own_app);
            usage.kept = device.kept_usage;
            Ok(())
        }));
        let is_desktop = HostKind::of(&device.os) == HostKind::Desktop;
        let starts_itself = !device.developer_build && !device.debug;
        let sources = Arc::new_cyclic(|sources: &Weak<Sources>| Sources {
            state: self.state.clone(),
            usage: self.usage.clone(),
            icons: self.icons.clone(),
            settings: self.settings.clone(),
            host: HostFacts {
                home: self.home.files.clone(),
                os: device.os,
                developer_build: device.developer_build,
                user_agent: device.user_agent,
                hostname: default_hostname(&device.device_names),
                language: device.language.replace('_', "-"),
                system_version: device.system_version,
                build: self.build.clone(),
                writes: Default::default(),
            },
            net: Net::new(Arc::new(sources.clone()), device.roots.into_bytes().into()),
            sdk_int: device.sdk_int,
            starts_itself,
            own_app,
            relay: self.relay.clone(),
            reader,
            alone: Mutex::default(),
            record: (!is_desktop).then(|| Record::new(self.home.data.join("replayed"))),
            status: OnceLock::new(),
            last: Default::default(),
            bypasses: Default::default(),
            changes: Default::default(),
            provided: Default::default(),
            language: Default::default(),
            records: self.records.clone(),
            #[cfg(any(test, extension))]
            shared,
            log,
        });
        let updates = device.updates;
        let updates = updates.unwrap_or_else(|| self.home.cache.join("update"));
        self.passwords.publish(None);
        let first = [
            AUTOSTART.showing(&None),
            HOTKEYS.showing(&BTreeMap::new()),
            NETWORK.showing(&None),
            #[cfg(any(test, queried))]
            FAULT.showing(&None),
            #[cfg(any(test, extension))]
            HANDED.showing(&None),
        ];
        self.topics.publish(first.into());
        let engine = Engine::start(sources, self.topics.clone(), updates, core);
        let _ = self.engine.set(engine);
    }

    /// The parameters of `core.hello`.
    pub(crate) fn core_hello(&self, debug: bool) -> String {
        let capabilities = if debug { &["debug"][..] } else { &[] };
        let hello = json!({
            "protocol": {"min": 1, "max": 1},
            "client": {"name": "flclash", "version": self.build},
            "capabilities": capabilities,
        });
        hello.to_string()
    }

    /// Serves one client until its connection ends.
    pub async fn serve<C: MessageChannel>(self: &Arc<Self>, connection: C) {
        let (reader, mut writer) = connection.split();
        let (replies, mut own) = channel(1);
        let (outbox, mut relayed) = unbounded_channel();
        let client = self.relay.client(outbox.clone());
        let number = client.number();
        let beside = self.engine.get().and_then(|engine| engine.reader());
        let tools = beside.map(|reader| reader.client(outbox).for_tools());
        let clients = tools.into_iter().chain([client]).collect();
        let writing = async {
            loop {
                let message = tokio::select! {
                    Some(message) = own.recv() => message,
                    Some(message) = relayed.recv() => message,
                    else => return,
                };
                if let Err(SendError::Broken(_)) = writer.send(message).await {
                    return;
                }
            }
        };
        let server = Server::new(Arc::new(Connected {
            host: self.clone(),
            client: number,
            is_app: AtomicBool::new(false),
        }));
        tokio::select! {
            () = writing => {}
            () = server.serve(Own { reader: Unrelayed { reader, clients }, replies }) => {}
        }
    }

    /// Keeps the line too, for a client to show later.
    pub fn logger(&self) -> impl Fn(&str) + Clone + Send + Sync + 'static {
        let log = self.log.clone();
        move |line| log(line)
    }

    pub fn passwords(&self) -> Passwords {
        self.passwords.clone()
    }

    /// Held by whoever has the system do what the topics `ground` and `system_work`
    /// ask for; none if it runs no Core.
    pub fn follow_requests(&self) -> Option<watch::Receiver<()>> {
        Some(self.engine.get()?.service.followed.subscribe())
    }

    /// False from when it is asked to close, before it no longer is open.
    pub fn runs_core(&self) -> bool {
        let engine = self.engine.get();
        engine.is_some_and(|engine| engine.while_open().is_ok())
    }

    pub fn is_open(&self) -> bool {
        matches!(self.phase(), Phase::Opening | Phase::Ready)
    }

    fn phase(&self) -> Phase {
        match self.state.is_broken() || self.reader.is_broken() {
            true => Phase::Failed,
            false => *lock(&self.phase),
        }
    }

    /// Ends the Core, then the database once the commands already given are done.
    /// An erase closes it too.
    pub fn close(&self) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        match self.phase() {
            Phase::Closed => ready(Ok(())).boxed(),
            _ => self.close_then(false, || Ok(())),
        }
    }

    /// Blocks until the app may end: `released` is done, or late. Not for the
    /// host's own thread, which may be what does not go on.
    pub fn exit(&self) {
        if self.exit.begins(self.outlives_app()) {
            let (exit, step) = (self.exit.clone(), self.exit_step());
            match self.engine.get() {
                Some(engine) => engine.leave(move || {
                    step("the system proxy is cleared");
                    exit.proxy_cleared();
                }),
                None => exit.proxy_cleared(),
            }
        }
        if let (false, Some(engine)) = (self.exit.wait(), self.engine.get()) {
            engine.log("the system proxy was not cleared in time to exit");
        }
        self.exit_step()("the app may end");
    }

    /// Logs how far into an exit, if there is one, a part of it was done.
    fn exit_step(&self) -> impl Fn(&str) + Clone + Send + 'static {
        let (exit, engine) = (self.exit.clone(), self.engine.get().cloned());
        move |done| {
            if let (Some(spent), Some(engine)) = (exit.spent(), &engine) {
                engine.log(&format!("exit: {done} after {} ms", spent.as_millis()));
            }
        }
    }

    pub fn released(&self) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        let step = self.exit_step();
        step("the app has let go");
        let stays = self.engine.get().filter(|engine| engine.outlives_app());
        let closing = match stays {
            Some(engine) => {
                engine.app_left();
                ready(Ok(())).left_future()
            }
            None => {
                let closing = self.close();
                let closing = async move {
                    let closed = closing.await;
                    step("the state is closed");
                    closed
                };
                closing.right_future()
            }
        };
        let exit = self.exit.clone();
        async move {
            let closed = closing.await;
            exit.closed();
            closed
        }
    }

    #[cfg(desktop)]
    pub(crate) fn resume(&self, was_running: bool) {
        if let Some(engine) = self.engine.get() {
            engine.resumes.store(was_running, Ordering::Relaxed);
        }
    }

    /// Written in the state's turn, so that an erase leaves none.
    fn keep_launch(&self) {
        let Some(launch) = self.launch.get().cloned() else {
            return;
        };
        let (path, log) = (self.home.data.join(Launch::FILE), self.log.clone());
        drop(self.state.run(move |_| {
            if fs::read(&path).is_ok_and(|held| held == launch) {
                return Ok(());
            }
            files::write_private(&path, &launch)
                .inspect_err(|error| log(&format!("{}: {error}", Launch::FILE)))
                .map_err(ApiError::from)
        }));
    }

    #[cfg(desktop)]
    pub(crate) fn client_came(&self) {
        if let Some(engine) = self.engine.get() {
            engine.app_came.notify_one();
        }
    }

    /// Some pages have what was changed applied only as they are left.
    fn app_left(&self) {
        // None in the app's own process, as on a phone.
        if self.quits.as_ref().is_none_or(|quits| *quits.borrow()) {
            return;
        }
        let engine = self.engine.get();
        let engine = engine.filter(|engine| engine.app.borrow().open == 0);
        let Some(Ok(core)) = engine.map(|engine| engine.while_open()) else {
            return;
        };
        if core.run().shown().status().applied != Applied::Nothing {
            core.run().apply_later(false);
        }
    }

    fn quit(&self) -> Result<Vec<u8>, ApiError> {
        let running = self.engine.get().is_some_and(|engine| engine.is_running());
        if let Some(quits) = &self.quits {
            quits.send_replace(true);
        }
        let answered = encode(&json!({"running": running}))?;
        Ok(answer(self.topics.rev(), &answered))
    }

    fn outlives_app(&self) -> bool {
        let engine = self.engine.get();
        engine.is_some_and(|engine| engine.outlives_app())
    }

    pub(crate) fn erase(
        self: &Arc<Self>,
    ) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        let (home, kept, log) = (self.home.clone(), self.kept.clone(), self.log.clone());
        let erase = move || Ok(database::erase(&home, &kept, &*log)?);
        let Some(engine) = self.engine.get() else {
            return self.close_then(true, erase);
        };
        let (host, proxy_cleared) = (self.clone(), engine.end_proxy());
        let writes = engine.writes();
        let erased = async move {
            proxy_cleared.await;
            writes.end();
            host.close_then(true, erase).await
        };
        erased.boxed()
    }

    /// Only for settings too damaged to start with.
    pub(crate) fn reset_settings(
        &self,
    ) -> impl Future<Output = Result<(), ApiError>> + Send + 'static {
        let kept = self.kept.clone();
        self.state.queue(move |state| {
            let target = match state.as_ref().map_err(|error| &error.data) {
                Err(ErrorData::Unavailable { target }) => target.as_deref(),
                _ => None,
            };
            if target != Some(DAMAGED) {
                let message = "the settings are not damaged";
                return Err(ApiError::rejected_because("not_damaged", message));
            }
            Ok(kept.clear()?)
        })
    }

    fn close_then<R: Send + 'static>(
        &self,
        erases: bool,
        job: impl FnOnce() -> Result<R, ApiError> + Send + 'static,
    ) -> BoxFuture<'static, Result<R, ApiError>> {
        let (state, reader, phase) = (self.state.clone(), self.reader.clone(), self.phase.clone());
        let (usage, icons) = (self.usage.clone(), self.icons.clone());
        let close = move || {
            let (reading, read) = mpsc::channel::<()>();
            let (using, showing) = (reading.clone(), reading.clone());
            // Dropped unrun by a reader that broke, which has closed already.
            drop(reader.close(move || {
                drop(reading);
                Ok(())
            }));
            drop(usage.close(move || {
                drop(using);
                Ok(())
            }));
            drop(icons.close(move || {
                drop(showing);
                Ok(())
            }));
            state.close(move || {
                let _ = read.recv();
                if *lock(&phase) == Phase::Closed {
                    return Err(closed());
                }
                let done = job();
                *lock(&phase) = match done {
                    Ok(_) => Phase::Closed,
                    Err(_) => Phase::Failed,
                };
                done
            })
        };
        let Some(engine) = self.engine.get() else {
            return close().boxed();
        };
        let (ended, engine) = (engine.close(self.exit_step()), engine.clone());
        let closed = async move {
            match ended.await {
                Err(error) if erases => return Err(error),
                _ if erases => engine.ended().await,
                _ => {}
            }
            close().await
        };
        closed.boxed()
    }
}

#[derive(Serialize)]
struct Hello<'a> {
    protocol: u32,
    run: &'a str,
    build: &'a str,
    /// Whom the topic `password` names.
    client: u64,
    phase: Phase,
    limits: Limits,
    #[serde(skip_serializing_if = "<[_]>::is_empty")]
    abilities: &'a [&'a str],
}

struct Connected {
    host: Arc<Host>,
    client: u64,
    /// It asked for what only an app can do. Any other client changes no page.
    is_app: AtomicBool,
}

impl Drop for Connected {
    fn drop(&mut self) {
        self.host.passwords.left(self.client);
        if let Some(engine) = self.host.engine.get() {
            engine.probes.left(self.client);
        }
        if *self.is_app.get_mut() {
            self.host.app_left();
        }
    }
}

impl Service for Connected {
    type Hello = ();
    const HELLO: &'static str = HELLO;
    const FIRST_SUB: u64 = FIRST_STATE_SUB;

    fn route(&self, name: &str, (): &()) -> Result<Exec, ApiError> {
        let is_run = [&STREAMS[..], &EITHER, &PROBES].concat().contains(&name);
        let is_run = is_run || control::find(name).is_some();
        let runs = self.host.engine.get().is_some() && is_run;
        let own = [WATCH, ERASE, RESET, PASSWORD].contains(&name);
        let quits = name == QUIT && self.host.quits.is_some();
        if runs || own || quits || methods::find(name).is_some() {
            return Ok(Exec::Concurrent);
        }
        Err(ApiError::unsupported_method(name))
    }

    fn hello(&self, params: Option<&RawValue>, limits: Limits) -> Result<((), Vec<u8>), ApiError> {
        let HelloParams { protocol, .. } = decode(params)?;
        if !(protocol.min..=protocol.max).contains(&PROTOCOL) {
            let message = format!("this host speaks protocol {PROTOCOL}");
            return Err(ApiError::unsupported_capability("protocol", message));
        }
        let host = &self.host;
        let hello = Hello {
            protocol: PROTOCOL,
            run: &host.run,
            build: &host.build,
            client: self.client,
            phase: host.phase(),
            limits,
            abilities: host.engine.get().map_or(&[], |engine| engine.abilities()),
        };
        Ok(((), encode(&hello)?))
    }

    /// Queues before it returns, so the calls of a connection run in the order
    /// they were read. Only an erase waits first, for the system's proxy.
    fn call(&self, name: &str, params: Option<Box<RawValue>>, _: usize) -> Call {
        let host = &self.host;
        if name == WATCH {
            let topics = host.topics.clone();
            let opened = host.state.run(|_| Ok(()));
            return Box::pin(async move {
                let mut options: WatchOptions = decode(params.as_deref())?;
                options.max_batch_ms.get_or_insert(0);
                opened.await?;
                let (snapshot, events) = topics.watch();
                Ok(Reply::Stream(StreamReply {
                    options,
                    snapshot: Some(snapshot),
                    events,
                    due: Arc::default(),
                }))
            });
        }
        if name == ASKED {
            self.is_app.store(true, Ordering::Relaxed);
        }
        if STREAMS.contains(&name) {
            let opened = host.engine.get().map(|engine| engine.open(name));
            return Box::pin(async move {
                let options = decode(params.as_deref())?;
                let (snapshot, events) = opened.ok_or_else(closed)??;
                Ok(Reply::Stream(StreamReply {
                    options,
                    snapshot,
                    events,
                    due: Arc::default(),
                }))
            });
        }
        if let Some(name) = EITHER.into_iter().find(|either| *either == name) {
            let engine = host.engine.get().cloned();
            return Box::pin(async move {
                let engine = engine.ok_or_else(closed)?;
                engine.list(name, params.as_deref()).await
            });
        }
        if [ERASE, RESET, PASSWORD].contains(&name) {
            let topics = host.topics.clone();
            let done = match name {
                ERASE => host.erase().boxed(),
                RESET => host.reset_settings().boxed(),
                _ => {
                    let given = decode(params.as_deref());
                    let given = given.and_then(|given| host.passwords.answer(self.client, given));
                    ready(given).boxed()
                }
            };
            return Box::pin(async move {
                done.await?;
                Ok(Reply::Unary(answer(topics.rev(), b"null")))
            });
        }
        if PROBES.contains(&name) {
            let told = host.engine.get().ok_or_else(closed);
            let told =
                told.and_then(|engine| engine.probes.call(self.client, name, params.as_deref()));
            let rev = host.topics.rev();
            return ready(told.map(|()| Reply::Unary(answer(rev, b"null")))).boxed();
        }
        if name == QUIT {
            return ready(host.quit().map(Reply::Unary)).boxed();
        }
        match name {
            BEGIN => {
                host.passwords.set_going_by(self.client);
                host.keep_launch();
            }
            START => host.passwords.set_going_unless_begun(self.client),
            _ => {}
        }
        let engine = host.engine.get();
        let done = match (engine.zip(control::find(name)), methods::find(name)) {
            (Some((engine, command)), _) => command(engine, params),
            (None, Some(Method::Command(run))) => match engine {
                Some(engine) => engine.command(run, params),
                None => host
                    .state
                    .run(move |state| state.run(|state| run(state, params.as_deref())))
                    .boxed(),
            },
            (None, Some(Method::Query(run))) => host
                .reader
                .run(move |conn| run(conn, params.as_deref()))
                .boxed(),
            (None, Some(Method::Usage(run))) => host
                .usage
                .run(move |usage| run(usage, params.as_deref()))
                .boxed(),
            (None, None) => ready(Err(ApiError::unsupported_method(name))).boxed(),
        };
        Box::pin(async { done.await.map(Reply::Unary) })
    }
}

/// The part of a client's connection the state answers itself.
struct Own<R> {
    reader: Unrelayed<R>,
    replies: Sender<Vec<u8>>,
}

struct Unrelayed<R> {
    reader: R,
    clients: Vec<Client>,
}

struct Replies(Sender<Vec<u8>>);

impl<R: MessageReader> MessageChannel for Own<R> {
    type Reader = Unrelayed<R>;
    type Writer = Replies;

    fn split(self) -> (Unrelayed<R>, Replies) {
        (self.reader, Replies(self.replies))
    }
}

impl<R: MessageReader> MessageReader for Unrelayed<R> {
    async fn recv(&mut self) -> io::Result<Option<Incoming>> {
        loop {
            match self.reader.recv().await? {
                Some(Incoming::Message(frame)) => {
                    let mut clients = self.clients.iter();
                    if let Some(frame) = clients.try_fold(frame, |frame, client| client.take(frame))
                    {
                        return Ok(Some(Incoming::Message(frame)));
                    }
                }
                other => return Ok(other),
            }
        }
    }
}

impl MessageWriter for Replies {
    async fn send(&mut self, message: Vec<u8>) -> Result<(), SendError> {
        let sent = self.0.send(message).await;
        sent.map_err(|_| SendError::Broken(io::ErrorKind::BrokenPipe.into()))
    }
}

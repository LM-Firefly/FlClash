//! The hosts this process runs, one for each directory.

use std::collections::HashMap;
use std::fmt::Display;
use std::future::Future;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock, PoisonError};

use flutter_rust_bridge::for_generated::SseCodec;
use host::{pipe, CoreHere, Device, Former, Home, Host, Own, Sender, SettingsStore};
use once_cell::sync::OnceCell;
use tokio::runtime::{Builder, Handle};
use tokio::sync::mpsc::{unbounded_channel, UnboundedReceiver};
use tokio::sync::{watch, Mutex as Turn};

use crate::embedded::Library;
use crate::frb_generated::StreamSink;

pub(crate) static LOG: Mutex<Option<StreamSink<String, SseCodec>>> = Mutex::new(None);

pub(crate) fn log(line: &str) {
    if let Some(sink) = &*lock(&LOG) {
        let _ = sink.add(line.to_owned());
    }
}

pub(crate) struct Running {
    pub(crate) host: Arc<Host>,
    pub(crate) core: Option<Arc<Shared>>,
}

pub(crate) struct Shared {
    turn: Turn<CoreHere>,
    is_attached: watch::Sender<bool>,
    log: Box<dyn Fn(&str) + Send + Sync>,
}

pub(crate) struct Link {
    pub running: Arc<Running>,
    pub sender: Sender,
    pub frames: UnboundedReceiver<Vec<u8>>,
}

/// To the host this process already runs there, if any. `former` is what the app
/// kept of the settings itself, in JSON, or nothing where that cannot be read.
pub(crate) fn open(
    home: Home,
    build: &str,
    former: Option<&str>,
    core: Option<Device>,
) -> Result<Link, String> {
    let former = former.map(serde_json::from_str).transpose();
    let former = former.map_err(|error| error.to_string())?;
    let store = SettingsStore {
        own: Own::File(home.data.join("shared_preferences.json")),
        former: former.map_or(Former::Unreadable, Former::Read),
    };
    let runtime = runtime().map_err(|error| error.to_string())?;
    let _entered = runtime.enter();
    let running = running(home, build, store, core).map_err(|error| error.to_string())?;
    let host = running.host.clone();
    let (deliver, frames) = unbounded_channel();
    let (sender, connection) = pipe(move |frame| deliver.send(frame).is_ok());
    runtime.spawn(async move { host.serve(connection).await });
    Ok(Link {
        running,
        sender,
        frames,
    })
}

#[cfg(target_os = "android")]
impl Running {
    /// Until the host is closed or no Core can be reached, one session after another.
    pub(crate) fn serve_core(
        &self,
        library: Library,
        attached: impl Fn() + Send + Sync + 'static,
    ) -> Result<impl Future<Output = ()> + Send + 'static, String> {
        let core = self.core.clone().ok_or("the host runs no Core")?;
        let host = self.host.clone();
        Ok(async move {
            while host.runs_core() {
                if core.serve(library, &attached).await.is_err() {
                    return;
                }
            }
        })
    }
}

impl Shared {
    /// Done once the session has ended, whoever it was of. Fails where there was none.
    pub(crate) async fn serve(&self, library: Library, attached: impl Fn()) -> Result<(), String> {
        let mut is_attached = self.is_attached.subscribe();
        let turn = tokio::select! {
            biased;
            turn = self.turn.lock() => Some(turn),
            true = async { is_attached.wait_for(|is| *is).await.is_ok() } => None,
        };
        let Some(mut turn) = turn else {
            attached();
            drop(self.turn.lock().await);
            return Ok(());
        };
        let session = library.connect().ok_or("no Core runs in this process")?;
        let tell = || {
            self.is_attached.send_replace(true);
            attached();
        };
        let served = turn.serve(session, tell).await;
        let was_attached = self.is_attached.send_replace(false);
        served.map_err(|error| error.to_string()).or_else(|error| {
            (self.log)(&error);
            was_attached.then_some(()).ok_or(error)
        })
    }
}

/// On the host's own thread, for the caller's may not wait on it.
pub(crate) fn end(
    ending: impl Future<Output = Result<(), impl Display + Send + 'static>> + Send + 'static,
) -> Result<(), String> {
    let (done, ended) = std::sync::mpsc::channel();
    let runtime = runtime().map_err(|error| error.to_string())?;
    runtime.spawn(async move { done.send(ending.await) });
    let ended = ended.recv().map_err(|error| error.to_string())?;
    ended.map_err(|error| error.to_string())
}

fn running(
    home: Home,
    build: &str,
    store: SettingsStore,
    core: Option<Device>,
) -> std::io::Result<Arc<Running>> {
    static HOSTS: OnceLock<Mutex<HashMap<PathBuf, Arc<Running>>>> = OnceLock::new();
    let mut hosts = lock(HOSTS.get_or_init(Mutex::default));
    if let Some(running) = hosts.get(&home.data) {
        if running.host.is_open() {
            return Ok(running.clone());
        }
        // It may still be asked to erase, which must not reach the next one's files.
        let _ = end(running.host.close());
    }
    let (host, port) = Host::start(&home, build, store, Box::new(log), None)?;
    let core = core.map(|device| {
        let core = host.serve_core(device, port, host.logger());
        Arc::new(Shared {
            turn: Turn::new(core),
            is_attached: watch::Sender::new(false),
            log: Box::new(host.logger()),
        })
    });
    let running = Arc::new(Running { host, core });
    hosts.insert(home.data, running.clone());
    Ok(running)
}

pub(crate) fn runtime() -> std::io::Result<&'static Handle> {
    static RUNTIME: OnceCell<Handle> = OnceCell::new();
    RUNTIME.get_or_try_init(|| {
        let runtime = Builder::new_current_thread().enable_all().build()?;
        let handle = runtime.handle().clone();
        std::thread::Builder::new()
            .name("host".into())
            .spawn(move || runtime.block_on(std::future::pending::<()>()))?;
        Ok(handle)
    })
}

pub(crate) fn lock<T>(mutex: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use flutter_rust_bridge::for_generated::SseCodec;
use flutter_rust_bridge::{frb, DartFnFuture};
use host::{Device, Home, Sender};
use tokio::sync::mpsc::UnboundedReceiver;
use tokio::sync::oneshot;

use crate::embedded::Library;
use crate::frb_generated::StreamSink;
use crate::running::{self, end, lock, runtime, Running};

#[frb(sync)]
pub fn host_log(sink: StreamSink<String, SseCodec>) {
    *lock(&running::LOG) = Some(sink);
}

pub struct CoreDevice {
    pub os: String,
    pub developer_build: bool,
    pub debug: bool,
    pub user_agent: String,
    pub device_names: Vec<String>,
    pub language: String,
    pub system_version: String,
    pub sdk_int: Option<u32>,
    /// The name the app's own connections have in what was used.
    pub own_app: String,
    /// The directory a Core this host does not start leaves what it counted in.
    pub kept_usage: Option<String>,
    /// The directory of the app's updates, where only the system says which it can write to.
    pub updates: Option<String>,
    /// The certificates the app brings along, in PEM.
    pub roots: String,
}

/// Addresses of `concord_open_callback`, `concord_send` and `concord_close`.
#[repr(C)]
pub struct CoreFunctions {
    pub open: i64,
    pub send: i64,
    pub close: i64,
}

pub enum HostFault {
    InUse,
    NotWritable,
    NotCopied,
    NotItsApp,
}

pub struct HostFailure {
    pub fault: Option<HostFault>,
    pub reason: String,
}

impl From<std::io::Error> for HostFailure {
    fn from(error: std::io::Error) -> Self {
        HostFailure {
            fault: None,
            reason: error.to_string(),
        }
    }
}

#[cfg(desktop)]
impl From<host::resident::Refusal> for HostFailure {
    fn from(refusal: host::resident::Refusal) -> Self {
        use host::resident::Fault;

        let fault = refusal.fault.map(|fault| match fault {
            Fault::InUse => HostFault::InUse,
            Fault::NotWritable => HostFault::NotWritable,
            Fault::NotCopied => HostFault::NotCopied,
            Fault::NotItsApp => HostFault::NotItsApp,
        });
        let reason = refusal.reason;
        Self { fault, reason }
    }
}

/// The system's proxy, as a host that was ended left it.
pub fn clear_left_proxy() {
    #[cfg(windows)]
    host::desktop::proxy::clear_stale();
    #[cfg(all(desktop, not(windows)))]
    host::desktop::proxy::clear_left();
}

#[derive(Clone)]
pub struct HostDirectories {
    pub data: String,
    pub cache: String,
}

#[frb(opaque)]
pub struct HostLink {
    running: Option<Arc<Running>>,
    sender: Sender,
    frames: Mutex<Option<UnboundedReceiver<Vec<u8>>>>,
    portable: Option<HostDirectories>,
    /// Whether that process quit.
    ended: Mutex<Option<oneshot::Receiver<bool>>>,
}

impl HostLink {
    /// Answers with the host this process already runs there, if any.
    /// `former` is what the app kept of the settings itself, in JSON, or nothing
    /// where that cannot be read.
    #[frb(sync)]
    pub fn open(
        data: String,
        files: String,
        cache: String,
        build: String,
        former: Option<String>,
        core: Option<CoreDevice>,
    ) -> Result<HostLink, String> {
        let home = Home {
            data: data.into(),
            files: files.into(),
            cache: cache.into(),
        };
        let running::Link {
            running,
            sender,
            frames,
        } = running::open(home, &build, former.as_deref(), core.map(Device::from))?;
        Ok(HostLink {
            running: Some(running),
            sender,
            frames: Mutex::new(Some(frames)),
            portable: None,
            ended: Mutex::default(),
        })
    }

    /// To the host in a process of its own. On Windows it names the directories,
    /// for asking the system makes them. `copies` tells of a copy that takes minutes.
    pub async fn connect(
        system: Option<HostDirectories>,
        version: String,
        app: String,
        programs: String,
        core: Option<CoreDevice>,
        copies: impl Fn() -> DartFnFuture<()> + Send + 'static,
    ) -> Result<HostLink, HostFailure> {
        #[cfg(not(desktop))]
        {
            let _ = (system, version, app, programs, core, copies);
            Err(std::io::Error::from(std::io::ErrorKind::Unsupported).into())
        }
        #[cfg(desktop)]
        {
            use host::pipe;
            use host::resident::{system_home, Given};
            use tokio::sync::mpsc::unbounded_channel;

            let given = system.map(|system| Home {
                data: system.data.clone().into(),
                files: system.data.into(),
                cache: system.cache.into(),
            });
            let home = given.or_else(system_home);
            let home = home.ok_or(std::io::Error::from(std::io::ErrorKind::NotFound))?;
            let device = core.map(Device::from);
            let given = Given::new(home, version, app.into(), programs.into(), device);
            let runtime = runtime()?;
            let copies = move || drop(runtime.spawn(copies()));
            let link = runtime.spawn(given.connect(copies)).await;
            let link = link.map_err(std::io::Error::from)??;
            let portable = link.portable().map(|portable| HostDirectories {
                data: portable.data.display().to_string(),
                cache: portable.cache.display().to_string(),
            });
            let (deliver, frames) = unbounded_channel();
            let (sender, connection) = pipe(move |frame| deliver.send(frame).is_ok());
            let (ends, ended) = oneshot::channel();
            runtime.spawn(async move { ends.send(link.carry(connection).await) });
            Ok(HostLink {
                running: None,
                sender,
                frames: Mutex::new(Some(frames)),
                portable,
                ended: Mutex::new(Some(ended)),
            })
        }
    }

    #[frb(sync)]
    pub fn portable(&self) -> Option<HostDirectories> {
        self.portable.clone()
    }

    /// Whether the host of `connect` quit, or was ended. Told once.
    pub async fn quit(&self) -> bool {
        let ended = lock(&self.ended).take();
        match ended {
            Some(ended) => ended.await.unwrap_or(false),
            None => std::future::pending().await,
        }
    }

    /// Only the first call is given any.
    #[frb(sync)]
    pub fn frames(&self, sink: StreamSink<Vec<u8>, SseCodec>) {
        let taken = lock(&self.frames).take();
        let (Some(mut frames), Ok(runtime)) = (taken, runtime()) else {
            return;
        };
        runtime.spawn(async move {
            while let Some(frame) = frames.recv().await {
                if sink.add(frame).is_err() {
                    return;
                }
            }
        });
    }

    /// False once the connection has ended.
    #[frb(sync)]
    pub fn send(&self, frame: Vec<u8>) -> bool {
        self.sender.send(frame)
    }

    /// `attached` is told once, and closes with the session.
    #[frb(sync)]
    pub fn attach_core(&self, functions: CoreFunctions, attached: StreamSink<(), SseCodec>) {
        let core = self
            .running
            .as_ref()
            .and_then(|running| running.core.clone());
        // SAFETY: the app looks them up by name in a library it never closes.
        let library = unsafe { Library::of(&functions) };
        let (Some(core), Some(library), Ok(runtime)) = (core, library, runtime()) else {
            let why = "the host has no use for a Core in this process";
            let _ = attached.add_error(why.to_owned());
            return;
        };
        runtime.spawn(async move {
            let tell = || drop(attached.add(()));
            if let Err(error) = core.serve(library, tell).await {
                let _ = attached.add_error(error);
            }
        });
    }

    /// Not on the bridge's own threads: a computer with one processor has one,
    /// which `released` needs.
    pub async fn exit(&self) -> Result<(), String> {
        let Some(running) = &self.running else {
            return Ok(());
        };
        let host = running.host.clone();
        let exit = tokio::task::spawn_blocking(move || host.exit());
        exit.await.map_err(|error| error.to_string())
    }

    pub fn released(&self) -> Result<(), String> {
        let released = |running: &Arc<Running>| end(running.host.released());
        self.running.as_ref().map_or(Ok(()), released)
    }
}

impl From<CoreDevice> for Device {
    fn from(core: CoreDevice) -> Self {
        Device {
            os: core.os,
            developer_build: core.developer_build,
            debug: core.debug,
            user_agent: core.user_agent,
            device_names: core.device_names,
            language: core.language,
            system_version: core.system_version,
            sdk_int: core.sdk_int,
            own_app: core.own_app,
            kept_usage: core.kept_usage.map(PathBuf::from),
            updates: core.updates.map(PathBuf::from),
            roots: core.roots,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_directory_has_one_host_until_it_is_erased() {
        let home = std::env::temp_dir().join(format!("native-host-{}", std::process::id()));
        std::fs::create_dir_all(&home).unwrap();
        let place = home.to_string_lossy().into_owned();
        let core = || CoreDevice {
            os: "ios".into(),
            developer_build: true,
            debug: false,
            user_agent: String::new(),
            device_names: Vec::new(),
            language: String::new(),
            system_version: String::new(),
            sdk_int: None,
            own_app: String::new(),
            kept_usage: None,
            updates: None,
            roots: String::new(),
        };
        let open = || {
            let former = Some("{}".into());
            HostLink::open(
                place.clone(),
                place.clone(),
                place.clone(),
                "1".into(),
                former,
                Some(core()),
            )
        };
        let (first, second) = (open().unwrap(), open().unwrap());
        let running = |link: &HostLink| link.running.clone().unwrap();
        assert!(Arc::ptr_eq(&running(&first), &running(&second)));
        assert!(running(&first).core.is_some());

        first.released().unwrap();
        let next = open().unwrap();
        assert!(!Arc::ptr_eq(&running(&first), &running(&next)));
        next.released().unwrap();
        std::fs::remove_dir_all(home).unwrap();
    }
}

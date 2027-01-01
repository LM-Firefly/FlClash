//! The host in a process of its own, which goes on without the app.

#[cfg(target_os = "macos")]
mod legacy_dns;
mod lock;

use std::io::{self, Write};
use std::path::Path;
use std::sync::mpsc::{channel, RecvTimeoutError};
use std::sync::Arc;
use std::time::Duration;

use concord_ipc::{respond, FramedChannel, Token};
use interprocess::local_socket::tokio::{prelude::*, Listener, Stream};
use tokio::io::AsyncReadExt;
use tokio::sync::watch;
use tokio::task::{spawn_blocking, JoinSet};
use tokio::time::{sleep, timeout};

#[cfg(target_os = "macos")]
use door::resident::Bundle;
use door::resident::{ask_to_quit, own, own_programs, Door, ENDS_WITHIN};
pub use door::resident::{
    data_directory, make_way, portable, system_home, Directories, Fault, Given, Link, Refusal,
};

use crate::desktop::portable::{self, Portable, FOLDER, LOCK};
use crate::desktop::{address, places, token, System};
use crate::exit::PROXY_WITHIN;
use crate::{access, files, Home, Host, Own};
use lock::Lock;

const SAYS_SO_EVERY: Duration = Duration::from_millis(500);
const EACH_WITHIN: Duration = Duration::from_secs(3);
const CHECKED_EVERY: Duration = Duration::from_millis(5);
/// All else is waited for while the proxy is cleared.
const _: () = assert!(ENDS_WITHIN.as_secs() == PROXY_WITHIN.as_secs() + EACH_WITHIN.as_secs());
const ACCEPT_AGAIN_AFTER: Duration = Duration::from_millis(20);
#[cfg(target_os = "macos")]
const LOOKS_FOR_OLDER_EVERY: Duration = Duration::from_secs(60);

pub async fn run() -> Result<(), Refusal> {
    let mut given = vec![];
    tokio::io::stdin().read_to_end(&mut given).await?;
    #[cfg(target_os = "macos")]
    if given.is_empty() {
        return open_app().await;
    }
    serve(serde_json::from_slice(&given).map_err(io::Error::from)?).await
}

/// Tells the app that it goes on, for the first copy may take minutes. Without
/// the app nobody waits for it, and it would keep the next one out.
fn open_portable(programs: &Path) -> Result<Option<Portable>, Refusal> {
    let (copies, copying) = channel();
    std::thread::scope(|scope| {
        scope.spawn(move || {
            if copying.recv().is_err() {
                return;
            }
            while let Err(RecvTimeoutError::Timeout) = copying.recv_timeout(SAYS_SO_EVERY) {
                if writeln!(io::stdout()).is_err() {
                    std::process::exit(1);
                }
            }
        });
        let portable = portable::open(programs, &|| copies.send(()).unwrap_or_default());
        drop(copies);
        portable
    })
}

async fn serve(given: Given) -> Result<(), Refusal> {
    let (build, resumes) = (given.build().to_owned(), given.resumes());
    #[cfg(target_os = "macos")]
    check_home(&given.home)?;
    let portable = open_portable(&given.programs)?;
    let mut private = Ok(());
    let (home, at, _lock) = match &portable {
        Some(Portable { data, cache, .. }) => {
            let home = Home {
                data: data.clone(),
                files: data.clone(),
                cache: cache.clone(),
            };
            (home, given.programs.join(FOLDER), None)
        }
        None => {
            let data = given.home.data.clone();
            std::fs::create_dir_all(&data)?;
            private = files::keep_private(&data);
            let lock = Lock::take(&data.join(LOCK))?.ok_or_else(|| Refusal {
                fault: Some(Fault::InUse),
                reason: data.display().to_string(),
            })?;
            (given.home, data, Some(lock))
        }
    };
    let door = Door {
        address: address(),
        token: token(),
        build,
        programs: own(&given.programs),
        portable: portable.as_ref().map(|portable| Directories {
            data: portable.data.clone(),
            cache: portable.cache.clone(),
        }),
    };
    let listener = access::listen(&door.address)?;
    let settings = Own::of(&home.data);
    let store = settings.clone().into();
    let (quit, quits) = watch::channel(false);
    let log = Box::new(|_: &str| ());
    let (host, port) = Host::start(&home, &given.version, store, log, Some(quit))?;
    if let Err(error) = private {
        host.logger()(&format!(
            "other users may enter the data directory: {error}"
        ));
    }
    if let Some(device) = given.device {
        let places = places(&given.programs, &given.app);
        let system = System::new(places.clone(), &home.files, host.logger(), host.passwords());
        #[cfg(target_os = "macos")]
        if !device.developer_build {
            let (system, log) = (system.clone(), host.logger());
            tokio::spawn(async move {
                if let Err(error) = legacy_dns::restore(&settings, &system).await {
                    log(&format!("the system DNS was not restored: {error}"));
                }
            });
        }
        host.run_core(device, port, places, system);
    }
    put_up(&door, &at)?;
    host.resume(resumes);
    let mut clients = JoinSet::new();
    attend(&host, listener, &door.token()?, quits, &mut clients).await;
    let leaving = host.clone();
    let left = spawn_blocking(move || leaving.exit());
    let gone = async { while clients.join_next().await.is_some() {} };
    let _ = timeout(EACH_WITHIN, gone).await;
    let _ = timeout(EACH_WITHIN, host.released()).await;
    let _ = left.await;
    // Its absence tells the apps that are left that this was no accident.
    let _ = files::remove(&Door::path(&at));
    Ok(())
}

fn put_up(door: &Door, at: &Path) -> io::Result<()> {
    files::write_private(&Door::path(at), &serde_json::to_vec(door)?).map_err(io::Error::other)
}

async fn attend(
    host: &Arc<Host>,
    listener: Listener,
    token: &Token,
    mut quits: watch::Receiver<bool>,
    clients: &mut JoinSet<()>,
) {
    let mut told = std::pin::pin!(told_to_end());
    loop {
        tokio::select! {
            _ = quits.wait_for(|quits| *quits) => return,
            () = &mut told => return,
            peer = listener.accept() => match peer {
                Ok(peer) => {
                    clients.spawn(attend_to(host.clone(), peer, token.clone()));
                }
                Err(error) => {
                    host.logger()(&format!("no client could be let in: {error}"));
                    sleep(ACCEPT_AGAIN_AFTER).await;
                }
            },
            Some(_) = clients.join_next() => if !host.is_open() {
                return;
            }
        }
    }
}

async fn attend_to(host: Arc<Host>, mut peer: Stream, token: Token) {
    let admitted = async {
        access::admit(&peer)?;
        respond(&mut peer, &token).await.map_err(io::Error::other)
    };
    if let Err(error) = admitted.await {
        return host.logger()(&format!("a client was turned away: {error}"));
    }
    host.client_came();
    host.serve(FramedChannel::new(peer)).await;
}

#[cfg(unix)]
async fn told_to_end() {
    use tokio::signal::unix::{signal, SignalKind};

    let mut told = JoinSet::new();
    for kind in [
        SignalKind::terminate(),
        SignalKind::interrupt(),
        SignalKind::hangup(),
    ] {
        if let Ok(mut signal) = signal(kind) {
            told.spawn(async move { signal.recv().await });
        }
    }
    #[cfg(target_os = "macos")]
    {
        told.spawn(async {
            crate::desktop::main_loop::asked_to_quit().await;
            None
        });
        told.spawn(async {
            older_app_put_back().await;
            None
        });
    }
    told.join_next().await;
}

/// An app from before this program was one of its own waits for the lock, and
/// cannot ask for it.
#[cfg(target_os = "macos")]
async fn older_app_put_back() {
    let own = std::env::current_exe().unwrap_or_default();
    let Some(app) = Bundle::around(&own) else {
        return std::future::pending().await;
    };
    loop {
        sleep(LOOKS_FOR_OLDER_EVERY).await;
        if app.path.is_dir() && matches!(own.try_exists(), Ok(false)) {
            return;
        }
    }
}

/// The system starts this program for a click on a notification of one that ended.
#[cfg(target_os = "macos")]
async fn open_app() -> Result<(), Refusal> {
    if let Some(app) = Bundle::around(&std::env::current_exe()?) {
        app.opening().status().await?;
    }
    Ok(())
}

#[cfg(target_os = "macos")]
fn check_home(home: &Home) -> Result<(), Refusal> {
    let own = std::env::current_exe()?;
    let bundle = Bundle::around(&own).filter(|bundle| bundle.data().as_ref() == Some(&home.data));
    bundle.map(drop).ok_or_else(|| Refusal {
        fault: Some(Fault::NotItsApp),
        reason: format!("{}: {}", own.display(), home.data.display()),
    })
}

/// The window behind the system's proxy hears of the end of a session.
#[cfg(windows)]
async fn told_to_end() {
    std::future::pending().await
}

/// The host of the app in `programs`, whose data may be in the system's `data`.
pub async fn quit(programs: &Path, data: &Path) -> io::Result<()> {
    let Some((door, at)) = Door::find(programs, data) else {
        return Ok(());
    };
    // One that is quitting already lets nobody in. Either has the lock until it ends.
    let _ = ask_to_quit(&at, &door).await;
    let ended = async {
        while Lock::take(&at.join(LOCK))?.is_none() {
            sleep(CHECKED_EVERY).await;
        }
        Ok(())
    };
    timeout(ENDS_WITHIN, ended).await?
}

pub async fn quit_own() -> io::Result<()> {
    match (own_programs(&std::env::current_exe()?), data_directory()) {
        (Some(programs), Some(data)) => quit(&programs, &data).await,
        _ => Ok(()),
    }
}

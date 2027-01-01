//! Backups and restores, which clients ask for and the host does alone.

use std::collections::BTreeMap;
use std::convert::Infallible;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex as Locked};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::{ApiError, ErrorObject};
use serde::{Deserialize, Serialize};
use serde_json::json;
use tokio::sync::{watch, Mutex, OwnedMutexGuard};
use tokio::task::spawn_blocking;
use tokio::time::sleep;

use super::control::Engine;
use super::restoring::Restored;
#[cfg(test)]
use crate::api::TopicSpec;
use crate::api::{commands, Topic};
use crate::backup::sender::sender;
use crate::backup::web_dav::{Account, File, Sending, WebDav};
use crate::backup::{pack, unpack, Halt, Scratch, Stop, Unpack};
use crate::net::Moved;
use crate::queries::Empty;
use crate::restore::Restore;
use crate::settings::edits::Edits;
use crate::settings::password;
use crate::topics::Topics;
use crate::Error;

const TOPIC: Topic<Shown> = Topic::new("web_dav");
const ACCOUNT: &str = "/davProps";
const SHOWN: Duration = Duration::from_millis(250);

#[derive(Default)]
pub(super) struct Backups {
    turn: Arc<Mutex<()>>,
    /// Held by work on another thread, which may write until it lets go.
    working: watch::Sender<()>,
    held: Locked<Held>,
}

#[derive(Default)]
struct Held {
    shown: Shown,
    /// Of the transfer that is shown, for as long as it may be broken off.
    halts: Option<watch::Sender<bool>>,
    edition: u64,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "WebDavStatus"))]
struct Shown {
    /// None until the account was listed.
    files: Option<Vec<File>>,
    is_listing: bool,
    fault: Option<Fault>,
    upload: Option<Upload>,
    restore: Option<Restoring>,
    /// The first of `files` was uploaded since the last list.
    is_uploaded: bool,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "BackupFault"))]
struct Fault {
    is_upload: bool,
    error: ErrorObject,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "BackupUpload"))]
struct Upload {
    /// None while it is packed.
    sent: Option<Moved>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "BackupRestore"))]
struct Restoring {
    is_writing: bool,
}

impl Held {
    fn is_busy(&self) -> bool {
        self.shown.upload.is_some() || self.shown.restore.is_some()
    }

    fn list(&mut self, edition: u64, files: Vec<File>) {
        if self.edition == edition {
            self.shown.files = Some(files);
            self.shown.is_uploaded = false;
        }
    }
}

impl Backups {
    pub async fn ended(&self) {
        self.working.closed().await;
    }

    fn show<R>(&self, topics: &Topics, change: impl FnOnce(&mut Held) -> R) -> R {
        let mut held = lock(&self.held);
        let changed = change(&mut held);
        topics.publish(BTreeMap::from([TOPIC.showing(&held.shown)]));
        changed
    }

    pub fn publish(&self, topics: &Topics) {
        self.show(topics, |_| ());
    }

    pub fn forget_account(&self, topics: &Topics) {
        self.show(topics, |held| {
            held.edition += 1;
            held.shown.files = None;
            held.shown.fault = None;
            held.shown.is_uploaded = false;
        });
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct SignIn {
    account: Account,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct List {
    /// Nobody asked for it: what became of the last upload stays shown.
    #[serde(default)]
    quiet: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Download {
    name: String,
    all: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Delete {
    names: Vec<String>,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "BackupsDeleted")
)]
struct Deleted {
    /// How many are still there, and why.
    left: usize,
    error: Option<ErrorObject>,
}

commands! {
    "backup.cancel": Empty => () = |engine, _| async move {
        engine.cancel_backup();
        Ok(())
    };
    "backup.delete": Delete => Deleted = Engine::delete_backups;
    "backup.download": Download => Restored = Engine::download_backup;
    "backup.list": List => () = |engine, List { quiet }| async move {
        engine.list_backups(quiet).await;
        Ok(())
    };
    "backup.pack": Empty => PathBuf = |engine, _| engine.pack_backup();
    "backup.sign_in": SignIn => () = Engine::sign_in;
    "backup.unpack": Unpack => Restored = Engine::unpack_backup;
    "backup.upload": Empty => () = |engine, _| engine.upload_backup();
    "state.restore": Restore => Restored = |engine, restore| async move {
        let transfer = Transfer::begin(engine).await;
        transfer.engine.clone().restore(restore, None).await
    };
}

#[cfg(test)]
pub(crate) fn topics() -> Vec<TopicSpec> {
    vec![TOPIC.spec()]
}

impl Engine {
    /// The client deletes the file it is answered.
    async fn pack_backup(self: Arc<Self>) -> Result<PathBuf, ApiError> {
        let transfer = Transfer::begin_alone(self).await?;
        Ok(transfer.pack().await?.keep())
    }

    async fn unpack_backup(self: Arc<Self>, given: Unpack) -> Result<Restored, ApiError> {
        let transfer = Transfer::begin_alone(self).await?;
        transfer.restore(given.file, given.all).await
    }

    /// Goes up with each other account and each backup made or deleted. Read it before the account.
    fn edition(&self) -> u64 {
        lock(&self.backups.held).edition
    }

    fn has_account(&self) -> bool {
        let shown = self.sources.shown();
        shown.is_ok_and(|(settings, _)| !settings.web_dav().is_null())
    }

    fn web_dav(&self) -> Result<WebDav, ApiError> {
        let (settings, _) = self.sources.shown()?;
        let home = &self.sources.host.home;
        WebDav::new(&self.sources.net, home, settings.web_dav())
    }

    fn show_backups<R>(&self, change: impl FnOnce(&mut Held) -> R) -> R {
        self.backups.show(&self.topics, change)
    }

    fn begin_shown(&self, show: impl FnOnce(&mut Shown)) -> Result<Halt, ApiError> {
        self.show_backups(|held| {
            if held.is_busy() {
                return Err(busy());
            }
            let (halts, halt) = Halt::new();
            held.halts = Some(halts);
            show(&mut held.shown);
            Ok(halt)
        })
    }

    /// Shows that nothing is going on any more at once, though what was may
    /// still have to clean up.
    fn cancel_backup(&self) {
        self.show_backups(|held| {
            if let Some(halts) = held.halts.take() {
                halts.send_replace(true);
                held.shown.upload = None;
                held.shown.restore = None;
            }
        });
    }

    async fn sign_in(self: Arc<Self>, SignIn { mut account }: SignIn) -> Result<(), ApiError> {
        account.password = password::hide(&account.password);
        let account = json!(account);
        let web_dav = WebDav::new(&self.sources.net, &self.sources.host.home, &account)?;
        let listing = web_dav.list().await?;
        let engine = self.clone();
        let saved = self.sources.state.change(move |state| {
            engine.edit(state, Edits::default().set(ACCOUNT, account))?;
            engine.show_backups(|held| {
                held.list(held.edition, listing.files);
                held.shown.fault = None;
            });
            Ok(())
        });
        saved.await
    }

    pub(super) async fn list_backups(self: Arc<Self>, quiet: bool) {
        let edition = self.edition();
        if !self.has_account() {
            return;
        }
        self.show_backups(|held| held.shown.is_listing = true);
        let listing = async { self.web_dav()?.list().await };
        let listing = listing.await;
        self.show_backups(|held| {
            held.shown.is_listing = false;
            match listing {
                Ok(listing) => {
                    let fault = &mut held.shown.fault;
                    fault.take_if(|fault| !(quiet && fault.is_upload));
                    held.list(edition, listing.files);
                }
                Err(error) if held.edition == edition => {
                    let (is_upload, error) = (false, error.to_object());
                    held.shown.fault = Some(Fault { is_upload, error });
                }
                Err(_) => {}
            }
        });
    }

    async fn upload_backup(self: Arc<Self>) -> Result<(), ApiError> {
        let halt = self.begin_shown(|shown| {
            shown.upload = Some(Upload::default());
            shown.fault = None;
            shown.is_uploaded = false;
        })?;
        let sent = self.clone().send_backup(&halt).await;
        self.show_backups(|held| {
            let is_shown = !halt.is_asked();
            if is_shown {
                held.shown.upload = None;
                held.halts = None;
            }
            match sent {
                Ok((edition, file)) if held.edition == edition => {
                    held.edition += 1;
                    let files = held.shown.files.get_or_insert_default();
                    files.retain(|listed| listed.name != file.name);
                    files.insert(0, file);
                    held.shown.fault = None;
                    held.shown.is_uploaded = is_shown;
                    Ok(())
                }
                Ok(_) => Ok(()),
                Err(error) => {
                    if is_shown {
                        let (is_upload, error) = (true, error.to_object());
                        held.shown.fault = Some(Fault { is_upload, error });
                    }
                    Err(error)
                }
            }
        })
    }

    async fn send_backup(self: Arc<Self>, halt: &Halt) -> Result<(u64, File), ApiError> {
        let begun = async { Ok(Transfer::begin(self.clone()).await) };
        let transfer = halt.unless(begun).await?;
        let edition = self.edition();
        let web_dav = self.web_dav()?;
        let archive = halt.unless(transfer.pack()).await?;
        let listing = halt.unless(web_dav.list()).await?;
        self.show_backups(|held| held.list(edition, listing.files.clone()));
        let host = &self.sources.host;
        let sender = sender(&host.home, &host.hostname)?;
        let moved = watch::Sender::default();
        let moving = moved.subscribe();
        let sending = Sending {
            file: archive.path(),
            os: &host.os,
            sender: &sender,
            moved,
            halt,
        };
        let file = tokio::select! {
            biased;
            file = web_dav.upload(&listing, &sending) => file?,
            never = self.show_moving(moving, halt) => match never {},
        };
        Ok((edition, file))
    }

    async fn show_moving(&self, mut moving: watch::Receiver<Moved>, halt: &Halt) -> Infallible {
        loop {
            let moved = *moving.borrow_and_update();
            self.show_backups(|held| {
                if let Some(upload) = held.shown.upload.as_mut().filter(|_| !halt.is_asked()) {
                    upload.sent = Some(moved);
                }
            });
            sleep(SHOWN).await;
            // Fails only once the upload is done.
            let _ = moving.changed().await;
        }
    }

    async fn download_backup(self: Arc<Self>, given: Download) -> Result<Restored, ApiError> {
        let Download { name, all } = given;
        let halt = self.begin_shown(|shown| {
            shown.restore = Some(Restoring { is_writing: false });
        })?;
        let restored = self.clone().fetch_backup(&name, all, &halt).await;
        // The host has one thread: no other transfer begins between these two.
        if !halt.is_asked() {
            self.show_backups(|held| {
                held.shown.restore = None;
                held.halts = None;
            });
        }
        restored
    }

    async fn fetch_backup(
        self: Arc<Self>,
        name: &str,
        all: bool,
        halt: &Halt,
    ) -> Result<Restored, ApiError> {
        let begun = async { Ok(Transfer::begin(self.clone()).await) };
        let transfer = halt.unless(begun).await?;
        let web_dav = self.web_dav()?;
        let archive = Scratch::new(transfer.home());
        if let Some(temp) = archive.path().parent() {
            fs::create_dir_all(temp).map_err(Error::io(temp))?;
        }
        halt.unless(web_dav.download(name, archive.path())).await?;
        self.show_backups(|held| {
            // Without it nobody can ask any more, and nobody has.
            held.halts.take().ok_or_else(ApiError::cancelled)?;
            let restore = held.shown.restore.iter_mut();
            restore.for_each(|restore| restore.is_writing = true);
            Ok::<_, ApiError>(())
        })?;
        transfer.restore(archive.path().to_owned(), all).await
    }

    async fn delete_backups(self: Arc<Self>, given: Delete) -> Result<Deleted, ApiError> {
        let _transfer = Transfer::begin_alone(self.clone()).await?;
        let mut edition = self.edition();
        let web_dav = self.web_dav()?;
        let files = self.show_backups(|held| held.shown.files.clone().unwrap_or_default());
        let asked = files
            .into_iter()
            .filter(|file| given.names.contains(&file.name));
        let asked: Vec<_> = asked.collect();
        for (done, file) in asked.iter().enumerate() {
            if let Err(error) = web_dav.remove(file).await {
                return Ok(Deleted {
                    left: asked.len() - done,
                    error: Some(error.to_object()),
                });
            }
            self.show_backups(|held| {
                if held.edition == edition {
                    held.edition += 1;
                    edition = held.edition;
                    let files = held.shown.files.iter_mut();
                    files.for_each(|files| files.retain(|kept| kept.name != file.name));
                    held.shown.is_uploaded = false;
                }
            });
        }
        let (left, error) = (0, None);
        Ok(Deleted { left, error })
    }
}

fn busy() -> ApiError {
    let message = "a backup or a restore is going on";
    ApiError::rejected_because("backup_busy", message)
}

/// Every backup and every restore, from its first step until it has ended in
/// whatever way. There is one at a time.
struct Transfer {
    engine: Arc<Engine>,
    _turn: OwnedMutexGuard<()>,
}

impl Transfer {
    async fn begin(engine: Arc<Engine>) -> Self {
        let _turn = engine.backups.turn.clone().lock_owned().await;
        Transfer { engine, _turn }
    }

    /// Fails rather than wait for one that is shown, which may take long.
    async fn begin_alone(engine: Arc<Engine>) -> Result<Self, ApiError> {
        if lock(&engine.backups.held).is_busy() {
            return Err(busy());
        }
        Ok(Self::begin(engine).await)
    }

    fn home(&self) -> &Path {
        &self.engine.sources.host.home
    }

    async fn pack(&self) -> Result<Scratch, ApiError> {
        let home = self.home().to_owned();
        let copy = Scratch::new(&home);
        let copied = self.engine.sources.state.change(move |state| {
            let entries = state.back_up(copy.path())?;
            Ok((copy, entries))
        });
        let (copy, entries) = copied.await?;
        self.work(move |stop| pack(&home, &copy, &entries, stop))
            .await
    }

    async fn restore(&self, archive: PathBuf, all: bool) -> Result<Restored, ApiError> {
        let home = self.home().to_owned();
        let staging = self.work(move |stop| unpack(&home, &archive, stop)).await?;
        let restore = staging.restore(all);
        self.engine.clone().restore(restore, Some(staging)).await
    }

    /// Off the host's own thread. What `work` holds stays until it has ended.
    async fn work<R: Send + 'static>(
        &self,
        work: impl FnOnce(&Stop) -> crate::Result<R> + Send + 'static,
    ) -> Result<R, ApiError> {
        let (_waiting, stop) = Stop::new();
        let working = self.engine.backups.working.subscribe();
        let work = spawn_blocking(move || {
            let _working = working;
            work(&stop)
        });
        let done = work.await;
        Ok(done.map_err(|error| ApiError::internal(error.to_string()))??)
    }
}

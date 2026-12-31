//! Updates of the app itself: looked for, downloaded, checked and installed. Android's
//! own code does the download and the installing, as `system_work` has it.

#[cfg(target_os = "macos")]
pub(super) mod macos;
mod release;
#[cfg(test)]
mod tests;
#[cfg(any(windows, all(test, desktop)))]
pub(super) mod windows;

use std::collections::BTreeMap;
use std::env::consts::ARCH;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::{ApiError, ErrorObject};
use futures_util::future::BoxFuture;
use hyper::{Method, StatusCode};
use rand::RngExt;
use serde::{Deserialize, Serialize};
use tokio::sync::{oneshot, watch};
use tokio::task::spawn_blocking;

use super::control::Engine;
use super::system_work::{self, Action, Done, Outcome, Work};
#[cfg(test)]
use crate::api::TopicSpec;
use crate::api::{commands, Topic};
use crate::files::remove;
use crate::making::digest_of;
use crate::net::{Moved, Reply, Request, Timeout, BROWSER};
use crate::queries::Empty;
use crate::recipe::{HostFacts, HostKind};
use crate::topics::Topics;
use crate::worker::closed;
pub(super) use release::Source;
use release::{asset_name, Release, Version};

const NAME: &str = "app_update";
/// In the directory of the updates: the tag that was not installed, and why.
const FAILURE: &str = "install-failed";
const TIMEOUT: Timeout = Timeout::Idle {
    connect: Duration::from_secs(30),
    idle: Duration::from_secs(60),
};
const LARGEST: u64 = 1 << 30;
/// Of a download whose size is not known, between two that are told.
const STEP: u64 = 1 << 20;
/// What Android's download manager gives as the reason is the status of the answer.
const NOT_FOUND: i64 = 404;

/// Puts an update in the place of the app that runs.
pub(crate) trait Replaces: Send + Sync {
    fn can_replace(&self) -> bool;

    /// Answers what `install` is to be given for the `file` that was downloaded.
    fn unpack(&self, file: PathBuf) -> BoxFuture<'static, Result<PathBuf, String>>;

    /// Done once it is under way, and waits for the app to end.
    fn install(&self, update: Update) -> BoxFuture<'static, Result<(), String>>;
}

#[cfg_attr(
    not(target_os = "macos"),
    allow(
        dead_code,
        reason = "Windows needs less of it, and Linux has no updates"
    )
)]
pub(crate) struct Update {
    pub file: PathBuf,
    pub tag: String,
    /// The process of the app.
    pub pid: u32,
    /// Where to say why it was not installed after all.
    pub failure: PathBuf,
}

pub(super) struct AppUpdate {
    /// Each download has a directory of its own in it.
    directory: PathBuf,
    by_system: bool,
    /// Whether an update can take the place of this install at all.
    installable: bool,
    pub(super) source: OnceLock<Source>,
    /// Tells what is asked of the system from what another host asked.
    prefix: String,
    held: Mutex<Held>,
    /// What an earlier host left in the directory is gone.
    pub(super) swept: watch::Sender<bool>,
}

#[derive(Default)]
struct Held {
    count: u64,
    state: State,
    /// Kept until the app has shown it, or another download begins.
    failure: Option<Failure>,
    /// The only one that can be downloaded: the last that was found.
    offered: Option<String>,
}

type Looked = Option<Result<Release, ApiError>>;

#[derive(Default)]
enum State {
    #[default]
    Idle,
    Checking(watch::Receiver<Looked>),
    Downloading(Download),
    Ready(Ready),
}

struct Download {
    id: String,
    tag: String,
    received: u64,
    total: Option<u64>,
    halts: watch::Sender<bool>,
    /// The system keeps the file for only as long as this is asked of it.
    asked: Option<Work>,
    told: Option<oneshot::Sender<Done>>,
}

struct Ready {
    tag: String,
    file: PathBuf,
    /// Its own of the updates' directory.
    directory: PathBuf,
    asked: Option<Work>,
    installing: Option<Installing>,
}

/// Dropping it takes back what was asked of the system.
struct Installing {
    id: String,
    told: Option<oneshot::Sender<Done>>,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "AppUpdateFailure")
)]
struct Failure {
    tag: String,
    error: ErrorObject,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "AppUpdate"))]
struct Shown<'a> {
    #[serde(flatten)]
    stage: Stage<'a>,
    /// Whether an update can take the place of this install.
    installable: bool,
    failure: Option<&'a Failure>,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(tag = "state", rename_all = "snake_case")]
enum Stage<'a> {
    #[default]
    Idle,
    Checking,
    Downloading {
        tag: &'a str,
        received: u64,
        /// Unknown until the server says it.
        total: Option<u64>,
    },
    Ready {
        tag: &'a str,
    },
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Check {
    /// The version of the app; without one the newest release is found whatever it is.
    installed: Option<String>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UpdateFound"))]
#[serde(tag = "found", rename_all = "snake_case")]
enum Found {
    Release {
        tag: String,
        notes: Option<String>,
    },
    Nothing,
    /// One is being downloaded, or was.
    Downloaded,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Wanted {
    tag: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Install {
    /// The process of the app, which on a desktop the installer waits for.
    pid: Option<u32>,
}

#[derive(Clone, Copy, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UpdateInstall"))]
#[serde(rename_all = "snake_case")]
pub(super) enum Installed {
    /// The app is to end now.
    Started,
    NeedsPermission,
    NotStarted,
    /// By the user, or for another that took its place.
    Stopped,
    /// The topic says how.
    Settled,
}

commands! {
    "app_update.cancel": Empty = |engine, _, _| {
        engine.cancel_update();
        Ok(())
    };
    "app_update.check": Check => Found = Engine::check_update;
    "app_update.dismiss": Empty => () = |engine, _| engine.dismiss_update();
    "app_update.download": Wanted => () = Engine::download_update;
    "app_update.install": Install => Installed = Engine::install_update;
}

const fn topic<'a>() -> Topic<Shown<'a>> {
    Topic::new(NAME)
}

#[cfg(test)]
pub(crate) fn topics() -> Vec<TopicSpec> {
    vec![topic().spec()]
}

impl AppUpdate {
    pub fn new(directory: PathBuf, host: &HostFacts, replacer: Option<&dyn Replaces>) -> Self {
        let by_system = host.kind() == HostKind::Android;
        let is_released = asset_name("0.0.0", &host.os, ARCH).is_some();
        AppUpdate {
            directory,
            by_system,
            installable: is_released && (by_system || replacer.is_some_and(Replaces::can_replace)),
            source: OnceLock::new(),
            prefix: format!("{:x}", rand::rng().random::<u32>()),
            held: Mutex::default(),
            swept: watch::Sender::default(),
        }
    }

    fn source(&self) -> &Source {
        self.source.get_or_init(Source::default)
    }

    pub fn publish(&self, topics: &Topics) {
        self.show(topics, |_| ());
    }

    fn show<R>(&self, topics: &Topics, change: impl FnOnce(&mut Held) -> R) -> R {
        let mut held = lock(&self.held);
        let changed = change(&mut held);
        let mut told = BTreeMap::from([topic().showing(&held.shown(self.installable))]);
        if self.by_system {
            told.insert(system_work::TOPIC, text(&held.asked()));
        }
        topics.publish(told);
        changed
    }

    fn next_id(&self, held: &mut Held) -> String {
        held.count += 1;
        format!("{}-{}", self.prefix, held.count)
    }

    /// Only the first word on what is still asked counts.
    pub fn done(&self, done: Done) {
        let mut held = lock(&self.held);
        let told = match &mut held.state {
            State::Downloading(download) if download.id == done.id => download.told.take(),
            State::Ready(Ready {
                installing: Some(installing),
                ..
            }) if installing.id == done.id => installing.told.take(),
            _ => None,
        };
        if let Some(told) = told {
            let _ = told.send(done);
        }
    }

    fn sweep(&self) -> crate::Result<Option<(String, String)>> {
        let failure = fs::read_to_string(self.directory.join(FAILURE)).ok();
        remove(&self.directory)?;
        let failure = failure
            .as_deref()
            .and_then(|failure| failure.split_once('\n'));
        Ok(failure.map(|(tag, why)| (tag.to_owned(), why.trim_end().to_owned())))
    }
}

impl Held {
    fn shown(&self, installable: bool) -> Shown<'_> {
        let stage = match &self.state {
            State::Idle => Stage::Idle,
            State::Checking(_) => Stage::Checking,
            State::Downloading(download) => Stage::Downloading {
                tag: &download.tag,
                received: download.received,
                total: download.total,
            },
            State::Ready(ready) => Stage::Ready { tag: &ready.tag },
        };
        let failure = self.failure.as_ref();
        Shown {
            stage,
            installable,
            failure,
        }
    }

    fn asked(&self) -> Vec<Work> {
        match &self.state {
            State::Idle | State::Checking(_) => vec![],
            State::Downloading(download) => download.asked.iter().cloned().collect(),
            State::Ready(ready) => {
                let installing = ready.installing.as_ref().zip(ready.asked.as_ref());
                let install = installing.map(|(installing, download)| Work {
                    id: installing.id.clone(),
                    action: Action::Install(download.id.clone()),
                });
                ready.asked.iter().cloned().chain(install).collect()
            }
        }
    }

    /// Answers the directory that is to go.
    fn drop_ready(&mut self) -> Option<PathBuf> {
        match std::mem::take(&mut self.state) {
            State::Ready(ready) => Some(ready.directory),
            other => {
                self.state = other;
                None
            }
        }
    }

    fn fail(&mut self, tag: String, error: &ApiError) {
        self.failure = Some(Failure {
            tag,
            error: error.to_object(),
        });
    }
}

impl Engine {
    /// Shows what became of the last update, once nothing of it is left.
    pub(super) async fn sweep_updates(self: Arc<Self>) {
        let engine = self.clone();
        let swept = spawn_blocking(move || engine.app_update.sweep()).await;
        let failure = match swept {
            Ok(Ok(failure)) => failure,
            Ok(Err(error)) => {
                self.log(&format!("former updates were not deleted: {error}"));
                None
            }
            Err(_) => None,
        };
        if let Some((tag, why)) = failure {
            self.log(&format!("{tag} was not installed: {why}"));
            self.app_update
                .show(&self.topics, |held| held.fail(tag, &not_installed()));
        }
        self.app_update.swept.send_replace(true);
    }

    /// The name of the file this install would be replaced with.
    fn own_asset(&self, tag: &str) -> Option<String> {
        let name = asset_name(tag, &self.sources.host.os, ARCH);
        name.filter(|_| self.app_update.installable)
    }

    async fn check_update(self: Arc<Self>, check: Check) -> Result<Found, ApiError> {
        let looking = self
            .app_update
            .show(&self.topics, |held| match &held.state {
                State::Idle => {
                    let (tells, looked) = watch::channel(None);
                    held.state = State::Checking(looked.clone());
                    self.spawn(self.clone().look_for_update(tells));
                    Some(looked)
                }
                State::Checking(looked) => Some(looked.clone()),
                State::Downloading(_) | State::Ready(_) => None,
            });
        let Some(mut looking) = looking else {
            return Ok(Found::Downloaded);
        };
        let looked = looking.wait_for(Option::is_some).await;
        let looked = looked.map_err(|_| closed())?.clone();
        let Release { tag, notes } = looked.ok_or_else(closed)??;
        if let Some(installed) = check.installed {
            let installed = Version::parse(&installed).unwrap_or_default();
            let found = Version::parse(&tag);
            if !found.is_some_and(|found| found.compare(&installed).is_gt()) {
                return Ok(Found::Nothing);
            }
        }
        Ok(Found::Release { tag, notes })
    }

    async fn look_for_update(self: Arc<Self>, tells: watch::Sender<Looked>) {
        let looked = async {
            let (settings, _) = self.sources.shown()?;
            let prereleases = settings.app().text("updateChannel") == "pre";
            let source = self.app_update.source();
            let log = &*self.sources.log;
            source.newest(&self.sources.net, prereleases, log).await
        };
        let looked = looked.await;
        self.app_update.show(&self.topics, |held| {
            held.state = State::Idle;
            held.offered = looked.as_ref().ok().map(|release| release.tag.clone());
        });
        tells.send_replace(Some(looked));
    }

    async fn download_update(self: Arc<Self>, Wanted { tag }: Wanted) -> Result<(), ApiError> {
        let mut swept = self.app_update.swept.subscribe();
        let _ = swept.wait_for(|swept| *swept).await;
        let name = self.own_asset(&tag);
        let name = name.ok_or_else(|| refused("this install cannot be replaced"))?;
        let (halts, halt) = watch::channel(false);
        let id = self.app_update.show(&self.topics, |held| {
            if !matches!(held.state, State::Idle) {
                return Err(refused("an update is under way"));
            }
            if held.offered.as_ref() != Some(&tag) {
                return Err(refused("this is not the release that was found"));
            }
            let id = self.app_update.next_id(held);
            held.failure = None;
            held.state = State::Downloading(Download {
                id: id.clone(),
                tag: tag.clone(),
                received: 0,
                total: None,
                halts,
                asked: None,
                told: None,
            });
            Ok(id)
        })?;
        self.spawn(self.clone().bring_update(id, tag, name, halt));
        Ok(())
    }

    async fn bring_update(
        self: Arc<Self>,
        id: String,
        tag: String,
        name: String,
        mut halt: watch::Receiver<bool>,
    ) {
        let directory = self.app_update.directory.join(&id);
        let fetched = tokio::select! {
            biased;
            _ = halt.wait_for(|halt| *halt) => Err(ApiError::cancelled()),
            fetched = self.fetch_update(&id, &tag, &name, &directory) => fetched,
        };
        let ready = match fetched {
            Ok((file, sum)) => self.check_file(file, sum).await,
            Err(error) => Err(error),
        };
        let kept = ready.map(|file| {
            self.app_update
                .show(&self.topics, |held| match &mut held.state {
                    State::Downloading(download) if !*download.halts.borrow() => {
                        held.state = State::Ready(Ready {
                            tag: tag.clone(),
                            file,
                            directory: directory.clone(),
                            asked: download.asked.take(),
                            installing: None,
                        });
                        true
                    }
                    _ => false,
                })
        });
        let failed = match kept {
            Ok(true) => return,
            Ok(false) => None,
            Err(error) => Some(error),
        };
        self.clear(directory).await;
        let failed = self.app_update.show(&self.topics, |held| {
            held.state = State::Idle;
            let failed = failed.filter(|_| !*halt.borrow())?;
            held.fail(tag.clone(), &failed);
            Some(failed)
        });
        if let Some(error) = failed {
            self.log(&format!("{tag} was not downloaded: {error}"));
        }
    }

    /// Answers the file, and what it is to hash to.
    async fn fetch_update(
        &self,
        id: &str,
        tag: &str,
        name: &str,
        directory: &Path,
    ) -> Result<(PathBuf, String), ApiError> {
        let (net, source) = (&self.sources.net, self.app_update.source());
        let sum = source.sum(net, tag, name).await?;
        let sum = sum.ok_or_else(|| missing(name))?;
        fs::create_dir_all(directory).map_err(crate::Error::io(directory))?;
        let (file, url) = (directory.join(name), source.file(tag, name));
        if self.app_update.by_system {
            self.have_downloaded(id, name, url, &file).await?;
            return Ok((file, sum));
        }
        let reply = self.download(id, url, &file).await?;
        match reply.status {
            StatusCode::NOT_FOUND => Err(missing(name)),
            status if status.is_success() => Ok((file, sum)),
            _ => Err(reply.refused()),
        }
    }

    async fn download(&self, id: &str, url: String, file: &Path) -> Result<Reply, ApiError> {
        let request = Request::strict(Method::GET, url, TIMEOUT);
        let mut moved = request.moved.subscribe();
        let download = self.sources.net.download(request, file, LARGEST);
        tokio::pin!(download);
        loop {
            tokio::select! {
                reply = &mut download => return reply,
                Ok(()) = moved.changed() => {
                    let Moved { done, total } = *moved.borrow_and_update();
                    self.show_moved(id, done, total);
                }
            }
        }
    }

    async fn have_downloaded(
        &self,
        id: &str,
        name: &str,
        url: String,
        file: &Path,
    ) -> Result<(), ApiError> {
        let failed = |why: &str| ApiError::rejected_because("system_download", why);
        let followed = &self.service.followed;
        if followed.is_closed() {
            return Err(failed("nothing here can ask the system"));
        }
        let (tells, told) = oneshot::channel();
        self.app_update.show(&self.topics, |held| {
            if let State::Downloading(download) = &mut held.state {
                download.told = Some(tells);
                download.asked = Some(Work {
                    id: id.to_owned(),
                    action: Action::Download {
                        url,
                        path: file.to_owned(),
                        user_agent: BROWSER.to_owned(),
                    },
                });
            }
        });
        let done = tokio::select! {
            biased;
            done = told => done.map_err(|_| ApiError::cancelled())?,
            () = followed.closed() => return Err(failed("who asks the system is gone")),
        };
        match (done.result, done.reason) {
            (Outcome::Ok, _) => Ok(()),
            (_, Some(NOT_FOUND)) => Err(missing(name)),
            (_, reason) => {
                let reason = reason.map(|reason| format!("{reason} "));
                let reason = reason.unwrap_or_default();
                Err(failed(&format!("{reason}{}", done.message)))
            }
        }
    }

    /// Nothing that fails here is ever installed.
    async fn check_file(&self, file: PathBuf, sum: String) -> Result<PathBuf, ApiError> {
        let hashed = file.clone();
        let hashed = spawn_blocking(move || digest_of(&hashed));
        let hashed = hashed
            .await
            .map_err(|error| ApiError::internal(error.to_string()))?;
        if hashed.map_err(crate::Error::io(&file))? != sum {
            let message = "the file is not the one that was released";
            return Err(ApiError::rejected_because("update_not_verified", message));
        }
        let Some(replacer) = self.core.replacer() else {
            return Ok(file);
        };
        let unpacked = replacer.unpack(file).await;
        unpacked.map_err(|why| ApiError::rejected_because("update_not_unpacked", why))
    }

    pub(super) fn show_moved(&self, id: &str, received: u64, total: Option<u64>) {
        self.app_update.show(&self.topics, |held| {
            let State::Downloading(download) = &mut held.state else {
                return;
            };
            let total = total.filter(|total| *total > 0);
            let step = total.map_or(STEP, |total| total / 100);
            let is_told = received >= download.received + step || Some(received) == total;
            if download.id == id && is_told {
                download.received = received;
                download.total = total;
            }
        });
    }

    /// Stays as it is until what there is of it is deleted.
    fn cancel_update(&self) {
        self.app_update.show(&self.topics, |held| {
            if let State::Downloading(download) = &mut held.state {
                download.halts.send_replace(true);
                download.asked = None;
            }
        });
    }

    async fn dismiss_update(self: Arc<Self>) -> Result<(), ApiError> {
        let dropped = self.app_update.show(&self.topics, |held| {
            if let State::Ready(ready) = &held.state {
                if ready.installing.is_some() && !self.app_update.by_system {
                    return Err(refused("the update is being installed"));
                }
            }
            held.failure = None;
            Ok(held.drop_ready())
        })?;
        if let Some(directory) = dropped {
            self.clear(directory).await;
        }
        Ok(())
    }

    async fn install_update(
        self: Arc<Self>,
        Install { pid }: Install,
    ) -> Result<Installed, ApiError> {
        match (self.app_update.by_system, self.core.replacer(), pid) {
            (true, ..) => self.have_installed().await,
            (false, Some(replacer), Some(pid)) => self.install_with(replacer, pid).await,
            _ => Err(refused("this install cannot be replaced")),
        }
    }

    async fn install_with(&self, replacer: &dyn Replaces, pid: u32) -> Result<Installed, ApiError> {
        let update = self.app_update.show(&self.topics, |held| {
            let id = self.app_update.next_id(held);
            match &mut held.state {
                State::Ready(ready) if ready.installing.is_none() => {
                    ready.installing = Some(Installing { id, told: None });
                    Ok(Update {
                        file: ready.file.clone(),
                        tag: ready.tag.clone(),
                        pid,
                        failure: self.app_update.directory.join(FAILURE),
                    })
                }
                State::Ready(_) => Err(refused("the update is being installed")),
                _ => Err(not_ready()),
            }
        })?;
        let started = replacer.install(update).await;
        self.app_update.show(&self.topics, |held| {
            if let State::Ready(ready) = &mut held.state {
                ready.installing = None;
            }
        });
        Ok(match started {
            Ok(()) => Installed::Started,
            Err(why) => {
                self.log(&format!("the update was not installed: {why}"));
                Installed::NotStarted
            }
        })
    }

    /// The system may never tell what became of it, so another takes its place.
    pub(super) async fn have_installed(&self) -> Result<Installed, ApiError> {
        let followed = &self.service.followed;
        let is_alone = followed.is_closed();
        let (tells, told) = oneshot::channel();
        let id = self.app_update.show(&self.topics, |held| {
            let id = self.app_update.next_id(held);
            let State::Ready(ready) = &mut held.state else {
                return Err(not_ready());
            };
            if !is_alone {
                ready.installing = Some(Installing {
                    id: id.clone(),
                    told: Some(tells),
                });
            }
            Ok(id)
        })?;
        if is_alone {
            return Ok(Installed::NotStarted);
        }
        let done = tokio::select! {
            biased;
            done = told => match done {
                Ok(done) => done,
                Err(_) => return Ok(Installed::Stopped),
            },
            () = followed.closed() => Done {
                id: id.clone(),
                result: Outcome::NoWindow,
                reason: None,
                message: "who asks the system is gone".into(),
            },
        };
        if done.result != Outcome::Ok {
            self.log(&format!("the update was not installed: {}", done.message));
        }
        let (installed, dropped) = self.app_update.show(&self.topics, |held| {
            let State::Ready(ready) = &mut held.state else {
                return (Installed::Stopped, None);
            };
            if ready
                .installing
                .as_ref()
                .is_none_or(|installing| installing.id != id)
            {
                return (Installed::Stopped, None);
            }
            ready.installing = None;
            let tag = ready.tag.clone();
            match done.result {
                Outcome::Ok => (Installed::Settled, held.drop_ready()),
                Outcome::Failed => {
                    held.fail(tag, &not_installed());
                    (Installed::Settled, held.drop_ready())
                }
                Outcome::NeedsPermission => (Installed::NeedsPermission, None),
                Outcome::NoWindow => (Installed::NotStarted, None),
                Outcome::Aborted => (Installed::Stopped, None),
            }
        });
        if let Some(directory) = dropped {
            self.clear(directory).await;
        }
        Ok(installed)
    }

    async fn clear(&self, directory: PathBuf) {
        let removed = spawn_blocking(move || remove(&directory)).await;
        if let Ok(Err(error)) = removed {
            self.log(&format!("an update was not deleted: {error}"));
        }
    }
}

fn text(value: &impl Serialize) -> String {
    serde_json::to_string(value).expect("a topic has text keys")
}

fn refused(message: &str) -> ApiError {
    ApiError::conflict(NAME, message)
}

fn not_ready() -> ApiError {
    refused("no update is ready")
}

fn missing(name: &str) -> ApiError {
    ApiError::rejected_because("update_file_missing", name)
}

fn not_installed() -> ApiError {
    ApiError::rejected_because("update_not_installed", "the update was not installed")
}

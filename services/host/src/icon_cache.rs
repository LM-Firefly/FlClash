//! The icons the app shows from the web. The system may empty the directory at
//! any time.

use std::collections::HashMap;
use std::fs::{self, File};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use concord_common::sync::lock;
use concord_proto::ApiError;
use futures_util::future::{BoxFuture, FutureExt, Shared, WeakShared};
use hyper::header::{HeaderMap, CACHE_CONTROL, ETAG};
use hyper::{Method, StatusCode};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::sync::Semaphore;

use crate::net::{Net, Request, Timeout};
use crate::worker::{Owned, Worker};
use crate::{files, Error, Home, Result};

type Answer<T> = std::result::Result<T, ApiError>;

const DIRECTORY: &str = "icons";
const MAX_ICON: u64 = 8 << 20;
const MAX_HELD: u64 = 64 << 20;
/// Less than the most, or each icon after that would have them all gone through.
const SWEPT_TO: u64 = 48 << 20;
const FRESH_FOR: Duration = Duration::from_secs(7 * 24 * 60 * 60);
const UNUSED_FOR: Duration = Duration::from_secs(30 * 24 * 60 * 60);
/// What lies there without its entry this long is not being downloaded.
const STRAY_FOR: Duration = Duration::from_secs(24 * 60 * 60);
const SWEPT_AFTER: Duration = Duration::from_secs(30);
const TIMEOUT: Duration = Duration::from_secs(60);
const AT_ONCE: usize = 8;

pub(crate) fn directory(home: &Home) -> PathBuf {
    home.cache.join(DIRECTORY)
}

/// Beside its icon. When it was last written is when the icon was last used.
#[derive(Clone, Serialize, Deserialize)]
struct Entry {
    etag: Option<String>,
    /// In seconds since 1970.
    expires: u64,
    /// Of another size, the icon is not the one this is about.
    size: u64,
}

struct Held {
    file: PathBuf,
    entry: Entry,
}

impl Held {
    fn is_stale(&self) -> bool {
        self.entry.expires <= since_1970().as_secs()
    }
}

pub(crate) struct Icons {
    directory: PathBuf,
    /// Of what was found by the last sweep and downloaded since.
    held: u64,
    sweeps_at: Option<Instant>,
}

impl Owned for Icons {
    fn due(&self) -> Option<Instant> {
        self.sweeps_at
    }

    fn wake(&mut self) {
        self.sweeps_at = None;
        // The directory may not be there yet, or no longer.
        let _ = self.sweep();
    }
}

impl Icons {
    pub fn new(home: &Home) -> Self {
        Icons {
            directory: directory(home),
            held: 0,
            sweeps_at: Some(Instant::now() + SWEPT_AFTER),
        }
    }

    fn find(&self, name: &str) -> Option<Held> {
        let file = self.directory.join(name);
        let about = about(&file);
        let entry: Entry = serde_json::from_slice(&fs::read(&about).ok()?).ok()?;
        if fs::metadata(&file).ok()?.len() != entry.size {
            return None;
        }
        let used = File::options().append(true).open(&about);
        let _ = used.and_then(|about| about.set_modified(SystemTime::now()));
        Some(Held { file, entry })
    }

    /// Also answers where to download the next one to.
    fn prepare(&self, name: &str) -> Result<(Option<Held>, PathBuf)> {
        fs::create_dir_all(&self.directory).map_err(Error::io(&self.directory))?;
        let part = self.directory.join(name).with_added_extension("part");
        Ok((self.find(name), part))
    }

    fn store(&mut self, name: &str, part: &Path, headers: &HeaderMap) -> Result<PathBuf> {
        let file = self.directory.join(name);
        let placed = fs::metadata(part).map(|part| part.len());
        let placed = placed.and_then(|size| files::rename(part, &file).map(|()| size));
        let size = placed.map_err(|error| {
            let _ = fs::remove_file(part);
            Error::io(&file)(error)
        })?;
        let etag = headers.get(ETAG).and_then(|etag| etag.to_str().ok());
        let entry = Entry {
            etag: etag.map(str::to_owned),
            expires: expiry(headers),
            size,
        };
        write(&file, &entry)?;
        self.held += size;
        if self.held > MAX_HELD {
            self.sweeps_at = Some(Instant::now());
        }
        Ok(file)
    }

    fn sweep(&mut self) -> io::Result<()> {
        let now = SystemTime::now();
        let mut icons = vec![];
        for path in fs::read_dir(&self.directory)? {
            let path = path?.path();
            let Ok(written) = fs::metadata(&path).and_then(|meta| meta.modified()) else {
                continue;
            };
            let age = now.duration_since(written).unwrap_or_default();
            if path
                .extension()
                .is_some_and(|extension| extension == "json")
            {
                let file = path.with_extension("");
                let size = fs::metadata(&file).map_or(0, |meta| meta.len());
                icons.push((age, size, file));
            } else if age > STRAY_FOR && !about(&path).exists() {
                let _ = fs::remove_file(&path);
            }
        }
        icons.sort_unstable();
        let total: u64 = icons.iter().map(|(_, size, _)| size).sum();
        let most = if total > MAX_HELD { SWEPT_TO } else { MAX_HELD };
        self.held = 0;
        for (age, size, file) in icons {
            if age > UNUSED_FOR || self.held + size > most {
                let _ = fs::remove_file(about(&file));
                let _ = fs::remove_file(&file);
            } else {
                self.held += size;
            }
        }
        Ok(())
    }
}

fn about(file: &Path) -> PathBuf {
    file.with_added_extension("json")
}

fn write(file: &Path, entry: &Entry) -> Result<()> {
    let about = about(file);
    let entry = serde_json::to_vec(entry).expect("an entry has text keys");
    fs::write(&about, entry).map_err(Error::io(&about))
}

fn since_1970() -> Duration {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    now.unwrap_or_default()
}

fn expiry(headers: &HeaderMap) -> u64 {
    let mut fresh_for = FRESH_FOR.as_secs();
    let control = headers.get(CACHE_CONTROL);
    let control = control.and_then(|control| control.to_str().ok());
    let control = control.unwrap_or_default().to_ascii_lowercase();
    for directive in control.split(',').map(str::trim) {
        if directive == "no-cache" {
            fresh_for = 0;
            break;
        }
        let age = directive.strip_prefix("max-age=");
        fresh_for = age.and_then(|age| age.parse().ok()).unwrap_or(fresh_for);
    }
    since_1970().as_secs().saturating_add(fresh_for)
}

#[derive(Clone)]
struct Fetched {
    file: PathBuf,
    is_same: bool,
}

type Fetching = BoxFuture<'static, Answer<Fetched>>;

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "CachedIcon"))]
pub(crate) struct Cached {
    file: PathBuf,
    /// It can be shown, and `refresh` tells whether there is a newer one.
    stale: bool,
}

pub(crate) struct IconCache {
    icons: Arc<Worker<Icons>>,
    net: Net,
    turns: Semaphore,
    fetching: Mutex<HashMap<String, WeakShared<Fetching>>>,
}

impl IconCache {
    pub fn new(icons: Arc<Worker<Icons>>, net: Net) -> Arc<Self> {
        Arc::new(IconCache {
            icons,
            net,
            turns: Semaphore::new(AT_ONCE),
            fetching: Mutex::default(),
        })
    }

    pub async fn get(self: Arc<Self>, url: String) -> Answer<Cached> {
        let name = name(&url);
        if let Some(held) = self.icons.run(move |icons| Ok(icons.find(&name))).await? {
            let stale = held.is_stale();
            let file = held.file;
            return Ok(Cached { file, stale });
        }
        let file = self.fetch(url).await?.file;
        Ok(Cached { file, stale: false })
    }

    /// None where the one there is still is the one.
    pub async fn refresh(self: Arc<Self>, url: String) -> Answer<Option<PathBuf>> {
        let fetched = self.fetch(url).await?;
        Ok((!fetched.is_same).then_some(fetched.file))
    }

    /// One at a time for a URL, broken off when nobody waits for it any more. That
    /// is only when the engine closes, or the next could meet it in the same file.
    fn fetch(self: &Arc<Self>, url: String) -> Shared<Fetching> {
        let mut fetching = lock(&self.fetching);
        if let Some(going) = fetching.get(&url).and_then(WeakShared::upgrade) {
            return going;
        }
        let (cache, asked) = (self.clone(), url.clone());
        let going = async move {
            let fetched = cache.download(&asked).await;
            lock(&cache.fetching).remove(&asked);
            fetched
        };
        let going = going.boxed().shared();
        fetching.extend(going.downgrade().map(|going| (url, going)));
        going
    }

    async fn download(&self, url: &str) -> Answer<Fetched> {
        let _turn = self.turns.acquire().await.expect("never closed");
        let name = name(url);
        let prepared = {
            let name = name.clone();
            self.icons.run(move |icons| Ok(icons.prepare(&name)?))
        };
        let (held, part) = prepared.await?;
        let held = match held {
            // Another one who found it stale has asked since.
            Some(held) if !held.is_stale() => {
                let file = held.file;
                return Ok(Fetched {
                    file,
                    is_same: false,
                });
            }
            held => held.filter(|held| held.entry.etag.is_some()),
        };
        let etag = held.as_ref().and_then(|held| held.entry.etag.clone());
        let mut request = Request::new(Method::GET, url, Timeout::Whole(TIMEOUT));
        let etag = etag.map(|etag| ("if-none-match".to_owned(), etag));
        request.headers.extend(etag);
        let answer = self.net.download(request, &part, MAX_ICON).await?;
        if let (StatusCode::NOT_MODIFIED, Some(held)) = (answer.status, held) {
            let Held { file, mut entry } = held;
            entry.expires = expiry(&answer.headers);
            let renewed = self.icons.run(move |_| {
                write(&file, &entry)?;
                Ok(file)
            });
            let file = renewed.await?;
            return Ok(Fetched {
                file,
                is_same: true,
            });
        }
        // Another success, such as 206, has no icon or not the whole of one.
        if answer.status != StatusCode::OK {
            let _ = fs::remove_file(&part);
            return Err(answer.refused());
        }
        let headers = answer.headers;
        let store = move |icons: &mut Icons| Ok(icons.store(&name, &part, &headers)?);
        let file = self.icons.run(store).await?;
        Ok(Fetched {
            file,
            is_same: false,
        })
    }
}

/// The URL may hold a secret, and is not to be read from the file's name.
fn name(url: &str) -> String {
    files::hex(&Sha256::digest(url))
}

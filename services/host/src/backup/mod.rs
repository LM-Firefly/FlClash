//! A backup is a zip laid out like the data directory, of the rows, the
//! settings and the files that belong to them.

mod listing;
mod names;
pub(crate) mod sender;
pub(crate) mod web_dav;

use std::fs::{self, File, OpenOptions};
use std::future::Future;
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Weak};

use concord_proto::ApiError;
use serde::Deserialize;
use tokio::sync::watch;
use zip::write::SimpleFileOptions;
use zip::{ZipArchive, ZipWriter};

use crate::database::FILE;
use crate::files::{is_plain_name, resolve, Temporary, TEMP};
use crate::restore::{Restore, Source};
use crate::worker::closed;
use crate::{Error, Result};

pub(crate) const CONFIG: &str = "config.json";
/// `lib/providers/actions/backup.dart` names both limits to the user.
const MAX_FILES: usize = 4096;
const MAX_BYTES: u64 = 512 << 20;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Unpack {
    pub file: PathBuf,
    pub all: bool,
}

/// A free name in `temp/`. What is made there goes with this.
pub(crate) struct Scratch(Temporary);

impl Scratch {
    pub fn new(home: &Path) -> Self {
        let name = format!("backup{:016x}", rand::random::<u64>());
        Scratch(Temporary::new(home.join(TEMP).join(name)))
    }

    pub fn path(&self) -> &Path {
        &self.0
    }

    pub fn keep(self) -> PathBuf {
        self.0.keep()
    }

    pub fn restore(&self, all: bool) -> Restore {
        let name = self.0.file_name().unwrap_or_default().to_string_lossy();
        Restore {
            from: format!("{TEMP}/{name}"),
            source: Source::Archive { all },
            settings: None,
        }
    }
}

/// Told once whoever wanted a transfer no longer does.
pub(crate) struct Halt(watch::Receiver<bool>);

impl Halt {
    pub fn new() -> (watch::Sender<bool>, Self) {
        let (halts, halted) = watch::channel(false);
        (halts, Halt(halted))
    }

    pub fn is_asked(&self) -> bool {
        *self.0.borrow()
    }

    pub async fn unless<T>(
        &self,
        work: impl Future<Output = std::result::Result<T, ApiError>>,
    ) -> std::result::Result<T, ApiError> {
        let mut halted = self.0.clone();
        tokio::select! {
            biased;
            Ok(_) = halted.wait_for(|halted| *halted) => Err(ApiError::cancelled()),
            done = work => done,
        }
    }
}

/// Ends work on another thread once nobody waits for it any more.
pub(crate) struct Stop(Weak<()>);

impl Stop {
    pub fn new() -> (Arc<()>, Self) {
        let waiting = Arc::new(());
        let stop = Stop(Arc::downgrade(&waiting));
        (waiting, stop)
    }

    fn check(&self) -> Result<()> {
        match self.0.strong_count() {
            0 => Err(closed().into()),
            _ => Ok(()),
        }
    }
}

/// `copy` holds what `State::back_up` wrote, whose answer is `entries`.
pub(crate) fn pack(
    home: &Path,
    copy: &Scratch,
    entries: &[String],
    stop: &Stop,
) -> Result<Scratch> {
    let own = [CONFIG, FILE].map(|name| (name, copy.path().join(name)));
    let others = entries.iter().map(|entry| (&**entry, resolve(home, entry)));
    let found = own.into_iter().chain(others);
    let found: Vec<_> = found.filter(|(_, path)| path.is_file()).collect();
    if found.len() > MAX_FILES {
        return Err(too_many());
    }
    let archive = Scratch::new(home);
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let file = options.open(archive.path());
    let mut zip = ZipWriter::new(BufWriter::new(file.map_err(Error::io(archive.path()))?));
    let unwritten = |error: io::Error| Error::io(archive.path())(error);
    let mut left = MAX_BYTES;
    for (name, path) in found {
        let begun = zip.start_file(name, SimpleFileOptions::default());
        begun.map_err(|error| unwritten(error.into()))?;
        let mut file = File::open(&path).map_err(Error::io(&path))?;
        left -= copied(&mut file, &mut zip, left, stop).map_err(|broken| match broken {
            Broken::Read(error) => Error::io(&path)(error),
            Broken::Write(error) => unwritten(error),
            Broken::Longer => too_large(),
            Broken::Stopped(error) => error,
        })?;
    }
    let file = zip.finish().map_err(|error| unwritten(error.into()))?;
    file.into_inner()
        .map_err(|error| unwritten(error.into_error()))?;
    Ok(archive)
}

/// Nobody vouches for `archive`: what it says of itself is checked, and nothing
/// is written outside of what is answered.
pub(crate) fn unpack(home: &Path, archive: &Path, stop: &Stop) -> Result<Scratch> {
    let staging = Scratch::new(home);
    let file = File::open(archive).map_err(Error::io(archive))?;
    let invalid = |_| Error::InvalidBackup;
    let mut zip = ZipArchive::new(BufReader::new(file)).map_err(invalid)?;
    if zip.len() > MAX_FILES {
        return Err(too_many());
    }
    let mut declared = 0_u64;
    for index in 0..zip.len() {
        let entry = zip.by_index_raw(index).map_err(invalid)?;
        declared = declared.saturating_add(entry.size());
    }
    if declared > MAX_BYTES {
        return Err(too_large());
    }
    fs::create_dir_all(staging.path()).map_err(Error::io(staging.path()))?;
    for index in 0..zip.len() {
        let mut entry = zip.by_index(index).map_err(invalid)?;
        let path = place(staging.path(), entry.name()).filter(|_| entry.is_file());
        let Some(path) = path else {
            continue;
        };
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(Error::io(parent))?;
        }
        let mut file = File::create(&path).map_err(Error::io(&path))?;
        let size = entry.size();
        copied(&mut entry, &mut file, size, stop).map_err(|broken| match broken {
            Broken::Read(_) | Broken::Longer => Error::InvalidBackup,
            Broken::Write(error) => Error::io(&path)(error),
            Broken::Stopped(error) => error,
        })?;
    }
    Ok(staging)
}

/// None for a name that leads out of `staging`.
fn place(staging: &Path, name: &str) -> Option<PathBuf> {
    let name = name.replace('\\', "/");
    let parts: Vec<_> = name.split('/').filter(|part| *part != ".").collect();
    let stays = !parts.is_empty() && parts.iter().all(|part| is_plain_name(part));
    stays.then(|| resolve(staging, &parts.join("/")))
}

enum Broken {
    Read(io::Error),
    Write(io::Error),
    Longer,
    Stopped(Error),
}

fn copied(
    from: &mut impl Read,
    to: &mut impl Write,
    most: u64,
    stop: &Stop,
) -> std::result::Result<u64, Broken> {
    let mut piece = vec![0; 64 * 1024];
    let mut count = 0;
    loop {
        stop.check().map_err(Broken::Stopped)?;
        let read = match from.read(&mut piece) {
            Ok(0) => return Ok(count),
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            read => read.map_err(Broken::Read)?,
        };
        count += read as u64;
        if count > most {
            return Err(Broken::Longer);
        }
        to.write_all(&piece[..read]).map_err(Broken::Write)?;
    }
}

fn too_many() -> Error {
    let message = format!("more than {MAX_FILES} files");
    ApiError::rejected_because("backup_too_many_files", message).into()
}

pub(crate) fn too_large() -> Error {
    let message = format!("more than {MAX_BYTES} bytes");
    ApiError::rejected_because("backup_too_large", message).into()
}

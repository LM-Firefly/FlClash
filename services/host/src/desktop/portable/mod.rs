//! The data of the Windows zip, which lies beside the program.

#[cfg(windows)]
mod windows;

use std::fs::{self, File};
use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};

#[cfg(windows)]
use door::resident::former;
pub(crate) use door::resident::FOLDER;
use door::resident::{Directories, Fault, Refusal};

use crate::{database, files, Error, Result};

#[cfg(windows)]
use windows::create_like;
#[cfg(windows)]
pub(super) use windows::{is_elevated, is_own};

pub(crate) const LOCK: &str = "FlClash.lock";
const SETTINGS: &str = "shared_preferences.json";
/// `accepted` is the Core's last apply, which names files by their whole path.
const NOT_COPIED: [&str; 7] = [
    LOCK,
    "host.json",
    files::TEMP,
    "database.sqlite-shm",
    "usage.sqlite-shm",
    "accepted.json",
    "accepted",
];

pub struct Portable {
    pub data: PathBuf,
    pub cache: PathBuf,
    _locks: Vec<File>,
}

fn refused(fault: Fault, error: Error) -> Refusal {
    Refusal {
        fault: Some(fault),
        reason: error.to_string(),
    }
}

pub fn open(programs: &Path, copies: &dyn Fn()) -> std::result::Result<Option<Portable>, Refusal> {
    door::resident::portable(programs)
        .map(|folder| open_in(&folder, former().as_deref(), copies))
        .transpose()
}

#[cfg(not(windows))]
fn former() -> Option<PathBuf> {
    None
}

/// Takes over what is in `former` the first time, and leaves it as it is.
pub(super) fn open_in(
    folder: &Path,
    former: Option<&Path>,
    copies: &dyn Fn(),
) -> std::result::Result<Portable, Refusal> {
    let lock = folder.join(LOCK);
    let mut options = File::options();
    options.write(true).create(true).truncate(false);
    let held = options.open(&lock).and_then(claim);
    let held = held.map_err(|error| {
        let fault = match error.kind() {
            ErrorKind::WouldBlock => Fault::InUse,
            _ => Fault::NotWritable,
        };
        refused(fault, Error::io(&lock)(error))
    });
    let mut locks = vec![held?];
    if let Some(former) = former {
        let lock = former.join(LOCK);
        match File::open(&lock).and_then(claim) {
            Ok(held) => locks.push(held),
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(error) => return Err(refused(Fault::InUse, Error::io(&lock)(error))),
        }
    }

    let Directories { data, cache } = Directories::within(folder);
    let is_used = |former: &&Path| {
        let mut names = [database::FILE, SETTINGS].iter();
        names.any(|name| former.join(name).is_file())
    };
    if let (false, Some(former)) = (data.is_dir(), former.filter(is_used)) {
        copies();
        copy(former, folder, &data).map_err(|error| refused(Fault::NotCopied, error))?;
    }
    for directory in [&data.join(files::TEMP), &cache] {
        let made = fs::create_dir_all(directory).map_err(Error::io(directory));
        made.map_err(|error| refused(Fault::NotWritable, error))?;
    }
    Ok(Portable {
        data,
        cache,
        _locks: locks,
    })
}

fn claim(file: File) -> io::Result<File> {
    file.try_lock()?;
    Ok(file)
}

/// `data` is there only once all of it is.
fn copy(former: &Path, folder: &Path, data: &Path) -> Result<()> {
    let staged = folder.join("user.tmp");
    let copied = files::remove(&staged)
        .and_then(|()| copy_tree(former, &staged, &NOT_COPIED))
        .and_then(|()| files::rename(&staged, data).map_err(Error::io(data)));
    if copied.is_err() {
        let _ = files::remove(&staged);
    }
    copied
}

fn copy_tree(from: &Path, to: &Path, skipped: &[&str]) -> Result<()> {
    fs::create_dir(to).map_err(Error::io(to))?;
    for entry in fs::read_dir(from).map_err(Error::io(from))? {
        let name = entry.map_err(Error::io(from))?.file_name();
        if skipped
            .iter()
            .any(|skipped| name.eq_ignore_ascii_case(skipped))
        {
            continue;
        }
        let (source, target) = (from.join(&name), to.join(&name));
        if source.is_dir() {
            copy_tree(&source, &target, &[])?;
        } else {
            copy_file(&source, &target).map_err(Error::io(&source))?;
        }
    }
    Ok(())
}

/// Keeps the time, by which the Core judges whether a download is due.
fn copy_file(from: &Path, to: &Path) -> io::Result<()> {
    files::step()?;
    let mut source = File::open(from)?;
    let mut target = create_like(&source, to)?;
    io::copy(&mut source, &mut target)?;
    target.set_modified(source.metadata()?.modified()?)?;
    target.sync_all()
}

#[cfg(not(windows))]
fn create_like(_: &File, to: &Path) -> io::Result<File> {
    File::create_new(to)
}

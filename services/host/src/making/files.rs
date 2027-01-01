//! What a recipe is made with: its files, the scripts' outputs and their log.

use std::cell::RefCell;
use std::fs::File;
use std::io::{self, Read};
use std::path::{absolute, Path, PathBuf};
use std::rc::Rc;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_compose::{Console, Host, Level};
use concord_proto::ApiError;
use sha2::{Digest, Sha256};

use crate::fetch::LARGEST;
use crate::files::{hex, resolve, write_private};
use crate::recipe::HostFacts;
use crate::worker::closed;

#[cfg(test)]
type Hook = Box<dyn FnOnce() + Send>;

/// Ended before the data is erased: a config still being made then is written
/// nowhere, as it would bring the nodes' passwords back.
#[derive(Clone, Default)]
pub(crate) struct Writes {
    ended: Arc<Mutex<bool>>,
    #[cfg(test)]
    pub(crate) before: Arc<Mutex<Option<Hook>>>,
}

impl Writes {
    pub fn end(&self) {
        *lock(&self.ended) = true;
    }

    pub(super) fn private(&self, path: &Path, text: &str) -> Result<(), ApiError> {
        #[cfg(test)]
        if let Some(before) = lock(&self.before).take() {
            before();
        }
        let ended = lock(&self.ended);
        if *ended {
            return Err(closed());
        }
        Ok(write_private(path, text.as_bytes())?)
    }
}

pub(crate) struct Files<'a> {
    pub host: &'a HostFacts,
    build: String,
    said: Rc<RefCell<Vec<String>>>,
    /// An output that is not on the disk, so that no script runs twice for one config.
    spare: RefCell<Option<(String, String)>>,
    /// Of a config that may never be stored, and has its outputs kept nowhere.
    is_trial: bool,
}

impl<'a> Files<'a> {
    pub fn of(host: &'a HostFacts) -> Self {
        Files {
            host,
            build: format!("{} {}", concord_common::VERSION, host.build),
            said: Rc::default(),
            spare: RefCell::default(),
            is_trial: false,
        }
    }

    pub fn of_trial(host: &'a HostFacts) -> Self {
        Files {
            is_trial: true,
            ..Files::of(host)
        }
    }

    pub fn said(&self) -> Vec<String> {
        self.said.take()
    }

    /// Also behind a link, only what is in the app's directory.
    pub(super) fn open(&self, path: &Path) -> io::Result<Vec<u8>> {
        let [home, path] = placed([&self.host.home, path], Path::canonicalize)?;
        if !path.starts_with(home) || !path.symlink_metadata()?.is_file() {
            let outside = "not a file of the app's directory";
            return Err(io::Error::new(io::ErrorKind::PermissionDenied, outside));
        }
        let mut bytes = vec![];
        File::open(path)?
            .take(LARGEST + 1)
            .read_to_end(&mut bytes)?;
        if bytes.len() as u64 > LARGEST {
            let size = LARGEST >> 20;
            return Err(io::Error::other(format!("larger than {size} MiB")));
        }
        Ok(bytes)
    }

    pub(super) fn slot(&self, slot: &str) -> PathBuf {
        resolve(&self.host.home, slot)
    }
}

fn placed(
    paths: [&Path; 2],
    canonicalize: impl Fn(&Path) -> io::Result<PathBuf>,
) -> io::Result<[PathBuf; 2]> {
    match paths.map(canonicalize) {
        // Some disks on Windows tell no final path.
        [Err(error), Err(_)] if cfg!(windows) && error.kind() != io::ErrorKind::NotFound => {
            let [home, path] = paths.map(absolute);
            Ok([home?, path?])
        }
        [home, path] => Ok([home?, path?]),
    }
}

impl Host for Files<'_> {
    fn read(&self, path: &str) -> io::Result<Vec<u8>> {
        self.open(Path::new(path))
    }

    fn kept(&self, slot: &str) -> Option<Vec<u8>> {
        let spare = self.spare.borrow();
        match spare.as_ref().filter(|(of, _)| of == slot) {
            Some((_, text)) => Some(text.clone().into_bytes()),
            None => self.open(&self.slot(slot)).ok(),
        }
    }

    fn keep(&self, slot: &str, text: &str) {
        if !self.is_trial {
            let Err(error) = self.host.writes.private(&self.slot(slot), text) else {
                return;
            };
            let line = format!("the script's output was not kept: {error}");
            self.said.borrow_mut().push(line);
        }
        *self.spare.borrow_mut() = Some((slot.to_owned(), text.to_owned()));
    }

    fn build(&self) -> &str {
        &self.build
    }

    fn console(&self, script: &str) -> Console {
        let (name, said) = (script.to_owned(), self.said.clone());
        Box::new(move |level, line| {
            let level = match level {
                Level::Debug => "debug",
                Level::Info => "info",
                Level::Warn => "warn",
                Level::Error => "error",
            };
            let line = format!("[profile script] {name}: {level}: {line}");
            said.borrow_mut().push(line);
        })
    }
}

pub(crate) fn digest_of(path: &Path) -> io::Result<String> {
    let mut hasher = Sha256::new();
    let mut file = File::open(path)?;
    let mut part = vec![0; 64 << 10];
    loop {
        match file.read(&mut part)? {
            0 => return Ok(hex(&hasher.finalize())),
            read => hasher.update(&part[..read]),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_disk_that_tells_no_final_path_is_read_on_windows() {
        let paths = [Path::new("home"), Path::new("home/file")];
        let expected = paths.map(|path| absolute(path).unwrap());
        let unsupported = |_: &Path| Err(io::Error::from_raw_os_error(1));
        let found = placed(paths, unsupported);
        assert_eq!(found.ok(), cfg!(windows).then_some(expected));
        let gone = |_: &Path| Err(io::ErrorKind::NotFound.into());
        assert!(placed(paths, gone).is_err());
    }
}

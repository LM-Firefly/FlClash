use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::Duration;

use concord_ipc::{dial, initiate, AuthError, FramedChannel, Socket, Token};
use serde::{Deserialize, Serialize};
use tokio::time::sleep;

use super::FOLDER;

const FILE: &str = "host.json";
const BUSY_CHECKED_EVERY: Duration = Duration::from_millis(5);

/// How to reach a host, which only its user may read.
#[derive(Clone, PartialEq, Serialize, Deserialize)]
pub struct Door {
    pub address: String,
    pub token: String,
    pub build: String,
    pub programs: PathBuf,
    pub portable: Option<Directories>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Directories {
    pub data: PathBuf,
    pub cache: PathBuf,
}

impl Directories {
    pub fn within(folder: &Path) -> Self {
        let [data, cache] = ["user", "cache"].map(|name| folder.join(name));
        Directories { data, cache }
    }
}

pub fn own(programs: &Path) -> PathBuf {
    fs::canonicalize(programs).unwrap_or_else(|_| programs.into())
}

impl Door {
    pub fn path(data: &Path) -> PathBuf {
        data.join(FILE)
    }

    /// Apps in other places have `data` too, and an AppImage is mounted anew each time.
    /// Without `data` only beside the programs.
    pub fn find<'a>(programs: &Path, data: impl Into<Option<&'a Path>>) -> Option<(Self, PathBuf)> {
        let is_own = |door: &Door| !cfg!(windows) || door.programs == own(programs);
        let data = data.into().map(PathBuf::from);
        [Some(programs.join(FOLDER)), data]
            .into_iter()
            .flatten()
            .find_map(|at| Some((Door::read(&at).filter(is_own)?, at)))
    }

    pub(super) fn read(data: &Path) -> Option<Self> {
        serde_json::from_slice(&fs::read(Door::path(data)).ok()?).ok()
    }

    pub fn token(&self) -> io::Result<Token> {
        Token::parse(&self.token).map_err(io::Error::other)
    }

    /// Late where whoever is there does not go on.
    pub async fn enter(&self) -> io::Result<FramedChannel<Socket>> {
        let mut socket = loop {
            match dial(&self.address).await {
                Err(error) if is_busy(&error) => sleep(BUSY_CHECKED_EVERY).await,
                socket => break socket?,
            }
        };
        let proven = initiate(&mut socket, &self.token()?).await;
        proven.map_err(|error| match error {
            AuthError::Timeout => io::ErrorKind::TimedOut.into(),
            error => io::Error::other(error),
        })?;
        Ok(FramedChannel::host(socket))
    }
}

/// `ERROR_PIPE_BUSY`: it is there, with no free end just now.
fn is_busy(error: &io::Error) -> bool {
    cfg!(windows) && error.raw_os_error() == Some(231)
}

#[cfg(target_os = "macos")]
mod bundle;
mod client;
mod door;
#[cfg(windows)]
mod windows;

use std::io;
use std::path::{Path, PathBuf};
use std::process::ExitStatus;
use std::time::Duration;

use serde::{Deserialize, Serialize};

use crate::{Device, Home};
#[cfg(target_os = "macos")]
pub use bundle::Bundle;
pub use client::{ask_to_quit, make_way, Builds, Link};
pub use door::{own, Directories, Door};
#[cfg(windows)]
pub use windows::{former, known_folder};

/// The data of the Windows zip, beside the programs.
pub const FOLDER: &str = "portable";

/// None where the app keeps its data in the system's directories.
pub fn portable(programs: &Path) -> Option<PathBuf> {
    Some(programs.join(FOLDER)).filter(|folder| cfg!(windows) && folder.is_dir())
}

/// From when a host is to quit until it has ended.
pub const ENDS_WITHIN: Duration = Duration::from_secs(13);

#[derive(Serialize, Deserialize)]
pub struct Given {
    pub home: Home,
    pub version: String,
    pub app: PathBuf,
    pub programs: PathBuf,
    /// None for one that runs no Core, which can still erase.
    pub device: Option<Device>,
    build: String,
    resumes: bool,
}

impl Given {
    pub fn new(
        home: Home,
        version: String,
        app: PathBuf,
        programs: PathBuf,
        device: Option<Device>,
    ) -> Self {
        Given {
            home,
            version,
            app,
            programs,
            device,
            build: String::new(),
            resumes: false,
        }
    }

    pub fn build(&self) -> &str {
        &self.build
    }

    pub fn resumes(&self) -> bool {
        self.resumes
    }
}

/// The code of the process that could not start for it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Fault {
    /// Or it cannot be told whether another FlClash runs.
    InUse = 3,
    NotWritable = 4,
    NotCopied = 5,
    /// The program is not in an app of FlClash, or was given the data of another.
    NotItsApp = 6,
}

impl Fault {
    fn of(status: ExitStatus) -> Option<Self> {
        let all = [
            Fault::InUse,
            Fault::NotWritable,
            Fault::NotCopied,
            Fault::NotItsApp,
        ];
        all.into_iter()
            .find(|fault| status.code() == Some(*fault as i32))
    }
}

#[derive(Debug)]
pub struct Refusal {
    pub fault: Option<Fault>,
    pub reason: String,
}

impl From<io::Error> for Refusal {
    fn from(error: io::Error) -> Self {
        Refusal {
            fault: None,
            reason: error.to_string(),
        }
    }
}

/// Told without making them, as `path_provider` does.
#[cfg(windows)]
pub fn system_home() -> Option<Home> {
    let data = windows::former()?;
    Some(Home {
        files: data.clone(),
        data,
        cache: windows::former_cache()?,
    })
}

#[cfg(unix)]
pub fn system_home() -> Option<Home> {
    None
}

/// Where an app in the system's directories has its data, by the rules of
/// `path_provider`.
#[cfg(windows)]
pub fn data_directory() -> Option<PathBuf> {
    windows::former()
}

#[cfg(target_os = "linux")]
pub fn data_directory() -> Option<PathBuf> {
    let set = std::env::var_os("XDG_DATA_HOME").filter(|set| !set.is_empty());
    let own = || Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share"));
    let all = set.map(PathBuf::from).or_else(own)?;
    let names = ["com.follow.clash", "FlClash"];
    names
        .iter()
        .map(|name| all.join(name))
        .find(|data| data.is_dir())
}

#[cfg(target_os = "macos")]
pub fn data_directory() -> Option<PathBuf> {
    Bundle::around(&std::env::current_exe().ok()?)?.data()
}

fn program(programs: &Path) -> PathBuf {
    #[cfg(target_os = "macos")]
    let programs = &programs.with_file_name("Library/LoginItems/FlClashHost.app/Contents/MacOS");
    match cfg!(windows) {
        // As the installers of released versions end it, by its name.
        true => programs.join("host").join("FlClash.exe"),
        false => programs.join("FlClashHost"),
    }
}

/// Of the app that `program`, a host's, comes with.
pub fn own_programs(program: &Path) -> Option<PathBuf> {
    #[cfg(target_os = "macos")]
    return Some(Bundle::around(program)?.programs());
    #[cfg(not(target_os = "macos"))]
    program
        .ancestors()
        .nth(if cfg!(windows) { 2 } else { 1 })
        .map(Path::to_owned)
}

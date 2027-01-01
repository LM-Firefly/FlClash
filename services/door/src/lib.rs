//! The way to the host in its own process, for whoever is to reach it.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

#[cfg(any(
    windows,
    target_os = "macos",
    all(target_os = "linux", not(target_env = "ohos"))
))]
pub mod resident;

/// Two directories on iOS and HarmonyOS, whose tunnel reads `files` itself.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Home {
    pub data: PathBuf,
    pub files: PathBuf,
    /// Of what can be downloaded again, which the system may empty.
    pub cache: PathBuf,
}

/// What the Core and its config depend on besides the state.
#[derive(Serialize, Deserialize)]
pub struct Device {
    pub os: String,
    pub developer_build: bool,
    /// Has the Core take calls that are for debugging.
    pub debug: bool,
    pub user_agent: String,
    /// What the user calls this device, the best first.
    pub device_names: Vec<String>,
    pub language: String,
    pub system_version: String,
    pub sdk_int: Option<u32>,
    /// The name the app's own connections have in what was used.
    pub own_app: String,
    /// Where a Core this host does not start leaves what it counted.
    pub kept_usage: Option<PathBuf>,
    /// Where Android's download manager can leave an update of the app.
    pub updates: Option<PathBuf>,
    /// The certificates the app brings along, in PEM.
    pub roots: String,
}

/// What the app last had its host run with, kept in `Home::data` for whoever starts one without it.
#[derive(Serialize, Deserialize)]
pub struct Launch {
    pub version: String,
    pub home: Home,
    pub device: Device,
}

impl Launch {
    pub const FILE: &str = "launch.json";
}

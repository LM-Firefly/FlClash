#[cfg(any(windows, test))]
#[cfg_attr(not(windows), allow(dead_code))]
mod entries;
#[cfg(any(target_os = "linux", all(test, unix)))]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
use linux as platform;
#[cfg(any(target_os = "linux", all(test, unix)))]
#[cfg_attr(not(target_os = "linux"), allow(unused_imports))]
pub(super) use linux::quoted;
#[cfg(target_os = "macos")]
use macos as platform;
#[cfg(windows)]
use windows as platform;

#[cfg_attr(target_os = "macos", allow(dead_code))]
const AT_LOGIN: &str = "--login";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[cfg_attr(target_os = "macos", allow(dead_code))]
pub enum LoginItem {
    #[default]
    Absent,
    Stale,
    /// By the user, in the system.
    Off,
    On,
}

/// What starts the app again from outside this process.
#[cfg(any(not(target_os = "macos"), test))]
pub fn started(executable: &str) -> String {
    #[cfg(target_os = "linux")]
    return linux::started(executable);
    #[cfg(not(target_os = "linux"))]
    executable.to_owned()
}

pub fn can_autostart() -> bool {
    #[cfg(target_os = "macos")]
    return macos::can_autostart();
    #[cfg(not(target_os = "macos"))]
    true
}

pub fn login_item(id: &str, executable: &str) -> LoginItem {
    platform::login_item(id, executable)
}

pub fn repoint_autostart(id: &str, executable: &str) {
    platform::repoint_autostart(id, executable);
}

pub fn set_autostart(id: &str, executable: &str, enabled: bool) {
    platform::set_autostart(id, executable, enabled);
}

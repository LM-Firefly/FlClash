use std::io;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::ExitStatus;

use tokio::net::UnixStream;

use super::System;
use crate::desktop::platform::{Means, Places, Platform, Unix};

pub(super) type HelperStream = UnixStream;

const HELPER_SOCKET: &str = env!("HELPER_SOCKET_PATH");
const HELPER_UNIT: &str = env!("HELPER_UNIT_PATH");

pub(super) fn means(_: &Places, _: &Path) -> Means {
    if cfg!(target_os = "macos") {
        Means::Setuid(Unix::MacOs)
    } else if std::env::var_os("APPIMAGE").is_some() {
        Means::Unavailable
    } else if Path::new("/run/systemd/system").is_dir() {
        Means::Helper
    } else {
        Means::Setuid(Unix::Linux)
    }
}

pub(super) fn installed_helper(packaged: &Path) -> PathBuf {
    packaged.to_owned()
}

pub(super) fn address(id: &str) -> String {
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_default();
    let folder = env!("HELPER_CORE_DIRECTORY");
    format!("{}/{folder}/{id}.sock", base(&runtime))
}

fn base(runtime: &str) -> String {
    let is_id = |id: &str| matches!(id.len(), 1..=10) && id.bytes().all(|b| b.is_ascii_digit());
    let usable = match cfg!(target_os = "macos") {
        true => !runtime.is_empty(),
        false => runtime.strip_prefix("/run/user/").is_some_and(is_id),
    };
    if usable {
        return runtime.into();
    }
    match cfg!(target_os = "macos") {
        true => {
            let temp = std::env::temp_dir();
            temp.to_string_lossy().trim_end_matches('/').into()
        }
        false => "/tmp".into(),
    }
}

/// A logout sends SIGTERM to what is left of an app that has ended, and this
/// program and what it starts count as that of the app which started it.
#[cfg(target_os = "macos")]
pub(super) fn outlast_logout(command: &mut tokio::process::Command) {
    let ignore = || {
        // SAFETY: `signal` is async-signal-safe, and `SIG_IGN` runs no code.
        match unsafe { libc::signal(libc::SIGTERM, libc::SIG_IGN) } {
            libc::SIG_ERR => Err(io::Error::last_os_error()),
            _ => Ok(()),
        }
    };
    // SAFETY: `ignore` neither allocates nor takes a lock.
    unsafe { command.pre_exec(ignore) };
}

/// This program goes without them, which what it starts would inherit.
#[cfg(target_os = "linux")]
pub(super) fn allow_huge_pages(command: &mut tokio::process::Command) {
    let allow = || {
        // SAFETY: it takes plain integers. Without it the app only runs slower.
        unsafe { libc::prctl(libc::PR_SET_THP_DISABLE, 0, 0, 0, 0) };
        Ok(())
    };
    // SAFETY: `allow` neither allocates nor takes a lock.
    unsafe { command.pre_exec(allow) };
}

pub(super) async fn dial_helper() -> io::Result<HelperStream> {
    match cfg!(target_os = "macos") {
        true => Err(io::ErrorKind::Unsupported.into()),
        false => UnixStream::connect(HELPER_SOCKET).await,
    }
}

pub(super) async fn is_alive(system: &System, pid: u32) -> bool {
    let state = if cfg!(target_os = "macos") {
        let id = pid.to_string();
        let found = system.run("ps", &["-o", "stat=", "-p", &id], None).await;
        found.map(|found| found.stdout)
    } else {
        let stat = std::fs::read_to_string(format!("/proc/{pid}/stat"));
        let state = stat.map(|stat| match stat.rsplit_once(')') {
            Some((_, rest)) => rest.to_owned(),
            None => stat,
        });
        match state {
            Err(error) if error.kind() == io::ErrorKind::NotFound => return false,
            state => state,
        }
    };
    // What cannot be found out counts as alive.
    state.map_or(true, |state| {
        !matches!(state.trim().chars().next(), None | Some('Z' | 'X'))
    })
}

pub(super) fn helper_installed(_: &Path) -> bool {
    cfg!(target_os = "linux") && Path::new(HELPER_UNIT).exists()
}

/// Whether the installed Helper is still to be started with the system.
pub(super) async fn services_starting(system: &System) -> bool {
    if !system.helper_installed() || Path::new(HELPER_SOCKET).exists() {
        return false;
    }
    let state = system.run("systemctl", &["is-system-running"], None).await;
    state.is_ok_and(|state| ["starting", "initializing"].contains(&state.stdout.trim()))
}

pub(super) async fn install_helper(_: PathBuf) -> bool {
    false
}

pub(super) async fn start_elevated(_: PathBuf, _: String) -> bool {
    false
}

pub(super) fn signal(status: ExitStatus) -> Option<i32> {
    status.signal()
}

#[cfg(test)]
mod tests {
    use super::base;

    #[test]
    fn only_a_users_own_runtime_directory_is_used() {
        let system = std::env::temp_dir();
        let system = system.to_str().unwrap().trim_end_matches('/');
        for (runtime, on_linux, on_macos) in [
            ("/run/user/1000", "/run/user/1000", "/run/user/1000"),
            ("/run/user/", "/tmp", "/run/user/"),
            ("/run/user/12345678901", "/tmp", "/run/user/12345678901"),
            ("/run/user/1000/other", "/tmp", "/run/user/1000/other"),
            ("", "/tmp", system),
        ] {
            let expected = if cfg!(target_os = "macos") {
                on_macos
            } else {
                on_linux
            };
            assert_eq!(base(runtime), expected);
        }
    }
}

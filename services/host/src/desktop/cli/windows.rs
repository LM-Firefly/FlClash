use std::io::{self, ErrorKind};
use std::path::Path;
use std::ptr::null_mut;

use windows_sys::Win32::System::Registry::{HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, REG_EXPAND_SZ};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    SendMessageTimeoutW, HWND_BROADCAST, SMTO_ABORTIFHUNG, WM_SETTINGCHANGE,
};

use super::path::{lists, with, without};
use super::{CliInstall, CliState, CliStep};
use crate::desktop::registry::{wide, Key};

const MACHINE: &str = r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment";
const USER: &str = "Environment";
const PATH: &str = "Path";
/// Of each window that does not answer.
const TOLD_WITHIN_MS: u32 = 1000;

pub(super) fn take(programs: &Path, step: CliStep) -> io::Result<CliInstall> {
    let directory = programs.join("bin");
    let path = directory.join("flc.exe");
    let is_there = path.is_file();
    let directory = directory.to_str().ok_or(ErrorKind::InvalidFilename)?;
    let install = |state| CliInstall {
        state,
        path: path.to_string_lossy().into_owned(),
        unlisted: false,
    };
    let machine = Key::open(HKEY_LOCAL_MACHINE, MACHINE).ok_or(ErrorKind::NotFound)?;
    if machine
        .unexpanded(PATH)?
        .is_some_and(|(_, path)| lists(&path, directory))
    {
        return Ok(install(CliState::Packaged));
    }
    let user = match step {
        CliStep::Check => Key::open(HKEY_CURRENT_USER, USER),
        _ => Key::open_writable(HKEY_CURRENT_USER, USER),
    };
    let user = user.ok_or(ErrorKind::PermissionDenied)?;
    let held = user.unexpanded(PATH)?;
    let (kind, held) = held.unwrap_or((REG_EXPAND_SZ, String::new()));
    let is_listed = lists(&held, directory);
    let changed = match step {
        CliStep::Install if !is_listed => {
            if !is_there {
                return Err(io::Error::other(format!("{} is missing", path.display())));
            }
            if directory.contains([';', '%']) {
                let why = format!("PATH cannot have {directory}, for its ; or %");
                return Err(io::Error::other(why));
            }
            with(&held, directory)
        }
        CliStep::Remove if is_listed => without(&held, directory),
        _ if is_listed => return Ok(install(CliState::Installed)),
        _ => return Ok(install(CliState::Absent)),
    };
    if !user.set_text(PATH, kind, &changed) {
        return Err(io::Error::other("the PATH of the user was not written"));
    }
    tell();
    Ok(install(match step {
        CliStep::Install => CliState::Installed,
        _ => CliState::Absent,
    }))
}

/// Has the shell take the new PATH, which the terminals it opens from now on get.
fn tell() {
    let what = wide(USER);
    // SAFETY: `what` is NUL-terminated and outlives the call, and no result is asked for.
    unsafe {
        SendMessageTimeoutW(
            HWND_BROADCAST,
            WM_SETTINGCHANGE,
            0,
            what.as_ptr() as isize,
            SMTO_ABORTIFHUNG,
            TOLD_WITHIN_MS,
            null_mut(),
        );
    }
}

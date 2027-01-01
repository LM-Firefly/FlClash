use std::io;
use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::path::{Path, PathBuf};
use std::process::ExitStatus;
use std::ptr::null;

use door::resident::known_folder;
use tokio::net::TcpStream;
use tokio::task::spawn_blocking;
use windows_sys::Win32::Foundation::{
    CloseHandle, GetLastError, ERROR_INVALID_PARAMETER, STILL_ACTIVE,
};
use windows_sys::Win32::System::Com::{
    CoInitializeEx, CoUninitialize, COINIT_APARTMENTTHREADED, COINIT_DISABLE_OLE1DDE,
};
use windows_sys::Win32::System::Registry::HKEY_LOCAL_MACHINE;
use windows_sys::Win32::System::Threading::{
    GetExitCodeProcess, OpenProcess, WaitForSingleObject, PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows_sys::Win32::UI::Shell::{
    FOLDERID_ProgramFiles, ShellExecuteExW, SEE_MASK_FLAG_NO_UI, SEE_MASK_NOASYNC,
    SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{SHOW_WINDOW_CMD, SW_HIDE, SW_SHOWNORMAL};

use super::System;
use crate::desktop::helper::is_same_path;
use crate::desktop::platform::{Means, Places};
use crate::desktop::portable;
use crate::desktop::registry::{wide, Key};

pub(super) type HelperStream = TcpStream;

const SERVICE: &str = concat!(
    r"SYSTEM\CurrentControlSet\Services\",
    env!("HELPER_SERVICE_NAME")
);
const SERVICE_DISABLED: u32 = 4;
const INSTALLED_WITHIN_MS: u32 = 12_000;

pub(super) fn means(places: &Places, data: &Path) -> Means {
    let programs = places.app.parent();
    let is_portable =
        programs.is_some_and(|programs| data.starts_with(programs.join(portable::FOLDER)));
    match is_portable && !portable::is_own(data) {
        true => Means::Direct {
            elevated: portable::is_elevated(),
        },
        false => Means::Helper,
    }
}

pub(super) fn installed_helper(_: &Path) -> PathBuf {
    let programs = known_folder(&FOLDERID_ProgramFiles).unwrap_or_default();
    let name = env!("HELPER_SERVICE_NAME");
    programs.join(name).join(format!("{name}.exe"))
}

pub(super) fn address(id: &str) -> String {
    format!("{}{id}", env!("HELPER_CORE_PIPE"))
}

pub(super) async fn dial_helper() -> io::Result<HelperStream> {
    let key = Key::open(HKEY_LOCAL_MACHINE, env!("HELPER_PORT_KEY"));
    let port = key.and_then(|key| key.dword(env!("HELPER_PORT_VALUE")));
    let port: Option<u16> = port.and_then(|port| port.try_into().ok());
    TcpStream::connect(("127.0.0.1", port.ok_or(io::ErrorKind::NotFound)?)).await
}

/// A Core the Helper started is another user's, which is no reason to miss it.
pub(super) async fn is_alive(_: &System, pid: u32) -> bool {
    // SAFETY: the handle is this function's own and is closed once.
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if process.is_null() {
            return GetLastError() != ERROR_INVALID_PARAMETER;
        }
        let mut code = 0;
        let told = GetExitCodeProcess(process, &mut code) != 0;
        CloseHandle(process);
        !told || code == STILL_ACTIVE as u32
    }
}

/// Not whether it runs. One that cannot be read or is being deleted is none.
pub(super) fn helper_installed(helper: &Path) -> bool {
    let Some(service) = Key::open(HKEY_LOCAL_MACHINE, SERVICE) else {
        return false;
    };
    let command = service.unexpanded("ImagePath").ok().flatten();
    let starts = service.dword("Start");
    starts.is_some_and(|start| start != SERVICE_DISABLED)
        && service.dword("DeleteFlag") != Some(1)
        && command.is_none_or(|(_, command)| runs(&command, helper))
}

/// Older builds ran the packaged Helper itself, or named no owner.
fn runs(command: &str, helper: &Path) -> bool {
    let Some((program, owner)) = command.trim().split_once(" --owner-sid ") else {
        return false;
    };
    let program = program.trim_end();
    let quoted = program
        .strip_prefix('"')
        .and_then(|program| program.strip_suffix('"'));
    let is_bare = |text: &str| !text.contains(|c: char| c == '"' || c.is_whitespace());
    let owner = owner.trim_start();
    let named = match quoted {
        Some(program) => !program.contains('"'),
        None => is_bare(program),
    };
    named
        && !owner.is_empty()
        && is_bare(owner)
        && is_same_path(Path::new(quoted.unwrap_or(program)), helper)
}

pub(super) async fn services_starting(_: &System) -> bool {
    false
}

/// The installer may be another administrator, so it is told whose app this is.
pub(super) async fn install_helper(helper: PathBuf) -> bool {
    let arguments = format!("install --owner-pid {}", std::process::id());
    let ended = spawn_blocking(move || {
        let installer = launch_elevated(&helper, &arguments, SW_HIDE)?;
        installer.map_or(Some(0), |installer| ended(&installer))
    });
    let ended = ended.await;
    matches!(ended, Ok(Some(code)) if code == 0 || code == STILL_ACTIVE as u32)
}

pub(super) async fn start_elevated(program: PathBuf, arguments: String) -> bool {
    let start = move || launch_elevated(&program, &arguments, SW_SHOWNORMAL).is_some();
    spawn_blocking(start).await.unwrap_or(false)
}

fn launch_elevated(
    program: &Path,
    arguments: &str,
    shows: SHOW_WINDOW_CMD,
) -> Option<Option<OwnedHandle>> {
    let program = wide(&program.to_string_lossy());
    let (verb, arguments) = (wide("runas"), wide(arguments));
    let mut call = SHELLEXECUTEINFOW {
        cbSize: size_of::<SHELLEXECUTEINFOW>() as u32,
        fMask: SEE_MASK_FLAG_NO_UI | SEE_MASK_NOASYNC | SEE_MASK_NOCLOSEPROCESS,
        lpVerb: verb.as_ptr(),
        lpFile: program.as_ptr(),
        lpParameters: arguments.as_ptr(),
        nShow: shows,
        ..Default::default()
    };
    // SAFETY: the strings are NUL-terminated and outlive the call, and the
    // process handle is closed once.
    unsafe {
        let options = COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE;
        let initialized = CoInitializeEx(null(), options as u32) >= 0;
        let launched = ShellExecuteExW(&mut call) != 0;
        if initialized {
            CoUninitialize();
        }
        let process = (!call.hProcess.is_null()).then_some(call.hProcess);
        launched.then(|| process.map(|process| OwnedHandle::from_raw_handle(process)))
    }
}

fn ended(installer: &OwnedHandle) -> Option<u32> {
    let mut code = 0;
    // SAFETY: the handle is open.
    unsafe {
        WaitForSingleObject(installer.as_raw_handle(), INSTALLED_WITHIN_MS);
        (GetExitCodeProcess(installer.as_raw_handle(), &mut code) != 0).then_some(code)
    }
}

pub(super) fn signal(_: ExitStatus) -> Option<i32> {
    None
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use super::runs;

    #[test]
    fn a_service_is_this_builds_only_as_this_build_registers_it() {
        let helper = r"C:\Program Files\FlClashHelperService\FlClashHelperService.exe";
        let quoted = format!("\"{helper}\"");
        for (command, own) in [
            (format!("{quoted} --owner-sid S-1-5-21-1"), true),
            (format!(" {quoted}  --owner-sid  S-1-5-21-1 "), true),
            (format!("{} --owner-sid S-1", quoted.to_uppercase()), true),
            (format!("{helper} --owner-sid S-1-5-21-1"), false),
            (quoted.clone(), false),
            (format!("{quoted} --owner-sid "), false),
            (format!("{quoted} --owner-sid S-1 more"), false),
            (
                r#""C:\FlClash\FlClashHelperService.exe" --owner-sid S-1"#.into(),
                false,
            ),
        ] {
            assert_eq!(runs(&command, Path::new(helper)), own, "{command}");
        }
        assert!(runs(
            r"C:\Helper.exe --owner-sid S-1",
            Path::new(r"c:\helper.exe")
        ));
    }
}

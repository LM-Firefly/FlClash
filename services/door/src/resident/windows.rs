use std::path::PathBuf;
use std::ptr::null_mut;

use windows_sys::core::{GUID, PWSTR};
use windows_sys::Win32::System::Com::CoTaskMemFree;
use windows_sys::Win32::UI::Shell::{
    FOLDERID_LocalAppData, FOLDERID_RoamingAppData, SHGetKnownFolderPath, KF_FLAG_DEFAULT,
};

/// By the names in `windows/runner/Runner.rc`, as `path_provider` does.
const NAME: &str = r"com.follow\clash";

pub fn former() -> Option<PathBuf> {
    Some(known_folder(&FOLDERID_RoamingAppData)?.join(NAME))
}

pub(super) fn former_cache() -> Option<PathBuf> {
    Some(known_folder(&FOLDERID_LocalAppData)?.join(NAME))
}

pub fn known_folder(folder: &GUID) -> Option<PathBuf> {
    let mut path: PWSTR = null_mut();
    // SAFETY: a path it answers is NUL-terminated and is freed once.
    unsafe {
        let status = SHGetKnownFolderPath(folder, KF_FLAG_DEFAULT as u32, null_mut(), &mut path);
        let found = (status >= 0 && !path.is_null()).then(|| {
            let length = (0..).take_while(|&at| *path.add(at) != 0).count();
            let units = std::slice::from_raw_parts(path, length);
            PathBuf::from(String::from_utf16_lossy(units))
        });
        CoTaskMemFree(path.cast());
        found
    }
}

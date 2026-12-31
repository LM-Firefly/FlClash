use std::mem::{size_of, zeroed};

use windows_sys::Wdk::System::SystemServices::RtlGetVersion;
use windows_sys::Win32::System::SystemInformation::OSVERSIONINFOW;

pub struct WindowsVersion {
    pub major: u32,
    pub build: u32,
}

pub fn windows_version() -> Option<WindowsVersion> {
    // GetVersionExW answers with what the manifest declares.
    let mut info: OSVERSIONINFOW = unsafe { zeroed() };
    info.dwOSVersionInfoSize = size_of::<OSVERSIONINFOW>() as u32;
    (unsafe { RtlGetVersion(&mut info) } >= 0).then_some(WindowsVersion {
        major: info.dwMajorVersion,
        build: info.dwBuildNumber,
    })
}

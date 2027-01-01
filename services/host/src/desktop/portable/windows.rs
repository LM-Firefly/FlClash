use std::fs::File;
use std::io;
use std::os::windows::ffi::OsStrExt;
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::path::Path;
use std::ptr::null_mut;

use windows_sys::Win32::Foundation::{
    CloseHandle, LocalFree, ERROR_INVALID_FUNCTION, ERROR_NOT_SUPPORTED,
    ERROR_NO_SECURITY_ON_OBJECT, ERROR_SUCCESS, GENERIC_WRITE, HANDLE,
};
use windows_sys::Win32::Security::Authorization::{
    GetNamedSecurityInfoW, GetSecurityInfo, SetSecurityInfo, SE_FILE_OBJECT,
};
use windows_sys::Win32::Security::{
    EqualSid, GetSecurityDescriptorControl, GetTokenInformation, TokenElevation, TokenUser, ACL,
    DACL_SECURITY_INFORMATION, OWNER_SECURITY_INFORMATION, PROTECTED_DACL_SECURITY_INFORMATION,
    PSECURITY_DESCRIPTOR, PSID, SE_DACL_PROTECTED, TOKEN_INFORMATION_CLASS, TOKEN_QUERY,
    TOKEN_USER,
};
use windows_sys::Win32::Storage::FileSystem::WRITE_DAC;
use windows_sys::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};

/// Admits only whom `source` does where it does not leave that to its directory,
/// as with the Core's keys. exFAT keeps none of it.
pub(super) fn create_like(source: &File, path: &Path) -> io::Result<File> {
    let mut options = File::options();
    options.write(true).create_new(true);
    let file = options.access_mode(GENERIC_WRITE | WRITE_DAC).open(path)?;
    let mut access: *mut ACL = null_mut();
    let mut descriptor: PSECURITY_DESCRIPTOR = null_mut();
    // SAFETY: `access` points into `descriptor`, which is freed after its use.
    let status = unsafe {
        let mut status = GetSecurityInfo(
            source.as_raw_handle(),
            SE_FILE_OBJECT,
            DACL_SECURITY_INFORMATION,
            null_mut(),
            null_mut(),
            &mut access,
            null_mut(),
            &mut descriptor,
        );
        let (mut control, mut revision) = (0, 0);
        if status == ERROR_SUCCESS
            && GetSecurityDescriptorControl(descriptor, &mut control, &mut revision) != 0
            && control & SE_DACL_PROTECTED != 0
        {
            status = SetSecurityInfo(
                file.as_raw_handle(),
                SE_FILE_OBJECT,
                DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                null_mut(),
                null_mut(),
                access,
                null_mut(),
            );
        }
        LocalFree(descriptor);
        status
    };
    match status {
        ERROR_SUCCESS
        | ERROR_INVALID_FUNCTION
        | ERROR_NOT_SUPPORTED
        | ERROR_NO_SECURITY_ON_OBJECT => Ok(file),
        error => Err(io::Error::from_raw_os_error(error as i32)),
    }
}

pub(crate) fn is_own(path: &Path) -> bool {
    let Some(user) = token(TokenUser) else {
        return false;
    };
    let path: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    let mut owner: PSID = null_mut();
    let mut descriptor: PSECURITY_DESCRIPTOR = null_mut();
    // SAFETY: `owner` points into `descriptor`, which is freed after its use.
    unsafe {
        let status = GetNamedSecurityInfoW(
            path.as_ptr(),
            SE_FILE_OBJECT,
            OWNER_SECURITY_INFORMATION,
            &mut owner,
            null_mut(),
            null_mut(),
            null_mut(),
            &mut descriptor,
        );
        let user = (*user.as_ptr().cast::<TOKEN_USER>()).User.Sid;
        let is_own = status == ERROR_SUCCESS && !owner.is_null() && EqualSid(owner, user) != 0;
        LocalFree(descriptor);
        is_own
    }
}

pub(crate) fn is_elevated() -> bool {
    token(TokenElevation).is_some_and(|told| told[0] != 0)
}

fn token(class: TOKEN_INFORMATION_CLASS) -> Option<Vec<u64>> {
    let mut token: HANDLE = null_mut();
    let mut size = 0;
    // SAFETY: `told` is aligned for any class and has room for `size` bytes.
    unsafe {
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 {
            return None;
        }
        GetTokenInformation(token, class, null_mut(), 0, &mut size);
        let mut told = vec![0u64; (size as usize).div_ceil(size_of::<u64>())];
        let is_told = size != 0
            && GetTokenInformation(token, class, told.as_mut_ptr().cast(), size, &mut size) != 0;
        CloseHandle(token);
        is_told.then_some(told)
    }
}

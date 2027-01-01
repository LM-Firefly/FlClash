//! `libconcord.so`, which the build hook puts beside this library.

use std::ffi::{c_void, CStr};
use std::mem;

use crate::ffi::Library;

pub(crate) fn load() -> Result<Library, String> {
    let handle = unsafe { libc::dlopen(c"libconcord.so".as_ptr(), libc::RTLD_NOW) };
    if handle.is_null() {
        return Err(load_error());
    }
    unsafe {
        Ok(Library {
            start: find(handle, c"concord_start")?,
            set_host: Some(find(handle, c"concord_set_platform_host")?),
            open: find(handle, c"concord_open_callback")?,
            send: find(handle, c"concord_send")?,
            adopt: find(handle, c"concord_adopt_fd")?,
            listen: find(handle, c"concord_listen")?,
            pressure: None,
        })
    }
}

fn load_error() -> String {
    let error = unsafe { libc::dlerror() };
    if error.is_null() {
        return "libconcord.so did not load".into();
    }
    unsafe { CStr::from_ptr(error) }
        .to_string_lossy()
        .into_owned()
}

/// `Function` must be the pointer type of what `name` names.
unsafe fn find<Function>(handle: *mut c_void, name: &CStr) -> Result<Function, String> {
    let address = unsafe { libc::dlsym(handle, name.as_ptr()) };
    if address.is_null() {
        return Err(format!("libconcord.so has no {}", name.to_string_lossy()));
    }
    Ok(unsafe { mem::transmute_copy::<*mut c_void, Function>(&address) })
}

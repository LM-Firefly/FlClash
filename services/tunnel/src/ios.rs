//! `Concord.framework`, which the extension links beside this library.

use std::ffi::{c_char, c_void};

use crate::ffi::{Deliver, Library, Release};
use crate::memory::{LIMIT, MARGIN};

#[repr(C)]
struct ConcordIosOptions {
    worker_threads: u32,
    memory_limit: u64,
    memory_safety_margin: u64,
}

extern "C" {
    fn concord_start(options: *const ConcordIosOptions) -> i32;
    fn concord_open_callback(
        deliver: Deliver,
        context: *mut c_void,
        release: Option<Release>,
    ) -> u64;
    fn concord_send(session: u64, data: *const u8, len: usize) -> i32;
    fn concord_adopt_fd(descriptor: i32) -> u64;
    fn concord_listen(path: *const c_char, token: *const c_char) -> i32;
    fn concord_memory_pressure(level: i32);
    fn os_proc_available_memory() -> usize;
}

unsafe extern "C" fn start() -> i32 {
    let options = ConcordIosOptions {
        worker_threads: 0,
        memory_limit: LIMIT,
        memory_safety_margin: MARGIN,
    };
    unsafe { concord_start(&options) }
}

/// The system says 0 to a process it does not count as an app.
pub(crate) fn memory_left() -> Option<u64> {
    let left = unsafe { os_proc_available_memory() } as u64;
    (left > 0).then_some(left)
}

pub(crate) fn load() -> Result<Library, String> {
    Ok(Library {
        start,
        set_host: None,
        open: concord_open_callback,
        send: concord_send,
        adopt: concord_adopt_fd,
        listen: concord_listen,
        pressure: Some(concord_memory_pressure),
    })
}

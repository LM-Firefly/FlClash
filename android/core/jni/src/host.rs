//! What `plugins/bridge/rust/src/service.rs` exports, which is not linked to this.

use std::ffi::{CStr, c_char, c_int, c_void};
use std::sync::OnceLock;

use crate::concord::{Callback, Deliver, concord_close, concord_open_callback, concord_send};

#[repr(C)]
struct CoreFunctions {
    open: i64,
    send: i64,
    close: i64,
}

type Open = unsafe extern "C" fn(
    given: *const u8,
    len: usize,
    core: *const CoreFunctions,
    deliver: Deliver,
    context: *mut c_void,
    release: Callback,
) -> u64;

pub struct Host {
    open: Open,
    pub send: unsafe extern "C" fn(session: u64, data: *const u8, len: usize) -> i32,
    pub close: unsafe extern "C" fn(session: u64),
}

#[link(name = "dl")]
unsafe extern "C" {
    fn dlopen(name: *const c_char, flags: c_int) -> *mut c_void;
    fn dlsym(library: *mut c_void, name: *const c_char) -> *mut c_void;
}

const RTLD_NOW: c_int = 2;

pub fn host() -> Option<&'static Host> {
    static HOST: OnceLock<Option<Host>> = OnceLock::new();
    let find = || {
        let library = unsafe { dlopen(c"libbridge.so".as_ptr(), RTLD_NOW) };
        let find = |name: &CStr| {
            let found = unsafe { dlsym(library, name.as_ptr()) };
            (!library.is_null() && !found.is_null()).then_some(found)
        };
        let (open, send, close) = (
            find(c"host_open")?,
            find(c"host_send")?,
            find(c"host_close")?,
        );
        // SAFETY: they are of these types there.
        unsafe {
            Some(Host {
                open: std::mem::transmute::<*mut c_void, Open>(open),
                send: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(u64, *const u8, usize) -> i32,
                >(send),
                close: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(u64)>(close),
            })
        }
    };
    HOST.get_or_init(find).as_ref()
}

impl Host {
    /// # Safety
    /// `release` is given `context` once, whatever this answers.
    pub unsafe fn open(
        &self,
        given: &str,
        deliver: Deliver,
        context: *mut c_void,
        release: Callback,
    ) -> u64 {
        let core = CoreFunctions {
            open: concord_open_callback as *const () as i64,
            send: concord_send as *const () as i64,
            close: concord_close as *const () as i64,
        };
        unsafe {
            (self.open)(
                given.as_ptr(),
                given.len(),
                &core,
                deliver,
                context,
                release,
            )
        }
    }
}

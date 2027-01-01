//! The C interface of the extension, and the Core in its process behind it.

use std::ffi::{c_char, c_void, CStr, CString};
use std::os::fd::{IntoRawFd, OwnedFd};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::rc::Rc;
use std::slice;
use std::sync::OnceLock;
use std::thread;
use std::time::Duration;

use tokio::runtime::Builder;
use tokio::sync::mpsc::UnboundedSender;
use tokio::task::LocalSet;

use crate::core::Core;
use crate::error::{Result, RunError};
use crate::platform::{port, Inbox, Platform, Port};
use crate::run::{run, Input};
use crate::system::System;

#[cfg(target_os = "ios")]
use crate::ios::{load, memory_left};
#[cfg(target_env = "ohos")]
use crate::ohos::load;

const SYSTEM: System = if cfg!(target_os = "ios") {
    System::Ios
} else {
    System::Ohos
};
const STACK: usize = 512 * 1024;
/// The process may be gone once `onDestroy` returned, so a stop waits this long.
const RECORD_LIMIT: Duration = Duration::from_secs(1);

type Ask = unsafe extern "C" fn(context: *mut c_void, ask: *const c_char) -> bool;

static PORT: OnceLock<Port> = OnceLock::new();

/// # Safety
/// `input` is a C string; `ask` takes `context` on any thread while the process lives.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tunnel_start(
    input: *const c_char,
    ask: Ask,
    context: *mut c_void,
) -> bool {
    let input = unsafe { CStr::from_ptr(input) };
    let Ok(input) = serde_json::from_slice::<Input>(input.to_bytes()) else {
        return false;
    };
    let (port, inbox) = port(|| exit_within(SYSTEM.limits().exit));
    if PORT.set(port).is_err() {
        return false;
    }
    let context = context as usize;
    let caller = Caller { ask, context };
    let tunnel = thread::Builder::new()
        .name("tunnel".into())
        .stack_size(STACK);
    tunnel.spawn(move || serve(input, caller, inbox)).is_ok()
}

/// # Safety
/// `text` is a C string; a descriptor in an answer is a copy of its own, told once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tunnel_tell(text: *const c_char) {
    let Some(port) = PORT.get() else {
        return;
    };
    let text = unsafe { CStr::from_ptr(text) }.to_string_lossy();
    if let Some(recorded) = port.tell(&text) {
        // iOS waits for the completion it keeps, and tells from its main thread.
        if SYSTEM == System::Ohos {
            let _ = recorded.recv_timeout(RECORD_LIMIT);
        }
    }
}

fn serve(input: Input, caller: Caller, inbox: Inbox) {
    let Ok(runtime) = Builder::new_current_thread().enable_all().build() else {
        return caller.exit();
    };
    let core = Rc::new(Concord { library: load() });
    let extension = run(input, SYSTEM, core, Rc::new(caller), inbox);
    LocalSet::new().block_on(&runtime, extension);
}

struct Caller {
    ask: Ask,
    context: usize,
}

impl Platform for Caller {
    fn ask(&self, ask: &str) -> bool {
        CString::new(ask)
            .is_ok_and(|ask| unsafe { (self.ask)(self.context as *mut c_void, ask.as_ptr()) })
    }

    fn interface_index(&self, name: &str) -> Option<u32> {
        let name = CString::new(name).ok()?;
        let index = unsafe { libc::if_nametoindex(name.as_ptr()) };
        (index != 0).then_some(index)
    }

    fn exit_within(&self, limit: Duration) {
        exit_within(limit);
    }

    fn exit(&self) {
        unsafe { libc::_exit(0) }
    }

    #[cfg(target_os = "ios")]
    fn memory_left(&self) -> Option<u64> {
        memory_left()
    }

    #[cfg(not(target_os = "ios"))]
    fn memory_left(&self) -> Option<u64> {
        None
    }
}

fn exit_within(limit: Duration) {
    let _ = thread::Builder::new().spawn(move || {
        thread::sleep(limit);
        unsafe { libc::_exit(0) }
    });
}

pub(crate) type Deliver =
    unsafe extern "C" fn(context: *mut c_void, data: *const u8, len: usize) -> bool;
pub(crate) type Release = unsafe extern "C" fn(context: *mut c_void);

#[repr(C)]
pub(crate) struct Host {
    context: *mut c_void,
    protect: Option<unsafe extern "C" fn(context: *mut c_void, descriptor: i32) -> bool>,
    release: Option<Release>,
}

/// As `concord/crates/ffi` and the Core's build for the system declare them.
pub(crate) struct Library {
    pub start: unsafe extern "C" fn() -> i32,
    pub set_host: Option<unsafe extern "C" fn(*const Host) -> i32>,
    pub open: unsafe extern "C" fn(Deliver, *mut c_void, Option<Release>) -> u64,
    pub send: unsafe extern "C" fn(session: u64, data: *const u8, len: usize) -> i32,
    pub adopt: unsafe extern "C" fn(descriptor: i32) -> u64,
    pub listen: unsafe extern "C" fn(path: *const c_char, token: *const c_char) -> i32,
    pub pressure: Option<unsafe extern "C" fn(level: i32)>,
}

struct Concord {
    library: std::result::Result<Library, String>,
}

impl Core for Concord {
    fn start(&self) -> Result<()> {
        // No socket is to be kept out of the VPN, which excludes the whole app.
        let host = Host {
            context: std::ptr::null_mut(),
            protect: None,
            release: None,
        };
        let failed = |message: &str| RunError::new("core", message);
        let library = self.library.as_ref().map_err(|error| failed(error))?;
        let started =
            unsafe { (library.start)() == 0 && library.set_host.is_none_or(|set| set(&host) == 0) };
        started
            .then_some(())
            .ok_or_else(|| failed("The Core did not start"))
    }

    fn open(&self, frames: UnboundedSender<Vec<u8>>) -> u64 {
        let Ok(library) = &self.library else {
            return 0;
        };
        let context = Box::into_raw(Box::new(frames)).cast();
        // The Core releases the context, at once when it returns 0.
        unsafe { (library.open)(deliver, context, Some(release)) }
    }

    fn send(&self, session: u64, frame: &[u8]) -> bool {
        self.library.as_ref().is_ok_and(|library| unsafe {
            (library.send)(session, frame.as_ptr(), frame.len()) != 0
        })
    }

    fn adopt(&self, descriptor: OwnedFd) -> u64 {
        self.library.as_ref().map_or(0, |library| unsafe {
            (library.adopt)(descriptor.into_raw_fd())
        })
    }

    fn listen(&self, path: &Path, token: &str) -> i32 {
        let path = CString::new(path.as_os_str().as_bytes());
        let (Ok(library), Ok(path), Ok(token)) = (&self.library, path, CString::new(token)) else {
            return -1;
        };
        unsafe { (library.listen)(path.as_ptr(), token.as_ptr()) }
    }

    fn pressure(&self, level: i32) -> bool {
        let pressure = self
            .library
            .as_ref()
            .ok()
            .and_then(|library| library.pressure);
        if let Some(pressure) = pressure {
            unsafe { pressure(level) };
        }
        pressure.is_some()
    }
}

unsafe extern "C" fn deliver(context: *mut c_void, data: *const u8, len: usize) -> bool {
    let (frames, frame) = unsafe {
        let frames = &*context.cast::<UnboundedSender<Vec<u8>>>();
        (frames, slice::from_raw_parts(data, len))
    };
    frames.send(frame.to_vec()).is_ok()
}

unsafe extern "C" fn release(context: *mut c_void) {
    drop(unsafe { Box::from_raw(context.cast::<UnboundedSender<Vec<u8>>>()) });
}

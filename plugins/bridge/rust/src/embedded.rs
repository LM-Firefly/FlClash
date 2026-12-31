//! The Core in this process, by the C functions of `concord/crates/ffi`.

use std::ffi::c_void;
use std::slice;
use std::sync::{Arc, OnceLock};

use host::{pipe, Pipe, Sender};

use crate::api::host::CoreFunctions;

pub(crate) type Deliver =
    unsafe extern "C" fn(context: *mut c_void, data: *const u8, len: usize) -> bool;
pub(crate) type Release = unsafe extern "C" fn(context: *mut c_void);
type Open = unsafe extern "C" fn(Deliver, *mut c_void, Option<Release>) -> u64;
type Give = unsafe extern "C" fn(session: u64, data: *const u8, len: usize) -> i32;
type Close = unsafe extern "C" fn(session: u64);

#[derive(Clone, Copy)]
pub(crate) struct Library {
    open: Open,
    send: Give,
    close: Close,
}

struct Session {
    library: Library,
    number: u64,
}

impl Library {
    /// # Safety
    /// Each is of that function, in a library that is never unloaded.
    pub unsafe fn of(functions: &CoreFunctions) -> Option<Self> {
        let [open, send, close] =
            [functions.open, functions.send, functions.close].map(|address| address as usize);
        if [open, send, close].contains(&0) {
            return None;
        }
        unsafe {
            Some(Library {
                open: std::mem::transmute::<*const (), Open>(open as *const ()),
                send: std::mem::transmute::<*const (), Give>(send as *const ()),
                close: std::mem::transmute::<*const (), Close>(close as *const ()),
            })
        }
    }

    pub fn connect(self) -> Option<Pipe> {
        let session = Arc::new(OnceLock::<Session>::new());
        let opened = session.clone();
        let (sender, pipe) = pipe(move |message| {
            let session = session.get();
            session.is_some_and(|session| session.send(&message))
        });
        let context = Box::into_raw(Box::new(sender)).cast();
        let number = unsafe { (self.open)(deliver, context, Some(release)) };
        if number == 0 {
            return None;
        }
        let library = self;
        let _ = opened.set(Session { library, number });
        Some(pipe)
    }
}

impl Session {
    fn send(&self, message: &[u8]) -> bool {
        unsafe { (self.library.send)(self.number, message.as_ptr(), message.len()) != 0 }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        unsafe { (self.library.close)(self.number) }
    }
}

unsafe extern "C" fn deliver(context: *mut c_void, data: *const u8, len: usize) -> bool {
    let (sender, message) =
        unsafe { (&*context.cast::<Sender>(), slice::from_raw_parts(data, len)) };
    sender.send(message.to_vec())
}

unsafe extern "C" fn release(context: *mut c_void) {
    // SAFETY: the Core calls this once, and `deliver` not after it.
    drop(unsafe { Box::from_raw(context.cast::<Sender>()) });
}

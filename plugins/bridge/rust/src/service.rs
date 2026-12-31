//! The host by C functions, for the service of an Android app without Dart.

use std::collections::HashMap;
use std::ffi::c_void;
use std::path::PathBuf;
use std::slice;
use std::sync::{mpsc, Mutex};

use host::{Device, Home, Sender};
use serde_json::Value;

use crate::api::host::CoreFunctions;
use crate::embedded::{Deliver, Library, Release};
use crate::running::{self, lock, log, runtime, Link};

struct Sessions {
    last: u64,
    open: Option<HashMap<u64, Sender>>,
}

static SESSIONS: Mutex<Sessions> = Mutex::new(Sessions {
    last: 0,
    open: None,
});

struct Receiver {
    deliver: Deliver,
    context: *mut c_void,
    release: Release,
}

// SAFETY: the caller of `host_open` leaves it to whatever thread delivers.
unsafe impl Send for Receiver {}

impl Receiver {
    fn take(&self, frame: &[u8]) -> bool {
        unsafe { (self.deliver)(self.context, frame.as_ptr(), frame.len()) }
    }
}

impl Drop for Receiver {
    fn drop(&mut self) {
        unsafe { (self.release)(self.context) }
    }
}

/// `given` is JSON. Answers 0 where there can be no host, having called
/// `release` either way once `deliver` is called no more.
#[no_mangle]
pub unsafe extern "C" fn host_open(
    given: *const u8,
    len: usize,
    core: *const CoreFunctions,
    deliver: Deliver,
    context: *mut c_void,
    release: Release,
) -> u64 {
    let receiver = Receiver {
        deliver,
        context,
        release,
    };
    let (given, core) = unsafe { (slice::from_raw_parts(given, len), &*core) };
    open(given, core, receiver).unwrap_or_else(|error| {
        log(&format!("the service has no host: {error}"));
        0
    })
}

fn open(given: &[u8], core: &CoreFunctions, receiver: Receiver) -> Result<u64, String> {
    let mut given: Value = serde_json::from_slice(given).map_err(|error| error.to_string())?;
    let device = given.get_mut("device").ok_or("no device")?.take();
    let device: Device = serde_json::from_value(device).map_err(|error| error.to_string())?;
    let text = |name: &str| given[name].as_str().ok_or(format!("no {name}"));
    let data = PathBuf::from(text("home")?);
    let home = Home {
        files: data.clone(),
        data,
        cache: text("cache")?.into(),
    };
    let former = given.get("former").map(Value::to_string);
    let link = running::open(home, text("build")?, former.as_deref(), Some(device))?;
    let Link {
        running,
        sender,
        mut frames,
    } = link;
    let runtime = runtime().map_err(|error| error.to_string())?;
    // SAFETY: `core` is of the library the caller itself is in.
    let library = unsafe { Library::of(core) }.ok_or("there is no Core")?;
    let (tell, attached) = mpsc::channel();
    let serving = runtime.spawn(running.serve_core(library, move || _ = tell.send(()))?);
    attached.recv().map_err(|_| "the Core cannot be reached")?;
    let follows = running.host.follow_requests();
    let number = {
        let mut sessions = lock(&SESSIONS);
        sessions.last += 1;
        let number = sessions.last;
        let open = sessions.open.get_or_insert_default();
        open.insert(number, sender);
        number
    };
    runtime.spawn(async move {
        let reading = async move {
            while let Some(frame) = frames.recv().await {
                if !receiver.take(&frame) {
                    break;
                }
            }
        };
        tokio::select! {
            () = reading => {}
            _ = serving => {}
        }
        drop(follows);
        host_close(number);
    });
    Ok(number)
}

#[no_mangle]
pub unsafe extern "C" fn host_send(session: u64, data: *const u8, len: usize) -> i32 {
    let frame = unsafe { slice::from_raw_parts(data, len) }.to_vec();
    let sessions = lock(&SESSIONS);
    let sender = sessions.open.as_ref().and_then(|open| open.get(&session));
    sender.is_some_and(|sender| sender.send(frame)).into()
}

#[no_mangle]
pub extern "C" fn host_close(session: u64) {
    let sender = lock(&SESSIONS)
        .open
        .as_mut()
        .and_then(|open| open.remove(&session));
    drop(sender);
}

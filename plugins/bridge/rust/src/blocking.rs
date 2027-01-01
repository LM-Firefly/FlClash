//! Lets a test whose clock stands still wait for the host. An app's release
//! build is made without it, see `hook/build.dart`.

use std::slice;
use std::sync::Mutex;

use host::{Device, Home, Sender};
use tokio::sync::mpsc::UnboundedReceiver;

use crate::running::{self, lock};

struct HostLink {
    sender: Sender,
    frames: Mutex<UnboundedReceiver<Vec<u8>>>,
}

/// Runs no Core of its own, and none is ever served to it.
fn device() -> Device {
    Device {
        os: "ios".into(),
        developer_build: true,
        debug: false,
        user_agent: String::new(),
        device_names: Vec::new(),
        language: String::new(),
        system_version: String::new(),
        sdk_int: None,
        own_app: String::new(),
        kept_usage: None,
        updates: None,
        roots: String::new(),
    }
}

#[no_mangle]
unsafe extern "C" fn blocking_host_open(params: *const u8, len: usize) -> *mut HostLink {
    let params = unsafe { slice::from_raw_parts(params, len) };
    let (home, former, has_engine): (String, Option<String>, bool) = serde_json::from_slice(params)
        .expect("a home, the former settings and whether it runs a Core");
    let home = Home {
        data: home.clone().into(),
        files: home.clone().into(),
        cache: home.into(),
    };
    let core = has_engine.then(device);
    match running::open(home, "test", former.as_deref(), core) {
        Ok(running::Link { sender, frames, .. }) => Box::into_raw(Box::new(HostLink {
            sender,
            frames: Mutex::new(frames),
        })),
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
unsafe extern "C" fn blocking_host_send(link: &HostLink, frame: *const u8, len: usize) {
    link.sender
        .send(unsafe { slice::from_raw_parts(frame, len) }.to_vec());
}

#[no_mangle]
unsafe extern "C" fn blocking_host_next(link: &HostLink, len: &mut usize) -> *mut u8 {
    let Some(frame) = lock(&link.frames).blocking_recv() else {
        return std::ptr::null_mut();
    };
    *len = frame.len();
    Box::into_raw(frame.into_boxed_slice()).cast()
}

#[no_mangle]
unsafe extern "C" fn blocking_host_free(frame: *mut u8, len: usize) {
    drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(frame, len)) });
}

#[no_mangle]
unsafe extern "C" fn blocking_host_close(link: *mut HostLink) {
    drop(unsafe { Box::from_raw(link) });
}

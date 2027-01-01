#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
mod opening;
#[cfg(target_os = "linux")]
mod place_linux;
#[cfg(windows)]
mod place_windows;
#[cfg(windows)]
mod windows;

use std::sync::atomic::{AtomicBool, Ordering};

pub use opening::keep;
#[cfg(windows)]
pub use windows::see;

static IS_ON: AtomicBool = AtomicBool::new(false);

/// Whether the window is open in the page color, and Dart did not show it yet.
pub fn is_on() -> bool {
    IS_ON.load(Ordering::Relaxed)
}

pub fn settle() {
    IS_ON.store(false, Ordering::Relaxed);
}

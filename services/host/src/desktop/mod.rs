//! The desktop Core's process: who starts it, what it may do, and its session.

mod authorization;
mod autostart;
pub(crate) mod cli;
pub(crate) mod helper;
pub(crate) mod hotkey;
pub(crate) mod launch;
mod lifecycle;
mod links;
#[cfg(target_os = "macos")]
pub mod main_loop;
#[cfg(target_os = "macos")]
mod main_thread;
pub(crate) mod network;
#[cfg(target_os = "linux")]
mod notification;
#[cfg(target_os = "macos")]
#[path = "notification_macos.rs"]
mod notification;
mod platform;
pub mod portable;
mod privilege;
pub mod proxy;
#[cfg(windows)]
pub mod registry;
pub(crate) mod run;
#[cfg(target_os = "macos")]
pub mod screens;
mod session;
mod system;
pub(crate) mod tray;
pub(crate) mod trust;
#[cfg(windows)]
mod version;
mod wifi;

pub use autostart::LoginItem;
pub use platform::{Means, Output, Places, Platform, RootStep, Unix};
pub(crate) use session::token;
pub use system::{address, places, System};
#[cfg(windows)]
pub use version::{windows_version, WindowsVersion};

#[cfg(test)]
pub(crate) mod tests;

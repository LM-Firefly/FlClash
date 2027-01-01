use std::sync::{Mutex, PoisonError};

mod icons;
#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
pub use linux::{hide, open_menu, set_title, show};
#[cfg(target_os = "macos")]
pub use macos::{hide, open_menu, set_title, show};
#[cfg(windows)]
pub use windows::{hide, notify, open_menu, set_title, show};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayItemKind {
    Action,
    Checkbox,
    Submenu,
    Separator,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrayItem {
    pub id: u32,
    pub kind: TrayItemKind,
    pub label: String,
    pub detail: Option<String>,
    pub checked: bool,
    pub items: Vec<TrayItem>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayStatus {
    Stopped,
    Running,
    Tun,
    Developer,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TrayImage {
    pub status: TrayStatus,
    pub template: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrayContent {
    pub id: String,
    pub image: TrayImage,
    pub tool_tip: String,
    pub title: String,
    pub menu: Vec<TrayItem>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TraySignalKind {
    IconActivated,
    MenuRequested,
    ItemSelected,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TraySignal {
    pub kind: TraySignalKind,
    pub item_id: u32,
}

type Listener = Box<dyn Fn(TraySignal) + Send>;

static LISTENER: Mutex<Option<Listener>> = Mutex::new(None);

pub fn listen(listener: impl Fn(TraySignal) + Send + 'static) {
    *LISTENER.lock().unwrap_or_else(PoisonError::into_inner) = Some(Box::new(listener));
}

pub(super) fn emit(kind: TraySignalKind, item_id: u32) {
    let listener = LISTENER.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some(listener) = listener.as_ref() {
        listener(TraySignal { kind, item_id });
    }
}

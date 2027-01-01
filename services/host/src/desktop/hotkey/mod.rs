mod keys;
mod labels;
mod owner;
mod service;

pub use labels::label;
use serde::Deserialize;
pub use service::{listen, set_hot_keys};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HotKeyModifier {
    Alt,
    CapsLock,
    Control,
    Fn,
    Meta,
    Shift,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HotKeySpec {
    pub id: u32,
    pub key: u32,
    pub modifiers: Vec<HotKeyModifier>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HotKeyFailure {
    pub id: u32,
    pub reason: String,
}

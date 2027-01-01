use windows_sys::Win32::System::Registry::{HKEY_CURRENT_USER, REG_BINARY};

use super::entries::{
    run_value, startup_approved, RUN_KEY, STARTUP_APPROVED_ENABLED, STARTUP_APPROVED_KEY,
};
use super::LoginItem;
use crate::desktop::registry::Key;

pub fn login_item(id: &str, executable: &str) -> LoginItem {
    let value = Key::open(HKEY_CURRENT_USER, RUN_KEY).and_then(|key| key.string(id));
    let approved =
        Key::open(HKEY_CURRENT_USER, STARTUP_APPROVED_KEY).and_then(|key| key.binary(id));
    match value {
        None => LoginItem::Absent,
        Some(value) if value != run_value(executable) => LoginItem::Stale,
        Some(_) if startup_approved(approved.as_deref()) => LoginItem::On,
        Some(_) => LoginItem::Off,
    }
}

pub fn repoint_autostart(id: &str, executable: &str) -> bool {
    Key::create(HKEY_CURRENT_USER, RUN_KEY)
        .is_some_and(|key| key.set_string(id, &run_value(executable)))
}

pub fn set_autostart(id: &str, executable: &str, enabled: bool) {
    if enabled {
        let is_set = repoint_autostart(id, executable);
        if let Some(key) = Key::create(HKEY_CURRENT_USER, STARTUP_APPROVED_KEY).filter(|_| is_set) {
            key.set(id, REG_BINARY, &STARTUP_APPROVED_ENABLED);
        }
        return;
    }
    for path in [RUN_KEY, STARTUP_APPROVED_KEY] {
        if let Some(key) = Key::open_writable(HKEY_CURRENT_USER, path) {
            key.delete(id);
        }
    }
}

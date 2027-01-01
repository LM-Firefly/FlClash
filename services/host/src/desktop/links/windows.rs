use std::io;

use windows_sys::Win32::System::Registry::HKEY_CURRENT_USER;

use super::entries::{url_command, url_protocol_key, URL_COMMAND_KEY, URL_PROTOCOL_VALUE};
use super::SCHEMES;
use crate::desktop::registry::Key;

pub fn claim(executable: &str) -> io::Result<()> {
    let refused = SCHEMES
        .into_iter()
        .filter(|scheme| !register(scheme, executable));
    let refused = refused.collect::<Vec<_>>();
    match refused.is_empty() {
        true => Ok(()),
        false => Err(io::Error::other(format!(
            "not written: {}",
            refused.join(", ")
        ))),
    }
}

fn register(scheme: &str, executable: &str) -> bool {
    let Some(protocol) = Key::create(HKEY_CURRENT_USER, &url_protocol_key(scheme)) else {
        return false;
    };
    protocol.set_string(URL_PROTOCOL_VALUE, "")
        && Key::create(protocol.0, URL_COMMAND_KEY)
            .is_some_and(|command| command.set_string("", &url_command(executable)))
}

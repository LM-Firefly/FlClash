//! Lets an AI assistant ask FlClash and act in it, by the Model Context Protocol. It takes requests
//! about the app and never a connection of the user's. On iOS and HarmonyOS they come by way of the
//! VPN extension, which alone is there for as long as the VPN is.

#[cfg(any(extension, all(test, unix)))]
mod errands;
#[cfg(any(test, queried))]
mod serving;
#[cfg(test)]
mod tests;
mod tools;

#[cfg(any(extension, all(test, unix)))]
pub(crate) use self::errands::do_errands;
#[cfg(any(test, queried))]
pub(crate) use self::serving::{keep_records, serve, FAULT};
#[cfg(test)]
pub(crate) use self::tools::commands;
use crate::settings::Settings;

type Shown = Option<(Settings, String)>;

fn port(shown: &Shown) -> Option<u16> {
    shown.as_ref()?.0.mcp_port()
}

fn is_on(shown: &Shown) -> bool {
    port(shown).is_some()
}

//! The one owner of `database.sqlite` and the files its rows name, and its host.

#[cfg(not(target_os = "android"))]
pub mod access;
mod api;
mod backup;
mod collected;
mod custom_import;
mod database;
mod deletion;
#[cfg(desktop)]
pub mod desktop;
mod engine;
mod error;
mod exit;
mod fetch;
mod files;
mod follow;
mod groups;
#[cfg(any(test, extension))]
mod handed;
mod host;
mod icon_cache;
mod icons;
mod ip_qualities;
mod label;
mod list;
#[cfg(any(queried, extension))]
mod listed_profiles;
mod making;
mod mask;
mod mcp;
mod methods;
mod modules;
mod named_profiles;
mod names;
mod net;
mod on_demand;
mod order;
#[cfg_attr(
    not(desktop),
    expect(dead_code, reason = "only a desktop asks for one")
)]
mod passwords;
mod pipe;
mod profiles;
mod proxies;
mod proxy_providers;
mod queries;
mod recipe;
mod record;
mod references;
mod relay;
mod remembered;
#[cfg(desktop)]
pub mod resident;
mod restore;
mod rows;
mod rule;
mod rule_sets;
mod rules;
#[cfg_attr(
    not(desktop),
    expect(dead_code, reason = "elsewhere the system runs the Core")
)]
mod run;
mod schema;
mod scripts;
mod settings;
mod snapshot;
mod state;
mod topics;
mod updates;
mod upgrade;
mod usage;
mod worker;

#[cfg(test)]
mod tests;

pub use database::Database;
pub use door::{Device, Home};
pub use engine::served::CoreHere;
pub use error::{Error, Result};
pub use host::Host;
pub use passwords::Passwords;
pub use pipe::{pipe, Pipe, Sender};
pub use relay::CorePort;
pub use settings::store::{Former, Own, SettingsStore};

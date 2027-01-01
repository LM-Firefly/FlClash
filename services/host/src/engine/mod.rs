//! The Core as the app's settings and profiles have it run.

#[cfg(desktop)]
mod actions;
pub(crate) mod app;
pub(crate) mod app_update;
pub(crate) mod asked;
#[cfg(desktop)]
mod autostart;
pub(crate) mod backups;
#[cfg(desktop)]
pub(crate) mod cli;
mod compose;
pub(crate) mod control;
pub(crate) mod default_network;
pub(crate) mod delays;
#[cfg(desktop)]
pub(crate) mod desktop;
#[cfg(not(target_os = "android"))]
mod dial;
pub(crate) mod feed;
pub(crate) mod fetching;
pub(crate) mod ground;
#[cfg(desktop)]
mod hotkeys;
#[cfg(desktop)]
mod links;
#[cfg(queried)]
mod listing;
mod lists;
#[cfg(desktop)]
mod network;
#[cfg(desktop)]
mod notices;
mod outbound_ip;
mod own;
mod params;
pub(crate) mod previews;
pub(crate) mod probes;
mod provided;
#[cfg(queried)]
pub(crate) mod query;
pub(crate) mod records;
mod restoring;
pub(crate) mod running;
mod saves;
pub(crate) mod served;
mod service_look;
mod shared;
pub(crate) mod sources;
#[cfg(desktop)]
mod system_proxy;
mod system_work;
pub(crate) mod tailnet;
mod texts;
#[cfg(desktop)]
mod tray;
#[cfg(desktop)]
pub(crate) mod trust;
pub(crate) mod vpn;

#[cfg(test)]
pub(crate) mod tests;

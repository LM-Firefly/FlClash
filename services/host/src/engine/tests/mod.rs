#[cfg(desktop)]
mod app;
mod app_update;
mod autostart;
mod backups;
mod compose;
mod control;
mod delays;
mod fetching;
pub(crate) mod ground;
pub(crate) mod handed;
pub(crate) mod host;
mod hotkeys;
mod lists;
mod network;
mod outbound_ip;
mod own;
mod params;
mod previews;
mod probes;
mod records;
mod reopened;
mod restoring;
mod saves;
mod shared;
pub(crate) mod sources;
#[cfg(desktop)]
pub(crate) mod system_proxy;
mod tailnet;
mod tailnet_calls;
mod tray;
#[cfg(desktop)]
mod trust;
pub(crate) mod tunnel;
pub(crate) mod turns;
mod vpn;

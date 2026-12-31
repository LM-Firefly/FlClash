//! The on-demand rules, the steps in which an Android app sets its VPN up, and what a VPN
//! extension does from the start of its process to the end of it.

#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod assistant;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod core;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod error;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios")))]
mod ffi;
pub mod ground;
#[cfg(all(feature = "run", target_os = "ios"))]
mod ios;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod memory;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod network;
#[cfg(all(feature = "run", target_env = "ohos"))]
mod ohos;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod on_demand;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod platform;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod proxy;
pub mod rules;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod run;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod session;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod store;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod system;
#[cfg(all(feature = "run", any(target_env = "ohos", target_os = "ios", test)))]
mod usage;

#[cfg(all(test, feature = "run"))]
mod tests;

#[cfg(any(windows, test))]
#[cfg_attr(not(windows), allow(dead_code))]
mod entries;
#[cfg(any(target_os = "linux", all(test, unix)))]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(super) mod linux;
#[cfg(windows)]
pub(super) mod windows;

#[cfg(test)]
mod tests;

#[cfg_attr(target_os = "macos", allow(dead_code))]
pub(super) const SCHEMES: [&str; 3] = ["clash", "clashmeta", "flclash"];

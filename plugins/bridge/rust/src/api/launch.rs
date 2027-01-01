use flutter_rust_bridge::frb;

/// False where the arguments of the app tell it.
pub fn started_at_login() -> bool {
    #[cfg(target_os = "macos")]
    return crate::window::started_at_login();
    #[cfg(not(target_os = "macos"))]
    false
}
#[frb(sync)]
pub fn read_local_machine_dword(key: String, value: String) -> Option<u32> {
    crate::launch::read_local_machine_dword(&key, &value)
}

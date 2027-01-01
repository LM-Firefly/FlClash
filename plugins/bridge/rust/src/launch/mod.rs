#[cfg(windows)]
mod windows;

pub fn read_local_machine_dword(key: &str, value: &str) -> Option<u32> {
    #[cfg(windows)]
    return windows::read_local_machine_dword(key, value);
    #[cfg(not(windows))]
    {
        let _ = (key, value);
        None
    }
}

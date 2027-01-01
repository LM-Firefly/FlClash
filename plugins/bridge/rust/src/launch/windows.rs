use host::desktop::registry::Key;
use windows_sys::Win32::System::Registry::HKEY_LOCAL_MACHINE;

pub fn read_local_machine_dword(key: &str, value: &str) -> Option<u32> {
    Key::open(HKEY_LOCAL_MACHINE, key)?.dword(value)
}

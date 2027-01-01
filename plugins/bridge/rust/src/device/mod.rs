pub fn os_major_version() -> u32 {
    #[cfg(target_os = "macos")]
    {
        let version = objc2_foundation::NSProcessInfo::processInfo().operatingSystemVersion();
        u32::try_from(version.majorVersion).unwrap_or(0)
    }
    #[cfg(windows)]
    {
        host::desktop::windows_version().map_or(0, |version| version.major)
    }
    #[cfg(not(any(target_os = "macos", windows)))]
    0
}

use crate::desktop::tray::TrayStatus;

macro_rules! bundled {
    ($file:expr) => {
        include_bytes!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../assets/images/tray/",
            $file
        ))
    };
}

#[cfg(not(windows))]
macro_rules! scales {
    ($directory:literal, $name:literal) => {
        [
            bundled!(concat!($directory, "/", $name)),
            bundled!(concat!($directory, "/2.0x/", $name)),
            bundled!(concat!($directory, "/3.0x/", $name)),
            bundled!(concat!($directory, "/4.0x/", $name)),
        ]
    };
}

/// One PNG for each scale from 1 to 4.
#[cfg(not(windows))]
pub type Scales = [&'static [u8]; 4];

#[cfg(not(windows))]
pub fn colored(status: TrayStatus) -> Scales {
    match status {
        TrayStatus::Stopped => scales!("unix", "status_1.png"),
        TrayStatus::Running => scales!("unix", "status_2.png"),
        TrayStatus::Tun => scales!("unix", "status_3.png"),
        TrayStatus::Developer => scales!("unix", "status_4.png"),
    }
}

/// Color is lost on a template, so it tells apart only a Developer build.
#[cfg(target_os = "macos")]
pub fn template(status: TrayStatus) -> Scales {
    match status {
        TrayStatus::Stopped | TrayStatus::Running | TrayStatus::Tun => {
            scales!("macos", "status_1.png")
        }
        TrayStatus::Developer => scales!("macos", "status_4.png"),
    }
}

#[cfg(windows)]
pub fn ico(status: TrayStatus) -> &'static [u8] {
    match status {
        TrayStatus::Stopped => bundled!("windows/status_1.ico"),
        TrayStatus::Running => bundled!("windows/status_2.ico"),
        TrayStatus::Tun => bundled!("windows/status_3.ico"),
        TrayStatus::Developer => bundled!("windows/status_4.ico"),
    }
}

use std::process::{Command, Stdio};

use objc2::available;

use super::LoginItem;

/// LaunchAtLogin registered through the service of macOS 13, and before it never worked.
pub fn can_autostart() -> bool {
    available!(macos = 13.0)
}

/// One turned off in System Settings is `On`: only there can it be turned on again.
fn ask(executable: &str, wish: &str) -> LoginItem {
    if !can_autostart() {
        return LoginItem::Absent;
    }
    let asked = Command::new(executable)
        .args(["--login-item", wish])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    let answer = asked.map(|answer| answer.stdout).unwrap_or_default();
    match answer.trim_ascii() {
        b"enabled" | b"requiresApproval" => LoginItem::On,
        _ => LoginItem::Absent,
    }
}

pub fn login_item(_id: &str, executable: &str) -> LoginItem {
    ask(executable, "status")
}

pub fn repoint_autostart(_id: &str, _executable: &str) {}

pub fn set_autostart(_id: &str, executable: &str, enabled: bool) {
    ask(executable, if enabled { "on" } else { "off" });
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::os::unix::fs::PermissionsExt;

    use super::*;

    #[test]
    fn one_the_user_turned_off_in_the_system_counts_as_on() {
        let home = tempfile::tempdir().unwrap();
        for (status, item) in [
            ("enabled", LoginItem::On),
            ("requiresApproval", LoginItem::On),
            ("notRegistered", LoginItem::Absent),
            ("notFound", LoginItem::Absent),
            ("", LoginItem::Absent),
        ] {
            let app = home.path().join(format!("app {status}"));
            fs::write(
                &app,
                format!("#!/bin/sh\necho \"$*\" >> \"$0.asked\"\necho {status}\n"),
            )
            .unwrap();
            fs::set_permissions(&app, fs::Permissions::from_mode(0o755)).unwrap();
            let app = app.to_str().unwrap();
            assert_eq!(login_item("", app), item, "{status}");
            set_autostart("", app, true);
            set_autostart("", app, false);
            let asked = fs::read_to_string(format!("{app}.asked")).unwrap();
            assert_eq!(
                asked,
                "--login-item status\n--login-item on\n--login-item off\n"
            );
        }
    }
}

use std::path::{Path, PathBuf};
use std::{env, fs, io};

use super::{LoginItem, AT_LOGIN};

/// What the app wrote as `Exec`, which the user may have changed since.
const WRITTEN: &str = "X-FlClash-Exec";

pub fn login_item(id: &str, executable: &str) -> LoginItem {
    let Some(home) = home() else {
        return LoginItem::Absent;
    };
    match fs::read_to_string(desktop_file(&home, id)) {
        Ok(entry) => read(&entry, executable, &exec(&started(executable))),
        Err(error) if error.kind() == io::ErrorKind::NotFound => LoginItem::Absent,
        Err(_) => LoginItem::Off,
    }
}

pub fn repoint_autostart(id: &str, executable: &str) {
    let Some(file) = home().map(|home| desktop_file(&home, id)) else {
        return;
    };
    if let Ok(entry) = fs::read_to_string(&file) {
        let _ = fs::write(&file, repointed(&entry, &exec(&started(executable))));
    }
}

pub fn set_autostart(id: &str, executable: &str, enabled: bool) {
    if let Some(home) = home() {
        write_autostart(&home, id, &started(executable), enabled);
    }
}

/// An AppImage is mounted at another path each time. What it starts inherits
/// its variables, so they are its own only below its mount.
pub fn started(executable: &str) -> String {
    let mount = env::var_os("APPDIR").filter(|mount| !mount.is_empty());
    let is_mounted = mount.is_some_and(|mount| Path::new(executable).starts_with(mount));
    let image = env::var("APPIMAGE").ok().filter(|_| is_mounted);
    image.unwrap_or_else(|| executable.to_owned())
}

fn exec(executable: &str) -> String {
    format!("{} {AT_LOGIN}", quoted(executable))
}

/// Escaped as an argument, and that again as a string of a desktop entry.
pub fn quoted(executable: &str) -> String {
    let mut quoted = String::new();
    for letter in executable.chars() {
        match letter {
            '\\' => quoted.push_str(r"\\\\"),
            '"' | '`' | '$' => quoted.extend(['\\', '\\', letter]),
            '%' => quoted.push_str("%%"),
            _ => quoted.push(letter),
        }
    }
    format!("\"{quoted}\"")
}

fn read(entry: &str, executable: &str, wanted: &str) -> LoginItem {
    let value = |key| entry.lines().find_map(|line| value_of(line, key));
    let is_off =
        value("Hidden") == Some("true") || value("X-GNOME-Autostart-enabled") == Some("false");
    let is_written = |exec| value(WRITTEN) == Some(exec) || is_older(exec, executable);
    match value("Exec") {
        None if !is_off => LoginItem::Absent,
        Some(exec) if exec != wanted && is_written(exec) => LoginItem::Stale,
        _ if is_off => LoginItem::Off,
        _ => LoginItem::On,
    }
}

/// Written by a build that did not note it.
fn is_older(exec: &str, executable: &str) -> bool {
    let name = |path| Path::new(path).file_name();
    let is_old_mount = exec.contains("/.mount_") && name(exec) == name(executable);
    exec == executable || is_old_mount
}

fn repointed(entry: &str, exec: &str) -> String {
    let mut is_done = false;
    let kept = entry
        .lines()
        .filter(|line| value_of(line, WRITTEN).is_none());
    let lines = kept.map(|line| {
        let is_next = !is_done && value_of(line, "Exec").is_some();
        is_done |= is_next;
        match is_next {
            true => format!("Exec={exec}\n{WRITTEN}={exec}\n"),
            false => format!("{line}\n"),
        }
    });
    lines.collect()
}

fn value_of<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let (name, value) = line.split_once('=')?;
    (name.trim() == key).then(|| value.trim())
}

/// `$HOME/.config/autostart`, not `$XDG_CONFIG_HOME`: the path the
/// `launch_at_startup` builds wrote to, so their entry stays ours.
fn desktop_file(home: &Path, id: &str) -> PathBuf {
    home.join(".config/autostart").join(format!("{id}.desktop"))
}

fn desktop_entry(id: &str, executable: &str) -> String {
    let exec = exec(executable);
    format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name={id}\n\
         Comment={id} startup script\n\
         Exec={exec}\n\
         {WRITTEN}={exec}\n\
         StartupNotify=false\n\
         Terminal=false\n"
    )
}

fn write_autostart(home: &Path, id: &str, executable: &str, enabled: bool) {
    let file = desktop_file(home, id);
    if enabled {
        let _ = file.parent().map(fs::create_dir_all);
        let _ = fs::write(&file, desktop_entry(id, executable));
    } else {
        let _ = fs::remove_file(&file);
    }
}

fn home() -> Option<PathBuf> {
    env::var_os("HOME")
        .filter(|home| !home.is_empty())
        .map(PathBuf::from)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_home(name: &str) -> PathBuf {
        let dir = env::temp_dir().join(format!("native_autostart_{name}_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        dir
    }

    #[test]
    fn writes_an_entry_that_starts_the_app_at_login() {
        let home = temp_home("write");
        let write = |enabled| write_autostart(&home, "FlClash", "/opt/FlClash/FlClash", enabled);
        write(true);

        let file = home.join(".config/autostart/FlClash.desktop");
        assert_eq!(
            fs::read_to_string(&file).unwrap(),
            "[Desktop Entry]\nType=Application\nName=FlClash\n\
             Comment=FlClash startup script\nExec=\"/opt/FlClash/FlClash\" --login\n\
             X-FlClash-Exec=\"/opt/FlClash/FlClash\" --login\n\
             StartupNotify=false\nTerminal=false\n",
        );
        assert!(desktop_file(&home, "FlClash").exists());

        write(false);
        assert!(!file.exists());
        fs::remove_dir_all(home).unwrap();
    }

    const APP: &str = "/tmp/.mount_FlClasB2/FlClash";
    const IMAGE: &str = "/home/user/FlClash-2.AppImage";

    #[test]
    fn leaves_a_command_the_user_wrote_alone() {
        let entry = desktop_entry("FlClash", IMAGE);
        for own in [
            r#""/home/user/delay.sh" --login"#,
            "env A=1 /opt/FlClash/FlClash",
        ] {
            let entry = entry.replacen(&exec(IMAGE), own, 1);
            assert_eq!(value_of(entry.lines().nth(4).unwrap(), "Exec"), Some(own));
            assert_eq!(read(&entry, APP, &exec(IMAGE)), LoginItem::On, "{own}");
        }
    }

    #[test]
    fn moves_what_the_app_wrote_and_keeps_it_turned_off() {
        let wanted = exec(IMAGE);
        let older = |exec| format!("[Desktop Entry]\nExec={exec}\nTerminal=false\n");
        for entry in [
            desktop_entry("FlClash", "/home/user/FlClash-1.AppImage"),
            older("/tmp/.mount_FlClasA1/FlClash"),
            older(APP),
        ] {
            assert_eq!(read(&entry, APP, &wanted), LoginItem::Stale, "{entry}");
            let moved = repointed(&entry, &wanted);
            assert_eq!(read(&moved, APP, &wanted), LoginItem::On, "{moved}");
            let off = repointed(&format!("{entry}Hidden=true\n"), &wanted);
            assert_eq!(read(&off, APP, &wanted), LoginItem::Off, "{off}");
        }
    }
}

use std::path::{Path, PathBuf};
use std::{env, fs, io};

use tokio::task::spawn_blocking;

use super::SCHEMES;
use crate::desktop::autostart::{quoted, started};
use crate::desktop::Platform;

const ENTRY: &str = "flclash-url-handler.desktop";

/// The user's own entry, so that an AppImage has one too.
pub async fn claim(platform: &impl Platform, name: &str, executable: &str) -> io::Result<()> {
    match applications() {
        Some(directory) => claim_in(platform, directory, name, &started(executable)).await,
        None => Ok(()),
    }
}

pub(super) async fn claim_in(
    platform: &impl Platform,
    directory: PathBuf,
    name: &str,
    executable: &str,
) -> io::Result<()> {
    let breaks_line = |text: &str| text.contains(['\r', '\n', '\0']);
    if breaks_line(executable) || breaks_line(&directory.to_string_lossy()) {
        return Err(io::ErrorKind::InvalidFilename.into());
    }
    let types = SCHEMES.map(|scheme| format!("x-scheme-handler/{scheme}"));
    let entry = entry(name, executable, &types);
    spawn_blocking(move || write(&directory, &entry)).await??;
    let mut arguments = vec!["default", ENTRY];
    arguments.extend(types.iter().map(String::as_str));
    let output = platform.run("xdg-mime", &arguments, None).await?;
    match output.code {
        Some(0) => Ok(()),
        _ => Err(io::Error::other(format!(
            "xdg-mime: {}",
            output.stderr.trim()
        ))),
    }
}

fn entry(name: &str, executable: &str, types: &[String]) -> String {
    format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name={name}\n\
         NoDisplay=true\n\
         Exec={} %u\n\
         MimeType={};\n",
        quoted(executable),
        types.join(";"),
    )
}

fn write(directory: &Path, entry: &str) -> io::Result<()> {
    fs::create_dir_all(directory)?;
    fs::write(directory.join(ENTRY), entry)
}

fn applications() -> Option<PathBuf> {
    let set = |name| env::var_os(name).filter(|value| !value.is_empty());
    let home = PathBuf::from(set("HOME")?);
    let data = set("XDG_DATA_HOME").map(PathBuf::from);
    let data = data.unwrap_or_else(|| home.join(".local/share"));
    Some(data.join("applications"))
}

use std::fs::{self, File, Metadata};
use std::path::Path;
use std::time::UNIX_EPOCH;

use crate::{Error, Result};

const FILE: &str = "web_dav_sender";

/// The same at each call, and another one where the data directory was copied
/// from: one that shared it would take the upload of the other for its own.
pub(crate) fn sender(home: &Path, hostname: &str) -> Result<String> {
    let path = home.join(FILE);
    let read = || Some((fs::read_to_string(&path).ok()?, fs::metadata(&path).ok()?));
    if let Some((text, file)) = read() {
        let kept = text.split_once(' ');
        let kept = kept.filter(|(_, made)| *made == place(&file, &path, hostname));
        if let Some((sender, _)) = kept {
            return Ok(sender.to_owned());
        }
    }
    let _ = fs::remove_file(&path);
    let file = File::create(&path).and_then(|file| file.metadata());
    let file = file.map_err(Error::io(&path))?;
    let sender = format!("{:016x}", rand::random::<u64>());
    let text = format!("{sender} {}", place(&file, &path, hostname));
    fs::write(&path, text).map_err(Error::io(&path))?;
    Ok(sender)
}

fn place(file: &Metadata, path: &Path, hostname: &str) -> String {
    let made = file.created().ok();
    let made = made.and_then(|made| made.duration_since(UNIX_EPOCH).ok());
    let made = made.unwrap_or_default().as_nanos();
    #[cfg(unix)]
    let place = {
        let _ = (path, hostname);
        std::os::unix::fs::MetadataExt::ino(file)
    };
    #[cfg(not(unix))]
    let place = format!("{hostname} {}", path.display());
    format!("{made} {place}")
}

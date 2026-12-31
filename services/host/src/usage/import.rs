use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use concord_proto::types::UsageBatch;
use concord_proto::ApiError;
use serde::Deserialize;

use super::Usage;
use crate::files;
use crate::worker::Worker;
use crate::{Error, Result};

/// Ordinarily under 100 KiB each, and about 5 MiB at the Core's cap.
const FILES_AT_ONCE: usize = 16;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Files {
    files: Vec<String>,
}

pub(crate) async fn import(
    usage: &Worker<Usage>,
    Files { files }: Files,
    log: &(dyn Fn(&str) + Send + Sync),
) -> std::result::Result<(), ApiError> {
    for group in files.chunks(FILES_AT_ONCE) {
        let group = group.to_vec();
        let unread = usage.run(move |usage| Ok(usage.take_in(&group)?)).await?;
        for error in unread {
            log(&format!("a usage batch is dropped: {error}"));
        }
    }
    Ok(())
}

/// What an earlier app has left. What fails is left for the next start.
pub(crate) async fn import_kept(usage: &Worker<Usage>, log: &(dyn Fn(&str) + Send + Sync)) {
    let imported = async {
        let files = usage.run(|usage| Ok(usage.kept_files()?)).await?;
        import(usage, Files { files }, log).await
    };
    if let Err(error) = imported.await {
        log(&format!("the kept usage is not imported: {error}"));
    }
}

impl Usage {
    fn kept_files(&self) -> Result<Vec<String>> {
        self.kept.as_ref().map_or(Ok(vec![]), |kept| numbered(kept))
    }

    fn take_in(&mut self, files: &[String]) -> Result<Vec<String>> {
        let paths = self.paths(files)?;
        let (mut batches, mut unread) = (vec![], vec![]);
        for path in &paths {
            let text = match fs::read(path) {
                Err(error) if error.kind() == io::ErrorKind::NotFound => continue,
                text => text.map_err(Error::io(path))?,
            };
            match serde_json::from_slice::<UsageBatch>(&text) {
                Ok(batch) => batches.push(batch),
                Err(error) => unread.push(format!("{}: {error}", path.display())),
            }
        }
        self.store(&batches)?;
        // Oldest first, and all before the next group: `store` needs what is
        // left of a group to include its newest and to be given first.
        for path in &paths {
            files::remove(path)?;
        }
        Ok(unread)
    }

    fn paths(&self, files: &[String]) -> Result<Vec<PathBuf>> {
        let refused = || ApiError::invalid_field("files", "not a batch kept for the app");
        let kept = self.kept.as_ref().ok_or_else(refused)?;
        let named = |file: &String| is_batch(file).then(|| kept.join(file));
        let paths: Option<_> = files.iter().map(named).collect();
        Ok(paths.ok_or_else(refused)?)
    }
}

/// The files of `directory` that a number names, the lowest first.
pub(super) fn numbered(directory: &Path) -> Result<Vec<String>> {
    let entries = match fs::read_dir(directory) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(vec![]),
        entries => entries.map_err(Error::io(directory))?,
    };
    let names = entries.filter_map(|entry| entry.ok()?.file_name().into_string().ok());
    let mut files: Vec<_> = names.filter(|name| is_batch(name)).collect();
    files.sort_by_key(|name| (name.len(), name.clone()));
    Ok(files)
}

fn is_batch(file: &str) -> bool {
    file.strip_suffix(".json").is_some_and(|id| {
        (1..=18).contains(&id.len()) && id.bytes().all(|byte| byte.is_ascii_digit())
    })
}

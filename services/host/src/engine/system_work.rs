//! What Android's own code is to have the system do. The topic holds all of it, for
//! as long as it is wanted: what is no longer there is stopped and cleared away.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use super::control::{tell, Command};

pub(super) const TOPIC: &str = "system_work";

pub(super) fn find(name: &str) -> Option<Command> {
    Some(match name {
        "system_work.done" => tell(|engine, _, done| {
            engine.app_update.done(done);
            Ok(())
        }),
        "system_work.progress" => tell(|engine, _, moved: Progress| {
            engine.show_moved(&moved.id, moved.received, moved.total);
            Ok(())
        }),
        _ => return None,
    })
}

#[derive(Clone, Serialize)]
pub(super) struct Work {
    pub id: String,
    #[serde(flatten)]
    pub action: Action,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Action {
    Download {
        url: String,
        path: PathBuf,
        user_agent: String,
    },
    /// The id of the download.
    Install(String),
}

#[derive(Deserialize)]
struct Progress {
    id: String,
    received: u64,
    total: Option<u64>,
}

#[derive(Deserialize)]
pub(super) struct Done {
    pub id: String,
    pub result: Outcome,
    pub reason: Option<i64>,
    #[serde(default)]
    pub message: String,
}

#[derive(Clone, Copy, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub(super) enum Outcome {
    Ok,
    Failed,
    NeedsPermission,
    NoWindow,
    Aborted,
}

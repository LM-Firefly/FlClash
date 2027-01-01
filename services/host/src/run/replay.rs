//! What the Core runs of the last apply with no app there to have given it.

use std::fs;
use std::path::PathBuf;

use concord_common::sync::lock;
use concord_proto::types::{GeneralState, TunnelMode};
use concord_proto::{ApiError, ErrorData};
use md5::{Digest, Md5};
use serde::de::IgnoredAny;
use serde_json::json;

use super::applying::{Config, Queue};
use super::status::Applied;
use super::{Composed, Inputs, Rights};
use crate::files::hex;
use crate::relay::{Caller, Pending};

/// A hash of what the Core has saved, which holds the user's secrets; none while that is not known.
#[derive(Clone)]
pub(crate) struct Record(PathBuf);

impl Record {
    pub fn new(path: PathBuf) -> Self {
        Record(path)
    }

    pub fn clear(&self) {
        let _ = fs::remove_file(&self.0);
    }

    fn is_kept(&self) -> bool {
        self.0.exists()
    }

    pub fn keep(&self, composed: &Composed) {
        if let Some(name) = name(composed) {
            let _ = fs::write(&self.0, name);
        }
    }

    fn names(&self, composed: &Composed) -> bool {
        let kept = fs::read_to_string(&self.0).ok();
        kept.is_some() && kept == name(composed)
    }
}

fn name(composed: &Composed) -> Option<String> {
    let made = composed.made.as_ref().ok()?;
    let all = format!(
        "{:?} {} {}{}",
        composed.profile, made.sha256, made.beside, composed.stamps
    );
    Some(hex(&Md5::digest(all)))
}

impl<I: Inputs, R: Rights> Queue<I, R> {
    /// The empty config is a saved one too, and is not to be started with.
    pub(super) async fn replay(&mut self, core: &Caller, params: &str) -> Result<(), ApiError> {
        self.runs = None;
        lock(&self.shared.sync).replay_started();
        let applied = core.call("config.apply", params);
        let general = match applied.result::<IgnoredAny>().await {
            Ok(_) => {
                let general = core.call("config.general", "{}").result::<GeneralState>();
                Some(general.await?).filter(|general| !general.fell_back)
            }
            Err(error) if matches!(error.data, ErrorData::Conflict { .. }) => None,
            Err(error) => return Err(error),
        };
        let Some(general) = general else {
            return Err(ApiError::conflict("no_config", "No configuration found."));
        };
        self.runs = Some(Config::Replayed);
        self.shared.shown.edit(|status| {
            status.applied = Applied::Unknown;
            status.loaded = true;
        });
        // What was saved may be of a pause, or of before the last patch.
        let is_kept = self.shared.inputs.record().is_some_and(Record::is_kept);
        let may_be_old = !is_kept && self.shared.inputs.may_pause();
        let was_direct = may_be_old && general.mode == TunnelMode::Direct;
        if was_direct || self.shared.shown.status().direct {
            self.patch().await;
        } else if may_be_old {
            self.shared.edited();
        }
        self.listening.opened(core.clone());
        Ok(())
    }

    /// What the Core saves of it is not what the record names.
    pub(super) fn change(&self, core: &Caller, method: &str, params: &str) -> Pending {
        self.shared.inputs.record().inspect(|record| record.clear());
        core.call(method, params)
    }

    pub(super) async fn is_replayed(&self, core: &Caller, composed: &Composed) -> bool {
        let record = self.shared.inputs.record();
        if !record.is_some_and(|record| record.names(composed)) {
            return false;
        }
        let general = core.call("config.general", "{}").result::<GeneralState>();
        // The Core lists no group whose pick was cleared.
        let mut picks = composed.picks.clone();
        picks.retain(|_, proxy| !proxy.is_empty());
        let Ok(general) = general.await else {
            return false;
        };
        let label = general.picks.as_ref().and_then(|picks| picks.label.clone());
        let is_named = label == composed.profile.map(|profile| profile.to_string());
        let has_picks = is_named && general.selections == picks;
        if !has_picks || self.shared.inputs.starts_run() {
            return has_picks;
        }
        let (runs, made) = (json!(general), composed.general.as_object());
        let mut made = made.into_iter().flatten();
        if !made.all(|(key, value)| runs[key] == *value) {
            return false;
        }
        // The Core saves no secret, so one that an extension started by itself has none.
        let beside = core.call("config.patch", &composed.patch_when_unchanged);
        let beside = beside.result().await;
        let is_given = beside.is_ok();
        self.shared.log("config.patch", beside);
        is_given
    }
}

//! What a client without the app's own pages may read and do: the command line, and later others.
//! Times are Unix milliseconds, delays milliseconds and traffic bytes.

mod added;
mod known;
mod proxies;
mod seen;

use std::sync::Arc;

use concord_proto::ApiError;
use serde::{Deserialize, Serialize};

use super::asked::{Asker, GROUP_NEEDED};
use super::control::Engine;
use crate::listed_profiles::Listed;
use crate::queries::Empty;
use crate::usage::queries::Dimension;

type Answer<T> = Result<T, ApiError>;

#[derive(Deserialize)]
pub(super) struct Nodes {
    name: Option<String>,
    group: Option<String>,
}

#[derive(Deserialize)]
pub(super) struct Pick {
    name: String,
    group: Option<String>,
}

/// The newest `limit` of what has the text, 100 unless given; of the rules the first.
#[derive(Deserialize)]
pub(super) struct Search {
    search: Option<String>,
    limit: Option<usize>,
}

/// The last `days`, of which today is one and the default.
#[derive(Deserialize)]
pub(super) struct Period {
    days: Option<u32>,
    by: Option<Dimension>,
    limit: Option<usize>,
}

#[derive(Serialize)]
pub(super) struct Profiles {
    profiles: Vec<Listed>,
}

/// Days are written as 2026-12-31.
#[derive(Serialize)]
pub(super) struct Traffic {
    /// Whether the setting has traffic counted at all.
    recorded: bool,
    from: String,
    to: String,
    total: Used,
    direct: Used,
    days: Vec<UsedOn>,
    /// The most used first, and only where `by` was asked for.
    ranking: Option<Vec<UsedBy>>,
}

#[derive(Default, Serialize)]
struct Used {
    upload: i64,
    download: i64,
}

#[derive(Serialize)]
struct UsedOn {
    day: String,
    upload: i64,
    download: i64,
}

#[derive(Serialize)]
struct UsedBy {
    name: String,
    upload: i64,
    download: i64,
}

impl Engine {
    pub(super) async fn all_profiles(self: &Arc<Self>, by: Asker, _: Empty) -> Answer<Profiles> {
        let profiles = self.profiles(by.sees(self)?).await?;
        Ok(Profiles { profiles })
    }
}

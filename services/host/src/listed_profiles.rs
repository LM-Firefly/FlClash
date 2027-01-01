//! The profiles as they are told to whoever asks for them without the app's pages.

use query::Mask;
use serde::Serialize;
use serde_json::Value as Json;

use crate::profiles::shown;
use crate::snapshot::PROFILE_TYPES;
use crate::state::State;
use crate::Result;

const LISTED: &str = "SELECT id, label, type, url, last_update_date, subscription_info
     FROM profiles ORDER BY \"order\" NULLS LAST, id";

#[derive(Serialize)]
pub(crate) struct Listed {
    #[serde(serialize_with = "query::as_text")]
    pub id: i64,
    pub name: String,
    #[serde(rename = "type")]
    pub kind: ProfileKind,
    pub current: bool,
    pub updated_at: Option<i64>,
    pub traffic: Option<Allowance>,
}

impl Mask for Listed {
    fn masked(self) -> Self {
        Listed {
            name: self.name.masked(),
            ..self
        }
    }
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum ProfileKind {
    Url,
    File,
    Custom,
}

#[derive(Serialize)]
pub(crate) struct Allowance {
    pub upload: i64,
    pub download: i64,
    pub total: i64,
    pub expire: Option<i64>,
}

fn allowance(info: Option<String>) -> Option<Allowance> {
    let info: Json = serde_json::from_str(&info?).ok()?;
    let count = |name: &str| info[name].as_i64().unwrap_or_default();
    let allowance = Allowance {
        upload: count("upload"),
        download: count("download"),
        total: count("total"),
        expire: Some(count("expire") * 1000).filter(|expire| *expire > 0),
    };
    let is_said = allowance.upload + allowance.download + allowance.total > 0;
    (is_said || allowance.expire.is_some()).then_some(allowance)
}

/// Without those of a type this build does not know.
pub(crate) fn listed(state: &State) -> Result<Vec<Listed>> {
    let current = state.settings().current_profile();
    let mut query = state.database.conn.prepare(LISTED)?;
    let rows = query.query_map([], |row| {
        let (id, label): (i64, String) = (row.get(0)?, row.get(1)?);
        let (kind, url): (String, String) = (row.get(2)?, row.get(3)?);
        let updated_at: Option<i64> = row.get(4)?;
        let known = PROFILE_TYPES.into_iter().find(|(name, _)| *name == kind);
        let Some((_, kind)) = known else {
            return Ok(None);
        };
        Ok(Some(Listed {
            id,
            name: shown(id, &label, &url),
            kind,
            current: current == Some(id),
            updated_at: updated_at.map(|seconds| seconds * 1000),
            traffic: allowance(row.get(5)?),
        }))
    })?;
    Ok(rows
        .filter_map(|row| row.transpose())
        .collect::<rusqlite::Result<_>>()?)
}

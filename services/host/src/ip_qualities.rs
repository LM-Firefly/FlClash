use std::ops::RangeInclusive;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::Result;

/// In seconds, as the table's times.
const MAX_AGE: i64 = 3 * 24 * 60 * 60;

pub(crate) const LASTS: Duration = Duration::from_secs(MAX_AGE as u64);

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "lowercase")]
pub(crate) enum IpType {
    Residential,
    Mobile,
    Business,
    Hosting,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "IpQualitySource")
)]
#[serde(rename_all = "camelCase")]
pub(crate) enum Source {
    IdentMe,
    IpApiCom,
    IpQuery,
    IpLocate,
    ProxyCheck,
    IpApiIs,
}

/// None is a flag the source does not report, which is not the same as clear.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "IpSourceReport")
)]
pub(crate) struct Report {
    pub source: Source,
    pub vpn: Option<bool>,
    pub proxy: Option<bool>,
    pub tor: Option<bool>,
    pub abuser: Option<bool>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct IpQuality {
    pub ip: String,
    #[serde(rename = "type")]
    pub kind: IpType,
    pub reports: Vec<Report>,
    pub organization: Option<String>,
    pub asn: Option<i64>,
}

fn now() -> i64 {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    now.unwrap_or_default().as_secs() as i64
}

fn current(now: i64) -> RangeInclusive<i64> {
    now - MAX_AGE..=now
}

/// With how long it still holds. One that this build cannot read is none.
pub(crate) fn fresh(conn: &Connection, ip: &str) -> Result<Option<(IpQuality, Duration)>> {
    let now = now();
    let row = conn
        .query_row(
            "SELECT quality, checked_at FROM ip_qualities WHERE ip = ?",
            [ip],
            |row| Ok((row.get::<_, String>(0)?, row.get::<_, i64>(1)?)),
        )
        .optional()?;
    let row = row.filter(|(_, checked_at)| current(now).contains(checked_at));
    Ok(row.and_then(|(quality, checked_at)| {
        let left = LASTS.saturating_sub(Duration::from_secs((now - checked_at) as u64));
        Some((serde_json::from_str(&quality).ok()?, left))
    }))
}

/// Also drops every row that is no longer fresh.
pub(crate) fn put(tx: &Connection, quality: &IpQuality) -> Result<()> {
    let now = now();
    let times = current(now);
    tx.execute(
        "DELETE FROM ip_qualities WHERE ip = ? OR checked_at NOT BETWEEN ? AND ?",
        params![quality.ip, times.start(), times.end()],
    )?;
    let text = serde_json::to_string(quality).expect("it has text keys");
    tx.execute(
        "INSERT INTO ip_qualities (ip, quality, checked_at) VALUES (?, ?, ?)",
        params![quality.ip, text, now],
    )?;
    Ok(())
}

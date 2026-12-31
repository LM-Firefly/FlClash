//! What is to be downloaded without the user asking.

use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::Connection;
use serde_json::Value as Json;

use super::Item;
use crate::files::{module_entry, resolve, rule_set_entry};
use crate::follow::ids;
use crate::recipe::row;
use crate::schema::{CLASH_PROVIDERS, ICON_SETS, MITM_MODULES, PROFILES, SCRIPTS};
use crate::settings::Settings;
use crate::Result;

#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Due {
    All,
    /// After a restore, and once MITM is turned on.
    Modules,
}

pub(super) fn items(conn: &Connection, due: Due) -> Result<Vec<Item>> {
    let list = |table: &str| {
        ids(
            conn,
            &format!("SELECT id FROM {table} WHERE url <> '' ORDER BY \"order\" NULLS LAST, id"),
        )
    };
    let mut items = vec![];
    if due == Due::All {
        items.extend(list("profiles")?.into_iter().map(Item::Profile));
        items.extend(list("scripts")?.into_iter().map(Item::Script));
        items.extend(list("clash_providers")?.into_iter().map(Item::RuleSet));
        items.extend(list("icon_sets")?.into_iter().map(Item::IconSet));
    }
    items.extend(list("mitm_modules")?.into_iter().map(Item::Module));
    Ok(items)
}

/// Read when its turn comes, as those before it may take long.
pub(super) fn is_due(
    conn: &Connection,
    home: &Path,
    settings: &Settings,
    item: Item,
    now: i64,
) -> Result<bool> {
    let patch = settings.patch();
    let hours = patch["geo-update-interval"].as_i64().unwrap_or_default();
    let is_old = |time: Option<i64>| {
        let due = time.is_none_or(|time| time + hours * 60 * 60 < now);
        patch["geo-auto-update"] == true && due
    };
    let (table, id) = match item {
        Item::Profile(id) => (&PROFILES, id),
        Item::Script(id) => (&SCRIPTS, id),
        Item::RuleSet(id) => (&CLASH_PROVIDERS, id),
        Item::Module(id) => (&MITM_MODULES, id),
        Item::IconSet(id) => (&ICON_SETS, id),
        Item::Geo(_) => return Ok(false),
    };
    let Some(row) = row(conn, table, id)? else {
        return Ok(false);
    };
    let url = row["url"].as_str().unwrap_or_default();
    Ok(match item {
        _ if url.is_empty() => false,
        Item::Profile(_) => {
            let every = row["auto_update_duration_millis"].as_i64();
            let every = every.unwrap_or_default() / 1000;
            let last = row["last_update_date"].as_i64();
            row["type"] == "url"
                && row["auto_update"] == 1
                && last.is_none_or(|last| last + every < now)
        }
        Item::Script(_) | Item::IconSet(_) => is_old(updated(&row)),
        Item::RuleSet(_) => is_old(written(&resolve(home, &rule_set_entry(id, url)))),
        Item::Module(_) if !settings.decrypts() => false,
        Item::Module(_) | Item::Geo(_) => {
            is_old(updated(&row)) || !resolve(home, &module_entry(id)).exists()
        }
    })
}

fn updated(row: &Json) -> Option<i64> {
    row["last_update_time"].as_i64()
}

fn written(path: &Path) -> Option<i64> {
    let time = path.metadata().and_then(|meta| meta.modified()).ok()?;
    Some(seconds(time))
}

pub(crate) fn seconds(time: SystemTime) -> i64 {
    let since = time.duration_since(UNIX_EPOCH).unwrap_or_default();
    since.as_secs() as i64
}

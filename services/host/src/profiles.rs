use std::collections::HashSet;

use rusqlite::{params, Connection};
use serde_json::Value as Json;
use serde_json::{json, Map};

use crate::files::{profile_entries, Changes, PROVIDERS};
use crate::follow;
use crate::label::{trim, unique, web_host};
use crate::record::{self, Create, Delete, Record, Update};
use crate::references::Rename;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::settings::legacy::fresh_id;
use crate::snapshot::{extend_type, stored};
use crate::state::State;
use crate::Result;

const CURRENT: &str = "/currentProfileId";

/// A new one as `Profile.normal` in `lib/models/profile.dart` has it.
pub(crate) fn fresh(kind: &str, url: &str, label: Option<&str>) -> Map<String, Json> {
    const DAY: u32 = 24 * 60 * 60 * 1000;
    let row = json!({
        "id": fresh_id(),
        "type": kind,
        "label": label,
        "url": url,
        "auto_update": 1,
        "auto_update_duration_millis": DAY,
        "trust_inbounds": 0,
        "selected_map": {},
        "exit_targets": {},
        "unfold_set": [],
    });
    match row {
        Json::Object(row) => row,
        _ => unreachable!("a row is an object"),
    }
}

pub(crate) fn create(state: &mut State, create: Create) -> Result<()> {
    let edits = match state.settings().current_profile() {
        None => Edits::default().set(CURRENT, create.id()?),
        Some(_) => Edits::default(),
    };
    state.write_with(edits, |tx, files| insert(tx, files, create))?;
    Ok(())
}

pub(crate) fn insert(tx: &Connection, files: &mut Changes, create: Create) -> Result<()> {
    let id = create.id()?;
    let mut row = create.row;
    let script = row.get("script_id").unwrap_or(&Json::Null);
    let extend = extend_type(&stored(&PROFILES, "script_id", script)?);
    let label = match row.shift_remove("label") {
        None | Some(Json::Null) => String::new(),
        Some(Json::String(label)) => label,
        Some(_) => return Err(record::refused("label")),
    };
    let url = row.get("url").and_then(Json::as_str).unwrap_or_default();
    let fixed = [
        (
            "label",
            unique(&label, &fallback(id, url), &taken(tx, id)?).into(),
        ),
        ("extend_type", extend),
    ];
    record::insert(tx, &PROFILES, &row, &fixed)?;
    place(files, id, create.file)
}

pub(crate) fn update(tx: &Connection, files: &mut Changes, update: Update) -> Result<bool> {
    let Update { id, edit, file } = update;
    let Some(mut profile) = Record::expected(tx, &PROFILES, id, &edit)? else {
        return Ok(false);
    };
    let from = shown(id, profile.text("label"), profile.text("url"));
    profile.apply(&edit, &["type", "extend_type", "order"])?;
    if edit.names("label") || edit.names("url") {
        let fallback = fallback(id, profile.text("url"));
        let label = unique(profile.text("label"), &fallback, &taken(tx, id)?);
        profile.put("label", label.into());
    }
    let to = shown(id, profile.text("label"), profile.text("url"));
    let provides = profile.text("type") != "custom";
    let extend = extend_type(profile.get("script_id"));
    profile.put("extend_type", extend);
    profile.write(tx)?;
    if provides && from != to {
        follow::profile(
            tx,
            Rename {
                from: &from,
                to: &to,
            },
        )?;
    }
    place(files, id, file)?;
    Ok(true)
}

fn place(files: &mut Changes, id: i64, file: Option<String>) -> Result<()> {
    let [config, _] = profile_entries(id);
    file.map_or(Ok(()), |file| files.place(&file, &config))
}

/// The first of the others takes the place of the current one.
pub(crate) fn delete(state: &mut State, Delete { id }: Delete) -> Result<()> {
    let mut edits = Edits::default();
    if state.settings().current_profile() == Some(id) {
        let all = "SELECT id FROM profiles ORDER BY \"order\" NULLS LAST, id";
        let mut others = follow::ids(&state.database.conn, all)?.into_iter();
        edits = edits.set(CURRENT, others.find(|other| *other != id));
    }
    state.write_with(edits, |tx, files| {
        for entry in profile_entries(id) {
            files.drop(&entry);
        }
        files.drop(&format!("{PROVIDERS}/{id}"));
        record::delete(tx, &PROFILES, id)
    })?;
    Ok(())
}

/// What the user reads, and what a config names it by as a provider.
pub(crate) fn shown(id: i64, label: &str, url: &str) -> String {
    match trim(label) {
        "" => fallback(id, url),
        label => label.to_owned(),
    }
}

fn fallback(id: i64, url: &str) -> String {
    web_host(url).unwrap_or_else(|| id.to_string())
}

fn taken(tx: &Connection, id: i64) -> Result<HashSet<String>> {
    let mut labels = tx.prepare("SELECT label FROM profiles WHERE id <> ?")?;
    let labels = labels.query_map(params![id], |row| row.get(0))?;
    Ok(labels.collect::<rusqlite::Result<_>>()?)
}

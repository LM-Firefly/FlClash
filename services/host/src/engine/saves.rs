use std::path::Path;

use concord_proto::types::{FindProcessMode, GeneralState, Picks, TunnelMode};
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use crate::collected;
use crate::record::Record;
use crate::run::status::Status;
use crate::run::Write;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::settings::Settings;
use crate::state::State;
use crate::Result;

/// Answers what was picked before.
pub(super) fn pick(state: &mut State, profile: i64, group: &str, proxy: &str) -> Result<String> {
    let put = |tx: &Connection| put_pick(tx, Record::read(tx, &PROFILES, profile)?, group, proxy);
    Ok(state.write_with(Edits::default(), |tx, _| put(tx))?.0)
}

/// A group the app is picking in `waits`, with all that is later, until the Core has the app's own
/// pick. Otherwise that one is kept.
fn collect(
    tx: &Connection,
    picks: &Picks,
    is_picking: impl Fn(i64, &str) -> bool,
    waits: bool,
) -> Result<()> {
    let label = picks.label.as_deref();
    let Some(profile) = label.and_then(|label| label.parse().ok()) else {
        return Ok(());
    };
    let from = collected::upto(tx, profile)?;
    let later = picks.changed.iter().filter(|(_, at)| **at > from);
    let (own, others): (Vec<_>, Vec<_>) = later.partition(|(group, _)| is_picking(profile, group));
    let first = own.iter().map(|(_, at)| **at).min().filter(|_| waits);
    let upto = first.map_or(picks.seq, |at| at - 1);
    for (group, _) in others.into_iter().filter(|(_, at)| **at <= upto) {
        if let Some(row) = Record::find(tx, &PROFILES, profile)? {
            let proxy = picks.selection.get(group);
            put_pick(tx, row, group, proxy.map_or("", String::as_str))?;
        }
    }
    match upto > from {
        true => collected::put(tx, profile, upto),
        false => Ok(()),
    }
}

pub(super) fn collect_saved(
    state: &mut State,
    accepted: &Path,
    is_picking: impl Fn(i64, &str) -> bool,
    waits: bool,
) -> Result<()> {
    let picks = collected::saved(accepted)?;
    state.write_with(Edits::default(), |tx, _| {
        collect(tx, &picks, is_picking, waits)
    })?;
    Ok(())
}

fn picks_of(row: &Record) -> Map<String, Json> {
    match row.json("selected_map") {
        Some(Json::Object(picks)) => picks,
        _ => Map::new(),
    }
}

/// Empty where the group has none.
fn pick_in<'a>(picks: &'a Map<String, Json>, group: &str) -> &'a str {
    let pick = picks.get(group).and_then(Json::as_str);
    pick.unwrap_or_default()
}

/// An empty `proxy` forgets the group's pick.
fn put_pick(tx: &Connection, mut row: Record, group: &str, proxy: &str) -> Result<String> {
    let mut picks = picks_of(&row);
    let before = pick_in(&picks, group).to_owned();
    if before == proxy {
        return Ok(before);
    }
    match proxy {
        "" => picks.remove(group),
        _ => picks.insert(group.to_owned(), proxy.into()),
    };
    row.put_json("selected_map", &picks.into())?;
    row.write(tx)?;
    Ok(before)
}

/// Leaves alone what was picked since, and a profile that is gone.
pub(super) fn undo_pick(
    state: &mut State,
    profile: i64,
    group: &str,
    picked: &str,
    before: &str,
) -> Result<()> {
    let is_kept = |row: &Record| pick_in(&picks_of(row), group) == picked;
    let undo = |tx: &Connection| {
        let row = Record::find(tx, &PROFILES, profile)?.filter(is_kept);
        row.map_or(Ok(()), |row| put_pick(tx, row, group, before).map(drop))
    };
    state.write_with(Edits::default(), |tx, _| undo(tx))?;
    Ok(())
}

/// Answers a mixed port nothing can listen on, which is left out.
pub(super) fn adopt(
    state: &mut State,
    changes: Vec<Write>,
    status: &Status,
    is_picking: impl Fn(i64, &str) -> bool,
) -> Result<Option<u16>> {
    let settings = state.settings();
    let mut picks = vec![];
    let mut general = None;
    for change in changes {
        match change {
            Write::Picks(made) => picks.push((made, true)),
            Write::LastPicks(made) => picks.push((made, false)),
            // Each is whole.
            Write::General(state) => general = Some(state),
        }
    }
    // A pause has everything sent direct, and what the Core says of it may come
    // before the pause is known, or after its end.
    let is_direct = status.direct || status.went.direct;
    let may_be_of_pause = is_direct || status.stays_up && settings.on_demand().enable;
    let edits = general
        .as_deref()
        .map(|general| edits(&settings, general, may_be_of_pause));
    let turned_global = general.as_ref().is_some_and(|general| {
        general.mode == TunnelMode::Global && settings.patch()["mode"] != "global"
    });
    state.write_with(edits.unwrap_or_default(), |tx, _| {
        for (picks, waits) in &picks {
            collect(tx, picks, &is_picking, *waits)?;
        }
        match turned_global {
            true => show_global(tx, &settings),
            false => Ok(()),
        }
    })?;
    let port = general.map(|general| general.mixed_port);
    Ok(port.filter(|port| *port == 0))
}

/// Global mode has one group, so the current profile shows that one.
pub(super) fn show_global(tx: &Connection, settings: &Settings) -> Result<()> {
    let current = settings.current_profile();
    let row = current.map(|id| Record::find(tx, &PROFILES, id));
    if let Some(mut row) = row.transpose()?.flatten() {
        row.put("current_group_name", "GLOBAL".to_owned().into());
        row.write(tx)?;
    }
    Ok(())
}

fn edits(settings: &Settings, general: &GeneralState, may_be_of_pause: bool) -> Edits {
    let patch = settings.patch();
    let mut set = vec![
        ("log-level", json!(general.log_level)),
        ("allow-lan", general.allow_lan.into()),
    ];
    if !(may_be_of_pause && general.mode == TunnelMode::Direct) {
        set.push(("mode", json!(general.mode)));
    }
    if general.mixed_port != 0 {
        set.push(("mixed-port", general.mixed_port.into()));
    }
    // The Core echoes the forced mode, which is not the user's pick.
    if !settings.records_usage() {
        let mode = match general.find_process_mode {
            FindProcessMode::Always => "always",
            FindProcessMode::Strict | FindProcessMode::Off => "strict",
        };
        set.push(("find-process-mode", mode.into()));
    }
    for (key, value) in [
        ("ipv6", general.ipv6),
        ("tcp-concurrent", general.tcp_concurrent),
    ] {
        if settings.overrides_general(key) {
            set.push((key, value.into()));
        }
    }
    let set = set.into_iter().filter(|(key, value)| patch[*key] != *value);
    set.fold(Edits::default(), |edits, (key, value): (&str, Json)| {
        edits.set(&format!("/patchClashConfig/{key}"), value)
    })
}

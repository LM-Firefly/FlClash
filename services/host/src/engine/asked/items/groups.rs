//! The groups of a custom profile.

use std::sync::Arc;

use concord_proto::ApiError;
use query::View;
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use super::{guard, is_free, kept, not_blank, one, profile_name, store, version};
use super::{Checked, Renamed};
use crate::engine::asked::given::{Changed, ItemKind, NOT_CUSTOM};
use crate::engine::asked::writing::{basis, expected, Of, Over};
use crate::engine::asked::{no, taken, Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::previews;
use crate::recipe::{row, text, Setup};
use crate::schema::PROFILES;
use crate::settings::legacy::fresh_id;
use crate::settings::GROUP_OPTIONS;
use crate::{deletion, groups, proxies, Result};

const GROUP_COLUMNS: [&str; 4] = ["name", "type", "proxies", "use"];

pub(super) fn custom(conn: &Connection, profile: i64) -> Result<()> {
    let row = row(conn, &PROFILES, profile)?;
    let row = row.ok_or_else(|| ApiError::not_found("profile", profile.to_string()))?;
    if row["type"] == "custom" {
        return Ok(());
    }
    let name = profile_name(&row);
    let why = format!(
        "\"{name}\" is not a custom profile, so its groups are those of its config. A script can \
         change them."
    );
    Err(ApiError::rejected_because(NOT_CUSTOM, why).into())
}

/// None for a custom profile, whose groups are stored one by one.
pub(super) async fn of_text(
    engine: &Engine,
    profile: i64,
    name: &str,
    view: View,
) -> Answer<Option<Json>> {
    let read = engine.sources.state.run(move |state| {
        let row = row(&state.database.conn, &PROFILES, profile)?;
        Ok(row.is_some_and(|row| row["type"] == "custom"))
    });
    if read.await? {
        return Ok(None);
    }
    let groups = previews::groups(&*engine.sources, profile).await?;
    let groups = (1..).zip(groups).map(|(position, group)| {
        let name = view.row(group.name);
        json!({"name": name, "type": group.kind, "position": position})
    });
    Ok(Some(json!({
        "kind": ItemKind::Group, "items": groups.collect::<Vec<_>>(), "profile": name,
        "note": "They come from the config of the profile. A script can change them.",
    })))
}

/// As the row has it, all that does not apply to its type included.
pub(super) fn group_of(row: &Json) -> Json {
    let columns = GROUP_COLUMNS
        .iter()
        .filter(|column| !row[**column].is_null());
    let columns = columns.map(|column| ((*column).to_owned(), row[*column].clone()));
    let mut group: Map<_, _> = columns.collect();
    for (key, value) in row["definition"].as_object().into_iter().flatten() {
        group.entry(key).or_insert_with(|| value.clone());
    }
    group.into()
}

/// The other way round, where `stored` is what the definition had.
fn group_row(mut group: Map<String, Json>, stored: &Json) -> Answer<Json> {
    let name = proxies::name(&json!({"name": group.get("name")}));
    let mut row = json!({"name": name});
    for column in &GROUP_COLUMNS[1..] {
        row[*column] = group.shift_remove(*column).unwrap_or_default();
    }
    not_blank("type", text(&row, "type"))?;
    group.shift_remove("name");
    let is_known = |key: &str| GROUP_OPTIONS.iter().any(|(option, ..)| *option == key);
    if let Some(key) = group
        .keys()
        .find(|key| !is_known(key) && stored.get(key.as_str()).is_none())
    {
        return Err(no(format!("FlClash knows no \"{key}\" of a group")));
    }
    row["definition"] = group.into();
    Ok(row)
}

pub(super) enum GroupEdit {
    Add(Map<String, Json>, Option<usize>),
    Change(String, Map<String, Json>),
    Delete(String),
}

pub(super) async fn edit_group(
    engine: &Arc<Engine>,
    asker: Asker,
    edit: GroupEdit,
    profile: Option<String>,
    given: Option<String>,
) -> Answer<Changed> {
    let named = engine.profile_named(profile.as_deref(), View::Whole);
    let (profile, profile_name) = named.await?;
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        custom(conn, profile)?;
        let groups = kept(conn, ItemKind::Group, profile)?;
        let (own, was, row, command) = match edit {
            GroupEdit::Add(group, position) => {
                let mut row = group_row(group, &Json::Null)?;
                row["id"] = fresh_id().into();
                let last = groups.len() + 1;
                let at = position.unwrap_or(last);
                if !(1..=last).contains(&at) {
                    let why = format!("There is no position {at}: there are {} groups", last - 1);
                    return Err(no(why));
                }
                let after = at.checked_sub(2).map(|before| groups[before].id());
                let runs = json!([{"after": after, "rows": [row]}]);
                let insert = json!({"profile": profile, "runs": runs});
                (None, None, Some(row), ("groups.insert", insert))
            }
            GroupEdit::Change(name, group) => {
                let stored = one("group", &name, &groups)?;
                let row = group_row(group, &stored.row["definition"])?;
                let id = stored.id();
                let update = json!({"id": id, "set": row});
                let was = Some(stored.name);
                (Some(id), was, Some(row), ("groups.update", update))
            }
            GroupEdit::Delete(name) => {
                let group = one("group", &name, &groups)?;
                let id = group.id();
                let delete = json!({"profile": profile, "ids": [id]});
                (Some(id), Some(group.name), None, ("groups.delete", delete))
            }
        };
        let new = row.map(|row| text(&row, "name").to_owned());
        let renamed = new.clone().filter(|new| Some(new) != was.as_ref());
        if let Some(name) = &renamed {
            is_free(conn, name, Renamed::Group(profile, own))?;
        }
        let now = version(state, Of::Whole(profile))?;
        let basis = basis(state, Some(profile), None)?;
        let (settings, params) = (state.settings(), command.1.clone());
        let setup = state.tried(|tx| {
            match command.0 {
                "groups.insert" => groups::insert(tx, taken(params)?)?,
                "groups.update" => {
                    groups::update(tx, taken(params)?)?;
                }
                _ => {
                    deletion::groups(tx, taken(params)?)?;
                }
            }
            Setup::read(tx, settings, Some(profile))
        })?;
        let guard = guard(renamed, Renamed::Group(profile, own));
        let name = new.or(was);
        Ok((name, command, setup, basis, guard, now))
    });
    let (name, command, setup, basis, guard, now) = read.await?;
    let expected = expected(asker, given, now)?;
    previews::check(&engine.sources, setup, None).await?;
    let is_deleted = command.0 == "groups.delete";
    let of = Of::Whole(profile);
    let checked = Checked {
        over: Over::Stored { of, expected },
        basis: Some(basis),
        guard,
        command,
        users: vec![profile],
    };
    let (changed, deleted) = store(engine, asker, checked).await?;
    let changed = changed.with("name", name).with("profile", profile_name);
    Ok(match is_deleted {
        true => changed.with("also_deleted", deleted),
        false => changed,
    })
}

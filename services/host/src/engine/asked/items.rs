//! The scripts, the user's own nodes, the groups, and what there is to know of profiles and rule
//! sets to manage them.

mod groups;
mod nodes;

use std::collections::BTreeSet;
use std::fs;
use std::sync::Arc;

use concord_config::yaml::parse_document;
use concord_config::ConfigError;
use concord_proto::ApiError;
use query::offered::Needs;
use query::{named, View};
use rusqlite::Connection;
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};

use super::given::{Changed, ItemKind, ItemsAsked};
use super::rules::RuleSets;
#[cfg(any(test, extension))]
use super::updates::Updated;
use super::writing::{applied, basis, expected, stale, write};
use super::writing::{Basis, Guard, Of, Over, WhyNot, Write};
use super::{name_taken, no, taken, Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::previews;
use crate::fetch::Staged;
use crate::files::{read_text, resolve, script_entry, write_staged};
use crate::making::on_parse_stack;
use crate::mask;
use crate::profiles::shown;
use crate::queries::{self, Empty, Names, Profile};
use crate::recipe::{id, is_reserved, row, rows, text, Setup};
use crate::run::status::now;
use crate::schema::{CUSTOM_PROXIES, PROFILES, SCRIPTS};
use crate::settings::legacy::fresh_id;
use crate::state::State;
use crate::updates::Item;
use crate::{proxies, Result};
use groups::{custom, edit_group, group_of, GroupEdit};
use nodes::{add_node, change_node, delete_node};

/// All that can be done to one. `profile` is the current one unless given.
#[derive(Deserialize)]
#[serde(tag = "does", deny_unknown_fields)]
pub(super) enum ItemEdit {
    AddScript {
        name: String,
        content: String,
    },
    RenameScript {
        name: String,
        new_name: String,
        version: Option<String>,
    },
    RewriteScript {
        name: String,
        content: String,
        new_name: Option<String>,
        version: Option<String>,
    },
    DeleteScript {
        name: String,
        version: Option<String>,
    },
    UseScript {
        name: String,
        profile: Option<String>,
        version: Option<String>,
    },
    StopScript {
        profile: Option<String>,
        version: Option<String>,
    },
    AddNode {
        content: String,
    },
    ChangeNode {
        name: String,
        content: String,
        version: Option<String>,
    },
    DeleteNode {
        name: String,
        version: Option<String>,
    },
    AddGroup {
        content: String,
        profile: Option<String>,
        position: Option<usize>,
        version: Option<String>,
    },
    ChangeGroup {
        name: String,
        content: String,
        profile: Option<String>,
        version: Option<String>,
    },
    DeleteGroup {
        name: String,
        profile: Option<String>,
        version: Option<String>,
    },
}

impl ItemEdit {
    pub fn of(mut given: Map<String, Json>) -> Answer<Self> {
        let mut word = |name: &str| {
            let word = given.shift_remove(name);
            let word = word.as_ref().and_then(Json::as_str).map(str::to_owned);
            word.ok_or_else(|| ApiError::invalid_field(name, format!("{name} is missing")))
        };
        let (kind, action) = (word("kind")?, word("action")?);
        let does = match (kind.as_str(), action.as_str()) {
            ("script", "add") => "AddScript",
            ("script", "change") if given.contains_key("content") => "RewriteScript",
            ("script", "change") => "RenameScript",
            ("script", "delete") => "DeleteScript",
            ("script", "use") => "UseScript",
            ("script", "stop_using") => "StopScript",
            ("node", "add") => "AddNode",
            ("node", "change") => "ChangeNode",
            ("node", "delete") => "DeleteNode",
            ("group", "add") => "AddGroup",
            ("group", "change") => "ChangeGroup",
            ("group", "delete") => "DeleteGroup",
            _ => {
                let why = format!("{action} is nothing to do to a {kind}");
                return Err(ApiError::invalid_field("action", why));
            }
        };
        if given.contains_key("does") {
            return Err(ApiError::invalid_field("does", "unknown field `does`"));
        }
        given.insert("does".into(), does.into());
        taken(given.into())
    }
}

/// A script, a node, a group or a profile, by the name whoever asks may see.
#[derive(Clone)]
struct Kept {
    name: String,
    row: Json,
}

impl Kept {
    fn id(&self) -> i64 {
        id(&self.row)
    }
}

fn profile_name(row: &Json) -> String {
    shown(id(row), text(row, "label"), text(row, "url"))
}

/// `profile` is whose groups.
fn kept(conn: &Connection, kind: ItemKind, profile: i64) -> Result<Vec<Kept>> {
    let all = |table| queries::all(table)(conn, Empty {});
    let (found, name): (_, fn(&Json) -> String) = match kind {
        ItemKind::Script => (all(&SCRIPTS)?, |row| text(row, "label").to_owned()),
        ItemKind::Node => (all(&CUSTOM_PROXIES)?, |row| {
            proxies::name(&row["definition"])
        }),
        ItemKind::Group => (queries::groups(conn, Profile { profile })?, |row| {
            text(row, "name").to_owned()
        }),
        ItemKind::Profile => (all(&PROFILES)?, profile_name),
        ItemKind::RuleSet => return Ok(vec![]),
    };
    let found = rows(found).into_iter();
    Ok(found
        .map(|row| Kept {
            name: name(&row),
            row,
        })
        .collect())
}

fn one(entity: &str, name: &str, all: &[Kept]) -> Answer<Kept> {
    let id = |kept: &Kept| Some(kept.id().to_string());
    named(entity, name, all, |kept| &kept.name, id).cloned()
}

fn script_users(profiles: &[Kept], script: i64) -> Vec<Kept> {
    let users = profiles.iter();
    let users = users.filter(|profile| profile.row["script_id"] == script);
    users.cloned().collect()
}

/// Of `ids`, which are of profiles.
fn among(profiles: &[Kept], ids: &[i64]) -> Vec<Kept> {
    let named = profiles.iter();
    let named = named.filter(|profile| ids.contains(&profile.id()));
    named.cloned().collect()
}

fn names(of: &[Kept]) -> Vec<String> {
    of.iter().map(|kept| kept.name.clone()).collect()
}

pub(super) fn not_blank<'a>(field: &str, text: &'a str) -> Answer<&'a str> {
    let what = match field {
        "new_name" => "new name",
        "url" => "link",
        field => field,
    };
    match text.trim() {
        "" => Err(ApiError::invalid_field(
            field,
            format!("The {what} is empty"),
        )),
        text => Ok(text),
    }
}

/// Refuses while these profiles use it.
pub(super) fn unused(conn: &Connection, users: &[i64]) -> Result<()> {
    if users.is_empty() {
        return Ok(());
    }
    let users = names(&among(&kept(conn, ItemKind::Profile, 0)?, users)).join(", ");
    let why = format!("Nothing was deleted. These profiles still use it: {users}");
    Err(ApiError::rejected_because("in_use", why).into())
}

/// A mapping in YAML, of which JSON is a part.
async fn mapping(content: String) -> Answer<Map<String, Json>> {
    let read = on_parse_stack(move || {
        // Of a whole config it would leave out keys with an anchor.
        let read = parse_document(content.trim_start_matches('\u{feff}'))?;
        let has_rules = read.rules.is_some() || read.root.contains_key("rules");
        Ok::<_, ConfigError>((has_rules, Json::from(read.root).to_string()))
    });
    let wrong = |why: String| ApiError::invalid_field("content", why);
    let (has_rules, text) = read.await?.map_err(|error| wrong(error.to_string()))?;
    if has_rules {
        return Err(no("FlClash knows no \"rules\" of a node or a group"));
    }
    // It takes nothing nested deeper than what reads the row later does.
    serde_json::from_str(&text).map_err(|error| wrong(error.to_string()))
}

fn staged(engine: &Engine, content: &str) -> Answer<Staged> {
    let home = &engine.sources.host.home;
    let staged = Staged::new(home)?;
    write_staged(home, &staged.entry, content)?;
    Ok(staged)
}

/// What is to have a new name, each with the row that has it so far.
#[derive(Clone, Copy)]
enum Renamed {
    Node(Option<i64>),
    Group(i64, Option<i64>),
}

/// Where a config names an outbound, a node and a group of one name could not be told apart.
fn is_free(conn: &Connection, name: &str, of: Renamed) -> Result<()> {
    not_blank("name", name)?;
    let is_node = matches!(of, Renamed::Node(_));
    if is_reserved(name) || (is_node && name == "GLOBAL") {
        return Err(no(format!("\"{name}\" is a name of the Core's own")).into());
    }
    let taken = |by: String| name_taken(format!("There is already a {by} called \"{name}\""));
    let (own_node, own_group) = match of {
        Renamed::Node(own) => (own, None),
        Renamed::Group(_, own) => (None, own),
    };
    let is_other = |kept: &Kept, own| kept.name == name && Some(kept.id()) != own;
    let nodes = kept(conn, ItemKind::Node, 0)?;
    if nodes.iter().any(|node| is_other(node, own_node)) {
        return Err(taken("node".into()).into());
    }
    for profile in kept(conn, ItemKind::Profile, 0)? {
        let concerns = match of {
            Renamed::Node(_) => profile.row["type"] == "custom",
            Renamed::Group(of, _) => profile.id() == of,
        };
        if concerns
            && kept(conn, ItemKind::Group, profile.id())?
                .iter()
                .any(|group| is_other(group, own_group))
        {
            let by = format!("group of the profile \"{}\"", profile.name);
            return Err(taken(by).into());
        }
    }
    Ok(())
}

fn guard(name: Option<String>, of: Renamed) -> Guard {
    Box::new(move |state| match name {
        Some(name) => is_free(&state.database.conn, &name, of),
        None => Ok(()),
    })
}

pub(super) async fn list(engine: &Arc<Engine>, asker: Asker, given: ItemsAsked) -> Answer<Json> {
    let view = asker.sees(engine)?;
    let ItemsAsked {
        kind,
        name,
        profile,
        current,
    } = given;
    if profile.is_some() && kind != ItemKind::Group {
        let why = "only groups are of a profile";
        return Err(ApiError::invalid_field("profile", why));
    }
    if kind == ItemKind::RuleSet {
        return rule_sets(engine, view, name).await;
    }
    let own = match current && kind == ItemKind::Profile {
        true => Some(engine.profile_named(None, view).await?.0),
        false => None,
    };
    let of = match kind {
        ItemKind::Group => Some(engine.profile_named(profile.as_deref(), view).await?),
        _ => None,
    };
    if let (Some((id, profile)), None) = (&of, &name) {
        if let Some(listed) = groups::of_text(engine, *id, profile, view).await? {
            return Ok(listed);
        }
    }
    #[cfg(any(test, extension))]
    let results = engine.clone();
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let profile = of.as_ref().map_or(0, |(id, _)| *id);
        if kind == ItemKind::Group {
            custom(conn, profile)?;
        }
        let mut all = kept(conn, kind, profile)?;
        for kept in &mut all {
            kept.name = view.row(kept.name.clone());
        }
        let entity = json!(kind);
        let entity = entity.as_str().unwrap_or_default();
        let found = match own {
            Some(own) => {
                let found = all.iter().find(|kept| kept.id() == own).cloned();
                Some(found.ok_or_else(|| ApiError::not_found(entity, own.to_string())))
            }
            None => name.map(|name| one(entity, &name, &all)),
        };
        let found = found.transpose()?;
        let used = match kind {
            ItemKind::Node => {
                let asked = found.as_ref().map_or(&all[..], std::slice::from_ref);
                let asked = asked
                    .iter()
                    .map(|node| proxies::name(&node.row["definition"]));
                queries::used_proxies(conn, &Names::of(asked))?
            }
            _ => vec![],
        };
        let profiles = kept(conn, ItemKind::Profile, 0)?;
        let told = |kept: &Kept| {
            #[allow(unused_mut, reason = "only an app with an extension adds to it")]
            let mut item = item(state, kind, kept, &profiles, &used)?;
            #[cfg(any(test, extension))]
            if kind == ItemKind::Profile {
                let of = Updated::Item(Item::Profile(kept.id()));
                item["last_update"] = last_update(&results, &of);
            }
            Ok::<_, ApiError>(item)
        };
        let place = |item: &mut Json, at: usize| {
            if kind == ItemKind::Group {
                item["position"] = (at + 1).into();
            }
        };
        let mut answer = json!({"kind": kind});
        match found {
            None => {
                let mut items = all.iter().map(told).collect::<Answer<Vec<_>>>()?;
                let numbered = items.iter_mut().enumerate();
                numbered.for_each(|(at, item)| place(item, at));
                answer["items"] = items.into();
                #[cfg(any(test, extension))]
                if kind == ItemKind::Profile {
                    let left = all.iter().map(|kept| Item::Profile(kept.id()));
                    let left = left.map(Updated::Item).collect();
                    let is_profile = |of: &Updated| matches!(of, Updated::Item(Item::Profile(_)));
                    results.results.keep(is_profile, &left);
                }
            }
            Some(found) => {
                let mut item = told(&found)?;
                let at = all.iter().position(|kept| kept.id() == found.id());
                place(&mut item, at.unwrap_or_default());
                whole(state, kind, &found, view, &mut item)?;
                let fields = item.as_object_mut().map(std::mem::take);
                for (field, value) in fields.unwrap_or_default() {
                    answer[field] = value;
                }
            }
        }
        if let Some((profile, name)) = of {
            answer["profile"] = name.into();
            if view == View::Whole {
                answer["version"] = Of::Whole(profile).version(state)?.into();
            }
        }
        Ok(answer)
    });
    read.await
}

fn item(
    state: &State,
    kind: ItemKind,
    kept: &Kept,
    profiles: &[Kept],
    used: &[(i64, BTreeSet<String>)],
) -> Answer<Json> {
    let conn = &state.database.conn;
    let (id, row) = (kept.id(), &kept.row);
    let time = |column: &str| row[column].as_i64().map(|seconds| seconds * 1000);
    Ok(match kind {
        ItemKind::Script => {
            let path = resolve(&state.database.home.files, &script_entry(id));
            json!({
                "name": kept.name,
                "id": id.to_string(),
                "size": fs::metadata(path).ok().map(|file| file.len()),
                "link": row["url"],
                "updated_at": time("last_update_time"),
                "used_by": names(&script_users(profiles, id)),
            })
        }
        ItemKind::Node => {
            let name = proxies::name(&row["definition"]);
            let users = used.iter().filter(|(_, used)| used.contains(&name));
            let users: Vec<_> = users.map(|(profile, _)| *profile).collect();
            json!({
                "name": kept.name,
                "id": id.to_string(),
                "type": row["definition"]["type"],
                "used_by": names(&among(profiles, &users)),
            })
        }
        ItemKind::Group => json!({"name": kept.name, "type": row["type"]}),
        _ => {
            let script = row["script_id"].as_i64();
            let script = script.map(|script| crate::recipe::row(conn, &SCRIPTS, script));
            let script = script.transpose()?.flatten();
            let users = match row["type"] == "custom" {
                true => vec![],
                false => queries::provider_users(conn, queries::Named::of(profile_name(row)))?,
            };
            json!({
                "name": kept.name,
                "id": id.to_string(),
                "type": row["type"],
                "current": state.settings().current_profile() == Some(id),
                "script": script.map(|script| text(&script, "label").to_owned()),
                "used_by": names(&among(profiles, &users)),
                "updated_at": time("last_update_date"),
                "updating": state.downloads.is_any_for(Item::Profile(id)),
            })
        }
    })
}

/// What is only told of one: its text, and the version to change it by.
fn whole(state: &State, kind: ItemKind, of: &Kept, view: View, item: &mut Json) -> Answer<()> {
    let (id, row) = (of.id(), &of.row);
    let version = match kind {
        ItemKind::Script => Some(Of::Script(id)),
        ItemKind::Node => Some(Of::Node(id)),
        ItemKind::Profile => Some(Of::Whole(id)),
        _ => None,
    };
    if view == View::Whole {
        if let Some(version) = version {
            item["version"] = version.version(state)?.into();
        }
        if kind == ItemKind::Profile {
            item["text_version"] = match row["type"] == "custom" {
                true => Json::Null,
                false => Of::Text(id).version(state)?.into(),
            };
        }
    }
    match kind {
        ItemKind::Script if view == View::Whole => {
            let path = resolve(&state.database.home.files, &script_entry(id));
            item["text"] = read_text(&path)?.unwrap_or_default().into();
        }
        ItemKind::Node => {
            item["text"] = definition("proxies", row["definition"].clone(), view)?.into();
        }
        ItemKind::Group => {
            item["text"] = definition("proxy-groups", group_of(row), view)?.into();
        }
        _ => {}
    }
    Ok(())
}

/// `section` is where a config has it, which decides what is hidden.
fn definition(section: &str, of: Json, view: View) -> Answer<String> {
    if view == View::Masked {
        let config = Json::from_iter([(section, json!([of]))]).to_string();
        let masked = mask::masked(&config).map_err(no)?;
        let masked: Json = serde_json::from_str(&masked).map_err(super::internal)?;
        return Ok(format!("{:#}", masked[section][0]));
    }
    Ok(format!("{of:#}"))
}

#[cfg(any(test, extension))]
fn last_update(engine: &Engine, of: &Updated) -> Json {
    let Some(last) = engine.results.of(of) else {
        return Json::Null;
    };
    let mut told = json!({"ok": last.error.is_none(), "ended_at": last.ended_at});
    if let Some(error) = last.error {
        told["error"] = error.into();
    }
    told
}

async fn rule_sets(engine: &Arc<Engine>, view: View, name: Option<String>) -> Answer<Json> {
    let sets = RuleSets::read(engine, view).await?;
    let mut answer = json!({"kind": ItemKind::RuleSet});
    let is_whole = name.is_none();
    let sets = match name {
        Some(name) => RuleSets {
            all: vec![sets.one(&name)?],
            without_core: None,
        },
        None => sets,
    };
    let told = sets.all.into_iter().map(|set| {
        let mut told = json!({"name": set.name});
        if let Some(id) = set.id() {
            told["id"] = id.to_string().into();
            told["link"] = set.link.clone().into();
            told["updating"] = set.is_updating.into();
        }
        #[cfg(any(test, extension))]
        {
            told["last_update"] = last_update(engine, &set.of);
        }
        told
    });
    let mut told: Vec<_> = told.collect();
    if is_whole {
        answer["items"] = told.into();
    } else if let Some(Json::Object(fields)) = told.pop() {
        fields
            .into_iter()
            .for_each(|(field, value)| answer[field] = value);
    }
    if let Some(why) = sets.without_core {
        let why = why.message;
        answer["note"] = format!("Those of the profile itself are left out: {why}").into();
    }
    Ok(answer)
}

/// A change that may be stored, for all that was looked at before.
struct Checked {
    over: Over,
    basis: Option<Basis>,
    guard: Guard,
    command: (&'static str, Json),
    /// The profiles it changes.
    users: Vec<i64>,
}

async fn store(engine: &Arc<Engine>, asker: Asker, checked: Checked) -> Answer<(Changed, Json)> {
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: checked.over,
        basis: checked.basis,
        guard: checked.guard,
        commands: vec![checked.command],
    };
    let mut saved = write(engine, change).await?;
    let answer = saved.answers.pop().unwrap_or_default();
    let current = engine.sources.shown()?.0.current_profile();
    let is_used = current.is_some_and(|current| checked.users.contains(&current));
    let why_not = (!is_used).then_some(WhyNot::Unused("The current profile does not use it."));
    Ok((applied(engine, saved, why_not, false).await, answer))
}

/// A profile that uses what changes, with the change and without it.
struct Trial {
    name: String,
    changed: Setup,
    stored: Setup,
}

/// Whether any profile uses it. One that does not load without the change either says nothing
/// against it.
async fn check_users(engine: &Engine, trials: Vec<Trial>) -> Answer<bool> {
    let is_used = !trials.is_empty();
    let mut is_checked = false;
    for trial in trials {
        let Err(why) = previews::check(&engine.sources, trial.changed, None).await else {
            is_checked = true;
            continue;
        };
        let without = previews::check(&engine.sources, trial.stored, None).await;
        if without.is_ok() {
            let (name, why) = (trial.name, why.message);
            return Err(no(format!(
                "Nothing was saved. The profile \"{name}\" would no longer load: {why}"
            )));
        }
    }
    if is_used && !is_checked {
        return Err(no(
            "Nothing was saved. No profile that uses it loads, so it cannot be checked. Repair \
             the profile first.",
        ));
    }
    Ok(is_used)
}

fn version(state: &State, of: Of) -> Answer<String> {
    of.version(state)?.ok_or_else(stale)
}

pub(super) async fn edit(
    engine: &Arc<Engine>,
    asker: Asker,
    given: Map<String, Json>,
) -> Answer<Changed> {
    match ItemEdit::of(given)? {
        ItemEdit::AddScript { name, content } => add_script(engine, asker, name, content).await,
        ItemEdit::RenameScript {
            name,
            new_name,
            version,
        } => change_script(engine, asker, name, Some(new_name), None, version).await,
        ItemEdit::RewriteScript {
            name,
            content,
            new_name,
            version,
        } => change_script(engine, asker, name, new_name, Some(content), version).await,
        ItemEdit::DeleteScript { name, version } => {
            delete_script(engine, asker, name, version).await
        }
        ItemEdit::UseScript {
            name,
            profile,
            version,
        } => bind_script(engine, asker, Some(name), profile, version).await,
        ItemEdit::StopScript { profile, version } => {
            bind_script(engine, asker, None, profile, version).await
        }
        ItemEdit::AddNode { content } => add_node(engine, asker, content).await,
        ItemEdit::ChangeNode {
            name,
            content,
            version,
        } => change_node(engine, asker, name, content, version).await,
        ItemEdit::DeleteNode { name, version } => delete_node(engine, asker, name, version).await,
        ItemEdit::AddGroup {
            content,
            profile,
            position,
            version,
        } => {
            let edit = GroupEdit::Add(mapping(content).await?, position);
            edit_group(engine, asker, edit, profile, version).await
        }
        ItemEdit::ChangeGroup {
            name,
            content,
            profile,
            version,
        } => {
            let edit = GroupEdit::Change(name, mapping(content).await?);
            edit_group(engine, asker, edit, profile, version).await
        }
        ItemEdit::DeleteGroup {
            name,
            profile,
            version,
        } => edit_group(engine, asker, GroupEdit::Delete(name), profile, version).await,
    }
}

async fn add_script(
    engine: &Arc<Engine>,
    asker: Asker,
    name: String,
    content: String,
) -> Answer<Changed> {
    let label = not_blank("name", &name)?;
    let new = fresh_id();
    let staged = staged(engine, &content)?;
    let row = json!({"id": new, "label": label, "last_update_time": now() / 1000});
    let checked = Checked {
        over: Over::Adds(Of::Script(new)),
        basis: None,
        guard: Box::new(|_| Ok(())),
        command: ("scripts.create", json!({"row": row, "file": staged.entry})),
        users: vec![],
    };
    let (changed, _) = store(engine, asker, checked).await?;
    Ok(changed.with("name", label).with("checked", false))
}

async fn change_script(
    engine: &Arc<Engine>,
    asker: Asker,
    name: String,
    new_name: Option<String>,
    content: Option<String>,
    given: Option<String>,
) -> Answer<Changed> {
    let label = new_name.as_deref().map(|name| not_blank("new_name", name));
    let label = label.transpose()?.map(str::to_owned);
    let staged = content
        .map(|content| staged(engine, &content))
        .transpose()?;
    let entry = staged.as_ref().map(|staged| staged.entry.clone());
    let trial = entry.clone();
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let script = one("script", &name, &kept(conn, ItemKind::Script, 0)?)?;
        if trial.is_some() && !text(&script.row, "url").is_empty() {
            let name = script.name;
            return Err(no(format!(
                "\"{name}\" comes from a link, whose next update would replace the text"
            )));
        }
        let users = script_users(&kept(conn, ItemKind::Profile, 0)?, script.id());
        let mut trials = vec![];
        for user in users.iter().filter(|_| trial.is_some()) {
            let setup = || Setup::read(conn, state.settings(), Some(user.id()));
            trials.push(Trial {
                name: user.name.clone(),
                changed: setup()?.with_script(trial.clone().unwrap_or_default()),
                stored: setup()?,
            });
        }
        let now = version(state, Of::Script(script.id()))?;
        Ok((script, users, trials, now))
    });
    let (script, users, trials, current) = read.await?;
    let expected = expected(asker, given, current)?;
    let is_checked = check_users(engine, trials).await?;
    let mut set = json!({});
    if let Some(label) = &label {
        set["label"] = label.as_str().into();
    }
    if entry.is_some() {
        set["last_update_time"] = (now() / 1000).into();
    }
    let id = script.id();
    let update = json!({"id": id, "set": set, "file": entry});
    let of = Of::Script(id);
    let checked = Checked {
        over: Over::Stored { of, expected },
        basis: None,
        guard: Box::new(|_| Ok(())),
        command: ("scripts.update", update),
        users: users.iter().map(Kept::id).collect(),
    };
    let (changed, _) = store(engine, asker, checked).await?;
    let changed = changed.with("name", label.unwrap_or(script.name));
    let changed = changed.with("affected", names(&users));
    Ok(changed.with("checked", is_checked))
}

async fn delete_script(
    engine: &Arc<Engine>,
    asker: Asker,
    name: String,
    given: Option<String>,
) -> Answer<Changed> {
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let script = one("script", &name, &kept(conn, ItemKind::Script, 0)?)?;
        let users = script_users(&kept(conn, ItemKind::Profile, 0)?, script.id());
        let now = version(state, Of::Script(script.id()))?;
        Ok((script, users, now))
    });
    let (script, users, now) = read.await?;
    let checked = Checked {
        over: Over::Stored {
            of: Of::Script(script.id()),
            expected: expected(asker, given, now)?,
        },
        basis: None,
        guard: Box::new(|_| Ok(())),
        command: ("scripts.delete", json!({"id": script.id()})),
        users: users.iter().map(Kept::id).collect(),
    };
    let (changed, _) = store(engine, asker, checked).await?;
    let changed = changed.with("name", script.name);
    Ok(changed.with("affected", names(&users)))
}

/// Without a script the profile goes on without one.
async fn bind_script(
    engine: &Arc<Engine>,
    asker: Asker,
    script: Option<String>,
    profile: Option<String>,
    given: Option<String>,
) -> Answer<Changed> {
    let named = engine.profile_named(profile.as_deref(), View::Whole);
    let (profile, profile_name) = named.await?;
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let own = row(conn, &PROFILES, profile)?.ok_or_else(stale)?;
        if own["type"] == "custom" {
            return Err(no("A custom profile takes no script."));
        }
        let scripts = kept(conn, ItemKind::Script, 0)?;
        let was = scripts
            .iter()
            .find(|script| own["script_id"] == script.id());
        let was = was.map(|script| script.name.clone());
        let now = version(state, Of::Whole(profile))?;
        let Some(name) = script else {
            return Ok((None, was, now));
        };
        let script = one("script", &name, &scripts)?;
        let setup = Setup::read(conn, state.settings(), Some(profile))?;
        let setup = setup.with_script(script_entry(script.id()));
        let basis = basis(state, Some(profile), Some(script.id()))?;
        Ok((Some((script, setup, basis)), was, now))
    });
    let (script, was, now) = read.await?;
    let expected = expected(asker, given, now)?;
    let (script, basis) = match script {
        Some((script, setup, basis)) => {
            previews::check(&engine.sources, setup, None).await?;
            (Some(script), Some(basis))
        }
        None => (None, None),
    };
    let bound = script.as_ref().map(Kept::id);
    let of = Of::Whole(profile);
    let checked = Checked {
        over: Over::Stored { of, expected },
        basis,
        guard: Box::new(|_| Ok(())),
        command: (
            "profiles.update",
            json!({"id": profile, "set": {"script_id": bound}}),
        ),
        users: vec![profile],
    };
    let (changed, _) = store(engine, asker, checked).await?;
    let name = script.map(|script| script.name);
    let changed = changed.with("name", name).with("was", was);
    Ok(changed.with("profile", profile_name))
}

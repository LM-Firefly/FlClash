//! The MITM modules.

use std::sync::Arc;

use concord_proto::types::MitmModuleView;
use concord_proto::ApiError;
use query::offered::Needs;
use query::{in_all, named, View};
use serde_json::{json, Map, Value as Json};

use super::given::{AddModule, Changed, DeleteModule, EditModule, Nothing, One, SwitchModule};
use super::writing::{applied, expected, version, write, Of, Over, Saved, WhyNot, Write};
use super::{name_taken, no, Answer, Asker};
use crate::engine::control::Engine;
use crate::fetch::{described, Staged};
use crate::files::{text_of_module, write_staged};
use crate::making::on_parse_stack;
use crate::modules::Read;
use crate::queries::{self, Empty};
use crate::recipe::modules::{definition, view};
use crate::recipe::{id, row, rows, text, Core, HostFacts};
use crate::schema::MITM_MODULES;
use crate::settings::legacy::fresh_id;
use crate::state::State;
use crate::updates::{no_core, Now};
use crate::Result;

const MITM_OFF: &str = "HTTPS decryption is off, so no module takes effect. It can only be turned \
    on in FlClash itself, under Tools > HTTPS decryption.";
const UNREADABLE: &str = "Its text cannot be read";

#[derive(Clone)]
struct Module {
    row: Json,
    text: Option<String>,
}

pub(super) fn version_of(state: &State, id: i64) -> Result<Option<String>> {
    let row = row(&state.database.conn, &MITM_MODULES, id)?;
    Ok(row.map(|row| Module::read(state, row).version()))
}

impl Module {
    fn read(state: &State, row: Json) -> Self {
        let text = text_of_module(&state.database.home.files, id(&row));
        Module { row, text }
    }

    fn version(&self) -> String {
        let columns = ["id", "name", "url", "enabled", "arguments"];
        let columns = columns.map(|column| &self.row[column]);
        version(json!(["module", columns, self.text]))
    }

    /// `status` is the Core's of it. The user's own values and the rest of its link may be
    /// secrets, also where the Core quotes them.
    fn told(&self, host: &HostFacts, status: &Json, is_whole: bool) -> Json {
        let row = &self.row;
        let read = match &self.text {
            Some(text) => definition(host, row, text),
            None => Err(UNREADABLE.to_owned()),
        };
        let mut told = json!({
            "name": row["name"],
            "id": id(row).to_string(),
            "description": text(row, "description"),
            "link": row["url"],
            "enabled": row["enabled"] == 1,
            "has_scripts": row["scripts"] != 0,
            "in_force": status["inForce"],
            "off_by": status["off"]["reason"],
        });
        let arguments = read.as_ref().map(|read| &read.arguments[..]);
        let arguments = arguments.unwrap_or_default().iter().map(|argument| {
            let mut told = json!({"name": argument.name});
            if is_whole {
                let set = &row["arguments"][&argument.name];
                let value = set.as_str().unwrap_or(&argument.default);
                told["value"] = value.into();
                told["default"] = argument.default.as_str().into();
                told["kind"] = json!(argument.kind);
            }
            told
        });
        told["arguments"] = arguments.collect();
        let listed = |name: &str| status[name].as_array().into_iter().flatten();
        let files = listed("resources").zip(1..);
        let missing = files.filter(|(file, _)| file["state"] != "ok");
        let missing = missing.map(|(file, number)| {
            let (state, error) = (&file["state"], &file["error"]);
            match is_whole {
                true => json!({"url": file["url"], "state": state, "error": error}),
                // Its link is filled with the user's own values.
                false => json!({"number": number, "state": state, "error": error["reason"]}),
            }
        });
        told["files_not_there"] = missing.collect();
        let problem = read.err().map(Json::from);
        let problem = problem.or_else(|| status.get("problem").cloned());
        let refused: Vec<_> = listed("refusedRules").cloned().collect();
        if !is_whole {
            told["not_taken_count"] = (refused.len() + usize::from(problem.is_some())).into();
            return in_all(told);
        }
        told["problem"] = json!(problem);
        told["refused_rules"] = refused.into();
        told["version"] = self.version().into();
        told
    }
}

fn asks(view: &MitmModuleView) -> bool {
    Read::of(&view.declared_scripts, view.asks_consent).asks()
}

/// The lines the Core cannot take, each as written.
fn refused<'a>(view: &'a MitmModuleView, text: &'a str) -> Vec<(&'a str, String)> {
    let lines: Vec<_> = text.lines().collect();
    let issues = view.issues.values().flatten();
    let issues = issues.map(|issue| {
        let at = issue.index as usize;
        let line = lines.get(at.saturating_sub(1)).copied().unwrap_or_default();
        (line, format!("line {at}: {}", issue.message))
    });
    issues.collect()
}

/// Masked, only by the name its text gives: any other is taken from its link.
async fn installed(engine: &Engine, view: View) -> Answer<Vec<Module>> {
    let read = engine.sources.state.run(|state| {
        let all = rows(queries::all(&MITM_MODULES)(&state.database.conn, Empty {})?);
        let all = all.into_iter().map(|row| Module::read(state, row));
        Ok(all.collect::<Vec<_>>())
    });
    let mut all = read.await?;
    if view == View::Whole {
        return Ok(all);
    }
    let host = engine.sources.host.clone();
    let named = on_parse_stack(move || {
        for Module { row, text } in &mut all {
            let read = text
                .as_ref()
                .and_then(|text| definition(&host, row, text).ok());
            row["name"] = json!(view.row(read.and_then(|read| read.meta.name)));
        }
        all
    });
    named.await
}

/// Each by the name its text gives, for who answers while the app is closed.
#[cfg(any(test, extension))]
pub(crate) async fn handed(engine: &Engine) -> Answer<Vec<mcp::handed::Module>> {
    let all = installed(engine, View::Masked).await?.into_iter();
    let handed = all.map(|Module { row, .. }| mcp::handed::Module {
        id: id(&row),
        name: row["name"].as_str().map(str::to_owned),
        enabled: row["enabled"] == 1,
    });
    Ok(handed.collect())
}

async fn module(engine: &Engine, view: View, name: &str) -> Answer<Module> {
    let all = installed(engine, view).await?;
    let id = |module: &Module| Some(id(&module.row).to_string());
    let found = named("module", name, &all, |module| text(&module.row, "name"), id);
    found.cloned()
}

fn decrypts(engine: &Engine) -> bool {
    let settings = engine.sources.shown();
    settings.is_ok_and(|(settings, _)| settings.decrypts())
}

async fn told(engine: &Engine, modules: Vec<Module>, view: View) -> Answer<Vec<Json>> {
    let sources = &engine.sources;
    let status = match sources.relay.caller() {
        Some(core) => Core::call(&core, "mitm.moduleStatus", json!({})).await.ok(),
        None => None,
    };
    let status = status.unwrap_or_default();
    let host = sources.host.clone();
    let told = on_parse_stack(move || {
        let of = |module: &Module| {
            let id = id(&module.row).to_string();
            let mut all = status["modules"].as_array().into_iter().flatten();
            let status = all.find(|status| status["name"] == *id);
            module.told(&host, status.unwrap_or(&Json::Null), view == View::Whole)
        };
        modules.iter().map(of).collect()
    });
    told.await
}

pub(super) async fn list(engine: &Arc<Engine>, asker: Asker, _: Nothing) -> Answer<Json> {
    let view = asker.sees(engine)?;
    let modules = told(engine, installed(engine, view).await?, view).await?;
    Ok(json!({"decryption_on": decrypts(engine), "modules": modules}))
}

pub(super) async fn read(engine: &Arc<Engine>, asker: Asker, given: One) -> Answer<Json> {
    let view = asker.sees(engine)?;
    let module = module(engine, view, &given.name).await?;
    let text = module.text.clone().unwrap_or_default();
    let mut read = told(engine, vec![module], view).await?.remove(0);
    read["text"] = text.into();
    Ok(read)
}

async fn viewed(engine: &Engine, row: &Json, text: &str) -> Answer<MitmModuleView> {
    let sources = &engine.sources;
    let core = sources.core().ok_or_else(no_core)?;
    view(&core, &sources.host, row, text).await
}

/// The user agreed to what an assistant turns on by letting it edit.
fn switched(id: i64, on: Option<&MitmModuleView>) -> (&'static str, Json) {
    let mut set = json!({"enabled": i64::from(on.is_some())});
    if on.is_some_and(asks) {
        set["accepted"] = 1.into();
    }
    ("modules.update", json!({"id": id, "set": set}))
}

fn read_of(view: &MitmModuleView) -> Json {
    json!({"scripts": view.declared_scripts.len(), "asks_consent": view.asks_consent})
}

/// Refuses a name another module has, by which neither could be told from the other.
fn is_free(state: &State, own: i64, name: &str) -> Result<()> {
    let all = rows(queries::all(&MITM_MODULES)(&state.database.conn, Empty {})?);
    let mut others = all.iter().filter(|row| id(row) != own);
    if others.any(|row| text(row, "name") == name) {
        return Err(name_taken(format!("There is already a module called \"{name}\"")).into());
    }
    Ok(())
}

async fn stored(
    engine: &Arc<Engine>,
    asker: Asker,
    over: Over,
    named: Option<(i64, String)>,
    commands: Vec<(&'static str, Json)>,
) -> Answer<Saved> {
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over,
        // No other row names a module.
        basis: None,
        guard: Box::new(move |state| match named {
            Some((id, name)) => is_free(state, id, &name),
            None => Ok(()),
        }),
        commands,
    };
    write(engine, change).await
}

async fn in_effect(engine: &Arc<Engine>, saved: Saved, why_not: Option<String>) -> Changed {
    let is_off = !decrypts(engine);
    let why_not = why_not.or_else(|| is_off.then(|| MITM_OFF.to_owned()));
    applied(engine, saved, why_not.map(WhyNot::Pending), false).await
}

pub(super) async fn add(engine: &Arc<Engine>, asker: Asker, given: AddModule) -> Answer<Changed> {
    let id = fresh_id();
    let new = json!({"id": id, "arguments": {}, "resources": {}});
    let (view, mut row) = taken(engine, &new, None, Some(&given.text), None).await?;
    let home = &engine.sources.host.home;
    let staged = Staged::new(home)?;
    write_staged(home, &staged.entry, &given.text)?;
    row.insert("id".into(), id.into());
    let name = row.get("name").cloned();
    let create = json!({
        "row": row,
        "file": staged.entry,
        "read": read_of(&view),
        "first": true,
    });
    let commands = vec![
        ("modules.create", create),
        switched(id, given.enabled.then_some(&view)),
    ];
    let all = commands.len();
    let named = name.as_ref().and_then(Json::as_str);
    let named = named.map(|name| (id, name.to_owned()));
    let saved = stored(engine, asker, Over::Adds(Of::Module(id)), named, commands).await?;
    let why_not = match saved.answers.len() < all {
        true => Some(unswitched(engine, id).await),
        false => None,
    };
    let changed = in_effect(engine, saved, why_not).await;
    Ok(changed.with("name", name))
}

/// It was added, and whether it is on was left to that.
async fn unswitched(engine: &Engine, id: i64) -> String {
    let read = engine.sources.state.run(move |state| {
        let row = row(&state.database.conn, &MITM_MODULES, id)?;
        Ok(row.is_some_and(|row| row["enabled"] == 1))
    });
    let now = match read.await {
        Ok(true) => "It is on now.",
        Ok(false) => "It is off now.",
        Err(_) => "Whether it is on is not known.",
    };
    format!("The module was added, but could not be switched. {now}")
}

pub(super) async fn edit(engine: &Arc<Engine>, asker: Asker, given: EditModule) -> Answer<Changed> {
    let before = module(engine, View::Whole, &given.name).await?;
    let expected = expected(asker, given.version, before.version())?;
    let (row, id) = (&before.row, id(&before.row));
    let new = given.text.as_deref();
    let (view, mut set) = taken(engine, row, Some(&before), new, given.arguments.as_ref()).await?;
    if row["enabled"] == 1 && asks(&view) {
        set.insert("accepted".into(), 1.into());
    }
    let home = &engine.sources.host.home;
    let staged = Staged::new(home)?;
    new.map_or(Ok(()), |text| write_staged(home, &staged.entry, text))?;
    let file = new.map(|_| &staged.entry);
    let was = text(row, "name");
    let name = set.get("name").and_then(Json::as_str).unwrap_or(was);
    let name = name.to_owned();
    let named = (name != was).then(|| (id, name.clone()));
    let update = json!({"id": id, "set": set, "file": file, "read": read_of(&view)});
    let over = Over::Stored {
        of: Of::Module(id),
        expected,
    };
    let commands = vec![("modules.update", update)];
    let saved = stored(engine, asker, over, named, commands).await?;
    Ok(in_effect(engine, saved, None).await.with("name", name))
}

pub(super) async fn switch(
    engine: &Arc<Engine>,
    asker: Asker,
    given: SwitchModule,
) -> Answer<Changed> {
    let before = module(engine, View::Whole, &given.name).await?;
    let expected = expected(asker, given.version, before.version())?;
    let on = match (given.enabled, &before.text) {
        (true, Some(text)) => Some(viewed(engine, &before.row, text).await?),
        (true, None) => return Err(no(UNREADABLE)),
        (false, _) => None,
    };
    let id = id(&before.row);
    let over = Over::Stored {
        of: Of::Module(id),
        expected,
    };
    let commands = vec![switched(id, on.as_ref())];
    let saved = stored(engine, asker, over, None, commands).await?;
    let changed = in_effect(engine, saved, None).await;
    let changed = changed.with("name", before.row["name"].clone());
    Ok(changed.with("enabled", given.enabled))
}

pub(super) async fn delete(
    engine: &Arc<Engine>,
    asker: Asker,
    given: DeleteModule,
) -> Answer<Changed> {
    let before = module(engine, View::Whole, &given.name).await?;
    let id = id(&before.row);
    let over = Over::Stored {
        of: Of::Module(id),
        expected: expected(asker, given.version, before.version())?,
    };
    let commands = vec![("modules.delete", json!({"id": id}))];
    let saved = stored(engine, asker, over, None, commands).await?;
    let changed = in_effect(engine, saved, None).await;
    Ok(changed.with("name", before.row["name"].clone()))
}

/// What the Core makes of a new text or new arguments, and the columns that change with them.
async fn taken(
    engine: &Engine,
    row: &Json,
    before: Option<&Module>,
    new: Option<&str>,
    arguments: Option<&Map<String, Json>>,
) -> Answer<(MitmModuleView, Map<String, Json>)> {
    if new.is_none() && arguments.is_none() {
        return Err(no("Give text or arguments"));
    }
    let is_taken = |value: &Json| value.is_string() || value.is_null();
    if !arguments
        .into_iter()
        .flatten()
        .all(|(_, value)| is_taken(value))
    {
        let why = "arguments has to be an object of strings";
        return Err(ApiError::invalid_field("arguments", why));
    }
    if new.is_some() && !row["url"].is_null() {
        return Err(no(
            "This module comes from a link, and each update replaces its text, so only its \
             arguments can be changed. To change more, add a module of your own and turn \
             this one off.",
        ));
    }
    let stored = before.and_then(|module| module.text.as_deref());
    let text = new.or(stored).ok_or_else(|| no(UNREADABLE))?;
    let mut changed = row.clone();
    for (name, value) in arguments.into_iter().flatten() {
        match (value, changed["arguments"].as_object_mut()) {
            (Json::Null, Some(set)) => drop(set.shift_remove(name)),
            _ => changed["arguments"][name] = value.clone(),
        }
    }
    let view = viewed(engine, &changed, text).await?;
    let known = |name: &str| view.arguments.iter().any(|argument| argument.name == name);
    let mut names = arguments.into_iter().flatten().map(|(name, _)| name);
    if let Some(name) = names.find(|name| !known(name)) {
        return Err(no(format!("The module has no argument {name}")));
    }
    let mut issues = refused(&view, text);
    if let (false, Some(stored)) = (issues.is_empty(), stored) {
        let former = viewed(engine, row, stored).await?;
        let former = refused(&former, stored);
        issues.retain(|(line, _)| former.iter().all(|(known, _)| known != line));
    }
    if !issues.is_empty() {
        let issues: Vec<_> = issues.into_iter().map(|(_, issue)| issue).collect();
        let issues = issues.join("\n");
        return Err(no(format!(
            "Nothing was saved. The Core cannot take:\n{issues}"
        )));
    }
    let mut set = match new {
        Some(_) => described(&view)?,
        None => Map::new(),
    };
    set.shift_remove("resources");
    if before.is_none() && !set.contains_key("name") {
        return Err(no(
            "The module has no name. Give it one, as in #!name=My module",
        ));
    }
    if arguments.is_some() {
        set.insert("arguments".into(), changed["arguments"].take());
    }
    Ok((view, set))
}

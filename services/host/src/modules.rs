use std::collections::BTreeSet;
use std::path::Path;

use concord_proto::ApiError;
use rusqlite::types::Value;
use rusqlite::Connection;
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::fetch::file_at;
use crate::files::{
    attachments, is_plain_name, module_entry, resource_entry, text_of_module, Changes,
};
use crate::follow;
use crate::record::{self, Delete, Edit, Order, Record};
use crate::schema::MITM_MODULES;
use crate::Result;

/// What each app is taken to send, as of 2026-12; not captured from the apps.
pub(crate) const USER_AGENTS: [(&str, &str, &[&str]); 5] = [
    ("surge", "Surge iOS/3908", &["sgmodule"]),
    (
        "loon",
        "Loon/988 CFNetwork/3860.500.112 Darwin/25.0.0",
        &["plugin", "lpx"],
    ),
    (
        "shadowrocket",
        "Shadowrocket/3445 CFNetwork/3860.500.112 Darwin/25.0.0 iPhone17,1",
        &["module", "srmodule"],
    ),
    ("stash", "Stash/2.7.1 Clash/1.11.0", &["stoverride"]),
    (
        "quantumult-x",
        "Quantumult%20X/1.5.5 (iPhone17,1; iOS 26.0)",
        &["conf", "snippet", "js"],
    ),
];

/// None is the settings' User-Agent. `given` is a key or one of the user's own.
pub(crate) fn user_agent<'a>(given: Option<&'a str>, url: Option<&str>) -> Option<&'a str> {
    let Some(given) = given else {
        let file = file_at(url?)?;
        let extension = Path::new(&file).extension()?.to_str()?;
        let mut agents = USER_AGENTS.iter();
        return agents.find_map(|(_, agent, extensions)| {
            let mut extensions = extensions.iter();
            let is_of = extensions.any(|each| extension.eq_ignore_ascii_case(each));
            is_of.then_some(*agent)
        });
    };
    let named = USER_AGENTS.iter().find(|(key, ..)| *key == given);
    Some(named.map_or(given, |(_, agent, _)| agent))
}

pub(crate) fn stored_user_agent(given: &str) -> Result<Option<&str>> {
    let given = given.trim();
    if given.chars().any(char::is_control) {
        return Err(record::refused("userAgent"));
    }
    Ok(Some(given).filter(|given| !given.is_empty()))
}

/// What reading a module's text found.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "ModuleRead"))]
pub(crate) struct Read {
    scripts: i64,
    asks_consent: bool,
}

impl Read {
    pub fn of(declared_scripts: &[u32], asks_consent: bool) -> Self {
        Read {
            scripts: declared_scripts.len() as i64,
            asks_consent,
        }
    }

    pub fn asks(&self) -> bool {
        self.scripts > 0 || self.asks_consent
    }

    pub fn may_run(&self, accepted: bool) -> bool {
        accepted || !self.asks()
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Create {
    #[serde(flatten)]
    pub module: record::Create,
    pub read: Read,
    /// Before the others instead of after them.
    #[serde(default)]
    pub first: bool,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Update {
    #[serde(flatten)]
    pub module: record::Update,
    pub read: Option<Read>,
}

/// `file` becomes `name`, which says what it holds, and the module's `key`.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Attach {
    id: i64,
    #[serde(default)]
    expect: Map<String, Json>,
    key: String,
    name: String,
    file: String,
}

/// One that asks for consent starts turned off.
pub(crate) fn create(tx: &Connection, files: &mut Changes, create: Create) -> Result<()> {
    let id = create.module.id()?;
    let others = "SELECT id FROM mitm_modules ORDER BY \"order\" NULLS LAST, id";
    let mut order = follow::ids(tx, others)?;
    order.insert(if create.first { 0 } else { order.len() }, id);
    let fixed = [
        ("order", Value::Null),
        ("enabled", Value::Integer((!create.read.asks()).into())),
        ("accepted", Value::Null),
        ("scripts", Value::Integer(create.read.scripts)),
        (
            "asks_consent",
            Value::Integer(create.read.asks_consent.into()),
        ),
    ];
    record::insert(tx, &MITM_MODULES, &create.module.row, &fixed)?;
    record::reorder(tx, &MITM_MODULES, &Order { ids: order })?;
    let text = create.module.file;
    text.map_or(Ok(()), |text| files.place(&text, &module_entry(id)))
}

pub(crate) fn update(tx: &Connection, files: &mut Changes, update: Update) -> Result<bool> {
    let record::Update { id, edit, file } = update.module;
    let Some(mut module) = Record::expected(tx, &MITM_MODULES, id, &edit)? else {
        return Ok(false);
    };
    let before = attached(&module);
    let from = module.get("url").clone();
    module.apply(&edit, &["order"])?;
    if *module.get("url") != from {
        if update.read.is_none() {
            let message = "what a module at another url asks for is not known";
            return Err(ApiError::invalid_field("read", message).into());
        }
        module.put("accepted", Value::Null);
    }
    if let Some(read) = update.read {
        settle(&mut module, &read);
    }
    let after = attached(&module);
    module.write(tx)?;
    if let Some(text) = file {
        files.place(&text, &module_entry(id))?;
    }
    drop_unused(tx, files, before.difference(&after))?;
    Ok(true)
}

fn settle(module: &mut Record, read: &Read) {
    module.put("scripts", Value::Integer(read.scripts));
    module.put("asks_consent", Value::Integer(read.asks_consent.into()));
    let on = |column| *module.get(column) == Value::Integer(1);
    if on("enabled") && !read.may_run(on("accepted")) {
        module.put("enabled", Value::Integer(0));
        module.put("accepted", Value::Null);
    }
}

/// Whether what a text was found to ask for with `row` holds for `module`.
pub(crate) fn is_as_read(module: &Record, row: &Json) -> bool {
    let url = row["url"].as_str().unwrap_or_default();
    let arguments = module.json("arguments").unwrap_or_default();
    module.text("url") == url && arguments == row["arguments"]
}

/// Leaves one that changed since `row` and `text` were read. `read` has what the
/// text asks for and its icon. None: unreadable.
pub(crate) fn recheck(
    tx: &Connection,
    home: &Path,
    row: &Json,
    text: Option<&str>,
    read: Option<&(Read, String)>,
) -> Result<()> {
    let id = row["id"].as_i64().unwrap_or_default();
    let Some(mut module) = Record::find(tx, &MITM_MODULES, id)? else {
        return Ok(());
    };
    if !is_as_read(&module, row) || text_of_module(home, id).as_deref() != text {
        return Ok(());
    }
    match read {
        Some((read, icon)) => {
            settle(&mut module, read);
            put_icon(&mut module, icon);
        }
        None => module.put("asks_consent", Value::Integer(1)),
    }
    module.write(tx)
}

/// A `NULL` icon was never read for, an empty one is of a text that names none.
fn put_icon(module: &mut Record, icon: &str) {
    if *module.get("icon") == Value::Null {
        module.put("icon", Value::Text(icon.to_owned()));
    }
}

pub(crate) fn keep_icon(
    tx: &Connection,
    home: &Path,
    row: &Json,
    text: Option<&str>,
    icon: &str,
) -> Result<()> {
    let id = row["id"].as_i64().unwrap_or_default();
    let Some(mut module) = Record::find(tx, &MITM_MODULES, id)? else {
        return Ok(());
    };
    if !is_as_read(&module, row) || text_of_module(home, id).as_deref() != text {
        return Ok(());
    }
    put_icon(&mut module, icon);
    module.write(tx)
}

pub(crate) fn attach(tx: &Connection, files: &mut Changes, attach: Attach) -> Result<bool> {
    if !is_plain_name(&attach.name) {
        return Err(record::refused("name"));
    }
    let entry = resource_entry(&attach.name);
    let key = attach.key.replace('~', "~0").replace('/', "~1");
    let edit = Edit {
        expect: attach.expect,
        set: Map::from_iter([(format!("resources/{key}"), attach.name.into())]),
        unset: vec![],
    };
    let module = record::Update {
        id: attach.id,
        edit,
        file: None,
    };
    let attached = update(tx, files, Update { module, read: None })?;
    if attached && !files.has(&entry) {
        files.place(&attach.file, &entry)?;
    }
    Ok(attached)
}

pub(crate) fn delete(tx: &Connection, files: &mut Changes, module: Delete) -> Result<()> {
    let Some(row) = Record::find(tx, &MITM_MODULES, module.id)? else {
        return Ok(());
    };
    let attached = attached(&row);
    record::delete(tx, &MITM_MODULES, module.id)?;
    files.drop(&module_entry(module.id));
    drop_unused(tx, files, attached.iter())
}

fn attached(module: &Record) -> BTreeSet<String> {
    let url = match module.get("url") {
        Value::Text(url) => Some(url.as_str()),
        _ => None,
    };
    attachments(url, module.text("resources"))
}

/// Modules given the same file share it.
fn drop_unused<'a>(
    tx: &Connection,
    files: &mut Changes,
    names: impl Iterator<Item = &'a String>,
) -> Result<()> {
    let mut query = tx.prepare("SELECT resources FROM mitm_modules WHERE url IS NULL")?;
    let resources = query.query_map([], |row| row.get(0))?;
    let resources: Vec<String> = resources.collect::<rusqlite::Result<_>>()?;
    let used = resources.iter().flat_map(|text| attachments(None, text));
    let used: BTreeSet<_> = used.collect();
    for name in names.filter(|name| !used.contains(*name)) {
        files.drop(&resource_entry(name));
    }
    Ok(())
}

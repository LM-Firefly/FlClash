use rusqlite::{Connection, OptionalExtension};

use crate::files::{rule_set_entry, rule_set_name, Changes};
use crate::follow;
use crate::names::RULE_SET;
use crate::record::{self, Create, Delete, Record, Update};
use crate::references::Rename;
use crate::schema::CLASH_PROVIDERS;
use crate::state::State;
use crate::updates::Item;
use crate::Result;

pub(crate) fn create(tx: &Connection, files: &mut Changes, set: Create) -> Result<()> {
    create_all(tx, files, vec![set])
}

pub(crate) fn create_all(tx: &Connection, files: &mut Changes, sets: Vec<Create>) -> Result<()> {
    for set in &sets {
        insert(tx, files, set)?;
    }
    RULE_SET.apart(tx, sets.iter().map(|set| set.text("label").to_owned()))
}

fn insert(tx: &Connection, files: &mut Changes, set: &Create) -> Result<()> {
    let id = set.id()?;
    // The table once held proxy providers too, and older builds still ask.
    let kind = ("kind", "rule".to_owned().into());
    record::insert(tx, &CLASH_PROVIDERS, &set.row, &[kind])?;
    place(files, id, set.text("url"), set.file.as_deref())
}

pub(crate) fn update(tx: &Connection, files: &mut Changes, update: Update) -> Result<bool> {
    let Update { id, edit, file } = update;
    let Some(mut set) = Record::expected(tx, &CLASH_PROVIDERS, id, &edit)? else {
        return Ok(false);
    };
    let (label, url) = (set.text("label").to_owned(), set.text("url").to_owned());
    set.apply(&edit, &["kind", "order"])?;
    let to = set.text("label").to_owned();
    let is_renamed = label != to;
    if is_renamed {
        let rename = Rename {
            from: &label,
            to: &to,
        };
        follow::rule_set(tx, &rename)?;
    }
    if url != set.text("url") {
        files.drop_rule_set(&rule_set_name(id, &url));
    }
    place(files, id, set.text("url"), file.as_deref())?;
    set.write(tx)?;
    RULE_SET.apart(tx, is_renamed.then_some(to))?;
    Ok(true)
}

pub(crate) fn delete(state: &mut State, Delete { id }: Delete) -> Result<()> {
    state.write(|tx, files| {
        if let Some(url) = source(tx, id)? {
            files.drop_rule_set(&rule_set_name(id, &url));
        }
        record::delete(tx, &CLASH_PROVIDERS, id)
    })?;
    state.downloads.end_deleted(Item::RuleSet(id));
    Ok(())
}

fn source(tx: &Connection, id: i64) -> Result<Option<String>> {
    let sql = "SELECT url FROM clash_providers WHERE id = ?";
    Ok(tx.query_row(sql, [id], |row| row.get(0)).optional()?)
}

/// The id and the URL of each.
pub(crate) fn remote(conn: &Connection) -> Result<Vec<(i64, String)>> {
    let sql = "SELECT id, url FROM clash_providers WHERE kind = 'rule' AND url != ''";
    let mut query = conn.prepare(sql)?;
    let sets = query.query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?;
    Ok(sets.collect::<rusqlite::Result<_>>()?)
}

fn place(files: &mut Changes, id: i64, url: &str, file: Option<&str>) -> Result<()> {
    file.map_or(Ok(()), |file| files.place(file, &rule_set_entry(id, url)))
}

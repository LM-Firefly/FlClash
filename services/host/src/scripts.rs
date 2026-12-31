use rusqlite::Connection;

use crate::files::{script_entry, Changes};
use crate::names::SCRIPT;
use crate::record::{self, Create, Delete, Record, Update};
use crate::schema::SCRIPTS;
use crate::Result;

pub(crate) fn create(tx: &Connection, files: &mut Changes, script: Create) -> Result<()> {
    let id = script.id()?;
    record::insert(tx, &SCRIPTS, &script.row, &[])?;
    SCRIPT.apart(tx, [script.text("label").to_owned()])?;
    place(files, id, script.file)
}

pub(crate) fn update(tx: &Connection, files: &mut Changes, update: Update) -> Result<bool> {
    let Update { id, edit, file } = update;
    let Some(mut script) = Record::expected(tx, &SCRIPTS, id, &edit)? else {
        return Ok(false);
    };
    let from = script.text("label").to_owned();
    script.apply(&edit, &["order"])?;
    let to = script.text("label").to_owned();
    script.write(tx)?;
    SCRIPT.apart(tx, (from != to).then_some(to))?;
    place(files, id, file)?;
    Ok(true)
}

fn place(files: &mut Changes, id: i64, file: Option<String>) -> Result<()> {
    file.map_or(Ok(()), |file| files.place(&file, &script_entry(id)))
}

/// The profiles that ran it go on without one.
pub(crate) fn delete(tx: &Connection, files: &mut Changes, script: Delete) -> Result<()> {
    let sql = "UPDATE profiles SET script_id = NULL, extend_type = 'standard' WHERE script_id = ?";
    tx.execute(sql, [script.id])?;
    files.drop(&script_entry(script.id));
    record::delete(tx, &SCRIPTS, script.id)
}

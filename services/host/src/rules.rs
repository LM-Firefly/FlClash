use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::list::{self, Ids, Move, Owner, Run};
use crate::record::{Record, Update};
use crate::schema::RULES;
use crate::Result;

/// Whether the global rules go for the profile in `row` too.
pub(crate) fn takes_global(row: &Json) -> bool {
    row["type"] != "custom"
}

/// `profile` is absent for the global rules.
#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Insert {
    profile: Option<i64>,
    runs: Vec<Run>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Replace {
    profile: i64,
    rows: Vec<Map<String, Json>>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Disable {
    profile: i64,
    rule: i64,
    disabled: bool,
}

pub(crate) fn insert(tx: &Connection, insert: Insert) -> Result<()> {
    let owner = insert.profile.map_or(Owner::NoProfile, Owner::Profile);
    list::insert(tx, &RULES, owner, &insert.runs)
}

pub(crate) fn replace(tx: &Connection, replace: Replace) -> Result<()> {
    list::replace(tx, &RULES, Owner::Profile(replace.profile), &replace.rows)
}

pub(crate) fn update(tx: &Connection, update: Update) -> Result<bool> {
    let Some(mut rule) = Record::expected(tx, &RULES, update.id, &update.edit)? else {
        return Ok(false);
    };
    rule.apply(&update.edit, &["profile_id", "order"])?;
    rule.write(tx)?;
    Ok(true)
}

pub(crate) fn place(tx: &Connection, moved: Move) -> Result<()> {
    list::place(tx, &RULES, &moved)
}

pub(crate) fn delete(tx: &Connection, rules: Ids) -> Result<()> {
    list::delete(tx, &RULES, &rules)
}

/// Leaves a global rule out of what `profile` adds, or takes it back in.
pub(crate) fn disable(tx: &Connection, rule: Disable) -> Result<()> {
    let sql = if rule.disabled {
        "INSERT INTO disabled_rules (profile_id, rule_id) VALUES (?, ?) ON CONFLICT DO NOTHING"
    } else {
        "DELETE FROM disabled_rules WHERE profile_id = ? AND rule_id = ?"
    };
    tx.execute(sql, params![rule.profile, rule.rule])?;
    Ok(())
}

use std::collections::{BTreeMap, BTreeSet};

use rusqlite::{params, Connection, TransactionBehavior};
use serde_json::{Map, Value};

use crate::order::first_keys;
use crate::recipe::set_keys;
use crate::rule;
use crate::schema::{self, quoted, Table};
use crate::Result;

/// Brings the database to [`schema::VERSION`] in one transaction, or leaves it
/// as it was. Mirrors `Database.migration` in `test/drift/database.dart`.
pub(crate) fn run(conn: &mut Connection) -> Result<()> {
    // The bundled SQLite turns them on by default, and rebuilding a table with
    // them on deletes the rows that point at it.
    conn.pragma_update(None, "foreign_keys", false)?;
    let from = version(conn)?;
    if from != schema::VERSION {
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        if from == 0 {
            create(&tx)?;
        } else {
            upgrade(&tx, from)?;
        }
        tx.pragma_update(None, "user_version", schema::VERSION)?;
        tx.commit()?;
    }
    conn.pragma_update(None, "foreign_keys", true)?;
    Ok(())
}

pub(crate) fn version(conn: &Connection) -> Result<i32> {
    Ok(conn.pragma_query_value(None, "user_version", |row| row.get(0))?)
}

fn create(tx: &Connection) -> Result<()> {
    for table in schema::TABLES {
        tx.execute_batch(&table.create_as(table.name))?;
    }
    for index in schema::INDEXES {
        create_index(tx, index)?;
    }
    Ok(())
}

fn create_index(tx: &Connection, (name, on): (&str, &str)) -> Result<()> {
    Ok(tx.execute_batch(&format!("CREATE INDEX IF NOT EXISTS {name} {on}"))?)
}

fn upgrade(tx: &Connection, from: i32) -> Result<()> {
    if from < 2 {
        create_table(tx, &schema::ICON_RECORDS)?;
        split_v1_rules(tx)?;
    }
    if from < 3 {
        add_column(tx, &schema::PROFILES, "match_target")?;
    }
    if from < 4 {
        add_column(tx, &schema::SCRIPTS, "url")?;
    }
    if from < 5 {
        add_column(tx, &schema::SCRIPTS, "order")?;
    }
    if from < 6 {
        create_table(tx, &schema::CLASH_PROVIDERS)?;
    }
    if from < 8 {
        rebuild(tx, &schema::CLASH_PROVIDERS, &[], None)?;
    }
    if from < 10 {
        create_table(tx, &schema::CUSTOM_PROXIES)?;
    }
    if from < 17 {
        if columns_of(tx, "profiles")?.contains("overwrite_type") {
            tx.execute_batch(
                r#"ALTER TABLE profiles RENAME COLUMN "overwrite_type" TO "extend_type""#,
            )?;
        }
        drop_profile_proxies(tx)?;
        move_rules_to_owners(tx)?;
        create_table(tx, &schema::ICON_SETS)?;
        add_column(tx, &schema::ICON_SETS, "last_update_time")?;
        add_column(tx, &schema::PROFILES, "overrides")?;
    }
    if from < 18 {
        gather_group_options(tx)?;
    }
    if from < 19 {
        add_column(tx, &schema::PROFILES, "age_secret_key")?;
    }
    if from < 20 {
        add_column(tx, &schema::CUSTOM_PROXIES, "empty_options")?;
    }
    if from < 21 {
        create_table(tx, &schema::IP_QUALITIES)?;
    }
    if from < 22 {
        create_table(tx, &schema::MITM_MODULES)?;
    }
    if from < 23 {
        // The rebuild copies them, and a later build may have left them here.
        add_column(tx, &schema::MITM_MODULES, "user_agent")?;
        add_column(tx, &schema::MITM_MODULES, "icon")?;
        rebuild(
            tx,
            &schema::MITM_MODULES,
            &["asks_consent", "accepted"],
            None,
        )?;
    }
    if from < 24 {
        merge_extend_types(tx)?;
    }
    if from < 25 {
        add_column(tx, &schema::RULES, "custom_exit")?;
        add_column(tx, &schema::PROFILES, "exit_targets")?;
        match_target_to_exit(tx)?;
    }
    if from < 26 {
        add_column(tx, &schema::MITM_MODULES, "asks_consent")?;
        add_column(tx, &schema::MITM_MODULES, "accepted")?;
        tx.execute_batch("UPDATE mitm_modules SET asks_consent = 1, accepted = enabled")?;
    }
    if from < 27 {
        add_column(tx, &schema::PROFILES, "trust_inbounds")?;
    }
    if from < 29 {
        add_column(tx, &schema::MITM_MODULES, "user_agent")?;
        add_column(tx, &schema::MITM_MODULES, "icon")?;
    }
    if from < 30 {
        keep_custom_dns_on(tx)?;
    }
    Ok(())
}

pub(crate) fn columns_of(tx: &Connection, table: &str) -> Result<BTreeSet<String>> {
    let mut query = tx.prepare("SELECT name FROM pragma_table_info(?)")?;
    let names = query.query_map([table], |row| row.get(0))?;
    Ok(names.collect::<rusqlite::Result<_>>()?)
}

/// An older build rewinds the version but keeps the tables and columns it does
/// not know, so a step may find its work done.
fn create_table(tx: &Connection, table: &Table) -> Result<()> {
    Ok(tx.execute_batch(&table.create_as(table.name))?)
}

fn add_column(tx: &Connection, table: &Table, column: &str) -> Result<()> {
    if columns_of(tx, table.name)?.contains(column) {
        return Ok(());
    }
    Ok(tx.execute_batch(&format!(
        "ALTER TABLE \"{}\" ADD COLUMN \"{column}\" {}",
        table.name,
        table.definition(column),
    ))?)
}

/// Copies `table` into its current structure. Columns in `added` take their
/// default, and `computed` fills one from an expression over the old row.
fn rebuild(
    tx: &Connection,
    table: &Table,
    added: &[&str],
    computed: Option<(&str, &str)>,
) -> Result<()> {
    let name = table.name;
    let dependents: Vec<String> = tx
        .prepare("SELECT sql FROM sqlite_master WHERE tbl_name = ? AND type != 'table' AND sql IS NOT NULL")?
        .query_map([name], |row| row.get(0))?
        .collect::<rusqlite::Result<_>>()?;
    let copy = format!("tmp_for_copy_{name}");
    tx.execute_batch(&table.create_as(&copy))?;
    let (mut into, mut from) = (vec![], vec![]);
    for (column, _) in table.columns {
        match computed {
            Some((target, expression)) if target == *column => {
                into.push(*column);
                from.push(expression.to_owned());
            }
            _ if added.contains(column) => {}
            _ => {
                into.push(*column);
                from.push(quoted([*column]));
            }
        }
    }
    tx.execute_batch(&format!(
        "INSERT INTO \"{copy}\" ({}) SELECT {} FROM \"{name}\";
         DROP TABLE \"{name}\";
         PRAGMA legacy_alter_table = ON;
         ALTER TABLE \"{copy}\" RENAME TO \"{name}\";
         PRAGMA legacy_alter_table = OFF;",
        quoted(into),
        from.join(", "),
    ))?;
    for sql in dependents {
        tx.execute_batch(&sql)?;
    }
    Ok(())
}

/// Version 1 kept each rule as one text and its links in reverse order.
fn split_v1_rules(tx: &Connection) -> Result<()> {
    if columns_of(tx, "rules")?.contains("value") {
        tx.execute_batch(
            "ALTER TABLE rules ADD COLUMN rule_action TEXT NOT NULL DEFAULT '';
             ALTER TABLE rules ADD COLUMN content TEXT;
             ALTER TABLE rules ADD COLUMN rule_target TEXT;
             ALTER TABLE rules ADD COLUMN rule_provider TEXT;
             ALTER TABLE rules ADD COLUMN sub_rule TEXT;
             ALTER TABLE rules ADD COLUMN no_resolve INTEGER NOT NULL DEFAULT 0;
             ALTER TABLE rules ADD COLUMN src INTEGER NOT NULL DEFAULT 0;",
        )?;
        let texts: Vec<(i64, String)> = tx
            .prepare("SELECT id, value FROM rules")?
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
            .collect::<rusqlite::Result<_>>()?;
        let mut update = tx.prepare(
            "UPDATE rules SET rule_action = ?, content = ?, rule_target = ?, rule_provider = ?, \
             sub_rule = ?, no_resolve = ?, src = ? WHERE id = ?",
        )?;
        for (id, text) in texts {
            let rule = rule::parse(&text);
            update.execute(params![
                rule.action,
                rule.content,
                rule.target,
                rule.provider,
                rule.sub_rule,
                rule.no_resolve,
                rule.src,
                id,
            ])?;
        }
        tx.execute_batch("ALTER TABLE rules DROP COLUMN value")?;
    }
    let links: Vec<String> = tx
        .prepare("SELECT id FROM profile_rule_mapping ORDER BY scene ASC, \"order\" DESC, id DESC")?
        .query_map([], |row| row.get(0))?
        .collect::<rusqlite::Result<_>>()?;
    let mut update = tx.prepare("UPDATE profile_rule_mapping SET \"order\" = ? WHERE id = ?")?;
    for (key, link) in first_keys(links.len()).zip(&links) {
        update.execute(params![key, link])?;
    }
    Ok(())
}

fn drop_profile_proxies(tx: &Connection) -> Result<()> {
    let columns = columns_of(tx, "custom_proxies")?;
    if !columns.contains("profile_id") {
        return Ok(());
    }
    tx.execute_batch(
        "DELETE FROM custom_proxies WHERE profile_id IS NOT NULL;
         DROP INDEX IF EXISTS idx_custom_proxies_profile_order;",
    )?;
    let added: &[&str] = match columns.contains("empty_options") {
        true => &[],
        false => &["empty_options"],
    };
    rebuild(tx, &schema::CUSTOM_PROXIES, added, None)
}

/// Rules move from `profile_rule_mapping` onto their owner, and what a custom
/// overwrite kept is dropped. The mapping table marks the old structure, so a
/// database that went back to an older build and returns is left as is.
fn move_rules_to_owners(tx: &Connection) -> Result<()> {
    let columns = columns_of(tx, "profiles")?;
    if !columns.contains("type") {
        let added: Vec<_> = schema::PROFILES
            .columns
            .iter()
            .map(|(column, _)| *column)
            .filter(|column| !columns.contains(*column))
            .collect();
        rebuild(
            tx,
            &schema::PROFILES,
            &added,
            Some(("type", "CASE WHEN url = '' THEN 'file' ELSE 'url' END")),
        )?;
    }
    let ids = |sql: &str| -> Result<BTreeSet<i64>> {
        let mut query = tx.prepare(sql)?;
        let ids = query.query_map([], |row| row.get(0))?;
        Ok(ids.collect::<rusqlite::Result<_>>()?)
    };
    let custom = ids("SELECT id FROM profiles WHERE extend_type NOT IN ('standard', 'script')")?;
    tx.execute_batch(
        "UPDATE profiles SET extend_type = 'standard', match_target = NULL \
         WHERE extend_type NOT IN ('standard', 'script')",
    )?;
    if columns_of(tx, "profile_rule_mapping")?.is_empty() {
        return Ok(());
    }
    let profiles = ids("SELECT id FROM profiles")?;
    let mut owners = BTreeMap::<i64, (Option<i64>, Option<String>)>::new();
    let mut disabled = BTreeSet::<(i64, i64)>::new();
    let mut query = tx.prepare(
        "SELECT profile_id, rule_id, scene, \"order\" FROM profile_rule_mapping \
         ORDER BY profile_id IS NOT NULL, \"order\"",
    )?;
    let mut links = query.query([])?;
    while let Some(link) = links.next()? {
        let (profile, rule): (Option<i64>, i64) = (link.get(0)?, link.get(1)?);
        if profile.is_some_and(|id| !profiles.contains(&id)) {
            continue;
        }
        match (profile, link.get::<_, Option<String>>(2)?.as_deref()) {
            (None, None) => {
                owners.entry(rule).or_insert((None, link.get(3)?));
            }
            (Some(id), Some("added")) if !custom.contains(&id) => {
                owners.entry(rule).or_insert((profile, link.get(3)?));
            }
            (Some(id), Some("disabled")) => {
                disabled.insert((id, rule));
            }
            _ => {}
        }
    }
    drop(links);
    drop(query);
    for (rule, (owner, _)) in &owners {
        if owner.is_none() {
            disabled.extend(custom.iter().map(|profile| (*profile, *rule)));
        }
    }
    create_table(tx, &schema::RULES)?;
    tx.execute_batch(
        "CREATE TABLE rules_before AS SELECT id, rule_action, content, rule_target,
           rule_provider, sub_rule, no_resolve, src FROM rules;
         DROP TABLE profile_rule_mapping;
         DROP TABLE rules;
         DROP TABLE IF EXISTS proxy_dialers;
         DROP TABLE IF EXISTS proxy_groups;",
    )?;
    for table in [
        &schema::RULES,
        &schema::DISABLED_RULES,
        &schema::PROXY_GROUPS,
        &schema::PROXY_DIALERS,
    ] {
        create_table(tx, table)?;
    }
    for index in [
        schema::IDX_RULE_TARGET,
        schema::IDX_RULES_PROFILE_ORDER,
        schema::IDX_PROXY_GROUPS_PROFILE_ORDER,
    ] {
        create_index(tx, index)?;
    }
    let mut keep = tx.prepare(
        "INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, \
         sub_rule, no_resolve, src, \"order\") \
         SELECT id, ?, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, \
         src, ? FROM rules_before WHERE id = ?",
    )?;
    for (rule, (owner, order)) in &owners {
        keep.execute(params![owner, order, rule])?;
    }
    let mut disable = tx.prepare(
        "INSERT INTO disabled_rules (profile_id, rule_id) SELECT ?1, id FROM rules WHERE id = ?2",
    )?;
    for (profile, rule) in disabled {
        disable.execute([profile, rule])?;
    }
    Ok(tx.execute_batch("DROP TABLE rules_before")?)
}

const GROUP_OPTIONS: [(&str, &str); 14] = [
    ("url", "url"),
    ("interval", "interval"),
    ("timeout", "timeout"),
    ("max_failed_times", "max-failed-times"),
    ("filter", "filter"),
    ("exclude_filter", "exclude-filter"),
    ("exclude_type", "exclude-type"),
    ("expected_status", "expected-status"),
    ("tolerance", "tolerance"),
    ("strategy", "strategy"),
    ("hash_key", "hash-key"),
    ("default_selected", "default-selected"),
    ("empty_fallback", "empty-fallback"),
    ("icon", "icon"),
];

const GROUP_FLAGS: [(&str, &str); 6] = [
    ("lazy", "lazy"),
    ("disable_u_d_p", "disable-udp"),
    ("include_all", "include-all"),
    ("include_all_proxies", "include-all-proxies"),
    ("include_all_providers", "include-all-providers"),
    ("hidden", "hidden"),
];

/// Version 17 kept each group option in a column of its own.
fn gather_group_options(tx: &Connection) -> Result<()> {
    let columns = columns_of(tx, "proxy_groups")?;
    if columns.is_empty() || columns.contains("definition") {
        return Ok(());
    }
    let mut definitions = Vec::<(i64, String)>::new();
    let mut query = tx.prepare("SELECT * FROM proxy_groups")?;
    let mut rows = query.query([])?;
    while let Some(row) = rows.next()? {
        let mut options = Map::new();
        for (column, key) in GROUP_OPTIONS.iter().filter(|(c, _)| columns.contains(*c)) {
            let value = match row.get(*column)? {
                rusqlite::types::Value::Integer(value) => Value::from(value),
                rusqlite::types::Value::Text(value) => Value::from(value),
                _ => continue,
            };
            options.insert((*key).into(), value);
        }
        for (column, key) in GROUP_FLAGS.iter().filter(|(c, _)| columns.contains(*c)) {
            if let Some(value) = row.get::<_, Option<bool>>(*column)? {
                options.insert((*key).into(), value.into());
            }
        }
        if !options.is_empty() {
            definitions.push((row.get("id")?, Value::from(options).to_string()));
        }
    }
    drop(rows);
    drop(query);
    rebuild(tx, &schema::PROXY_GROUPS, &["definition"], None)?;
    let mut update = tx.prepare("UPDATE proxy_groups SET definition = ? WHERE id = ?")?;
    for (id, definition) in definitions {
        update.execute(params![definition, id])?;
    }
    Ok(())
}

/// A profile keeps the rules it applied when it ran a script or added rules.
fn merge_extend_types(tx: &Connection) -> Result<()> {
    Ok(tx.execute_batch(
        "INSERT OR IGNORE INTO disabled_rules (profile_id, rule_id)
           SELECT profiles.id, rules.id FROM profiles, rules
           WHERE rules.profile_id IS NULL AND profiles.extend_type = 'script';
         UPDATE profiles SET script_id = NULL
           WHERE extend_type != 'script' OR script_id NOT IN (SELECT id FROM scripts);
         UPDATE profiles SET extend_type =
           CASE WHEN script_id IS NULL THEN 'standard' ELSE 'script' END;",
    )?)
}

fn match_target_to_exit(tx: &Connection) -> Result<()> {
    Ok(tx.execute_batch(
        "UPDATE rules SET custom_exit = 1
           WHERE upper(trim(rule_target)) = 'MATCH' AND rule_action != 'SUB_RULE'
           AND (profile_id IS NULL OR profile_id IN
             (SELECT id FROM profiles WHERE type != 'custom'));
         UPDATE profiles SET exit_targets = json_object('MATCH', trim(match_target))
           WHERE trim(coalesce(match_target, '')) != '' AND type != 'custom';
         UPDATE profiles SET match_target = NULL;",
    )?)
}

/// DNS picked in a custom profile used to be on, in fake-ip mode, by default.
fn keep_custom_dns_on(tx: &Connection) -> Result<()> {
    let own: Vec<(i64, String)> = tx
        .prepare(
            "SELECT id, overrides FROM profiles WHERE type = 'custom' AND overrides IS NOT NULL",
        )?
        .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
        .collect::<rusqlite::Result<_>>()?;
    let mut update = tx.prepare("UPDATE profiles SET overrides = ? WHERE id = ?")?;
    for (id, text) in own {
        let Ok(Value::Object(mut overrides)) = serde_json::from_str(&text) else {
            continue;
        };
        if turn_on(&mut overrides).is_some() {
            update.execute(params![Value::from(overrides).to_string(), id])?;
        }
    }
    Ok(())
}

fn turn_on(overrides: &mut Map<String, Value>) -> Option<()> {
    let dns = overrides.get("dns").unwrap_or(&Value::Null);
    let set: Vec<_> = set_keys(dns, overrides.get("dns-override-keys")?).collect();
    let sets = |key: &str| set.contains(&key);
    let is_off = sets("enable") && dns["enable"] != true;
    if set.is_empty() || is_off {
        return None;
    }
    let mut added = vec![
        ("enable", Value::from(true)),
        ("enhanced-mode", "fake-ip".into()),
    ];
    added.retain(|(key, _)| !sets(key));
    if added.is_empty() {
        return None;
    }
    for (key, value) in added {
        let dns = overrides.entry("dns").or_insert_with(|| Map::new().into());
        dns.as_object_mut()?.insert(key.into(), value);
        let picked = overrides.get_mut("dns-override-keys")?;
        picked.as_array_mut()?.push(key.into());
    }
    Some(())
}

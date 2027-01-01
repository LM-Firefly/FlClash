use std::collections::BTreeMap;

use concord_proto::ApiError;
use rusqlite::types::Value;
use rusqlite::{Connection, Params};
use serde_json::Value as Json;

use crate::listed_profiles::ProfileKind;
use crate::rule;
use crate::schema::{self, quoted, Table};
use crate::{Error, Result};

pub(crate) type Row = Vec<Value>;

/// The rows a backup carries, each with its columns in [`columns`] order and
/// already in the form they are stored in.
#[derive(Debug, Default)]
pub(crate) struct Snapshot {
    rows: BTreeMap<&'static str, Vec<Row>>,
}

pub(crate) struct Stored {
    pub table: &'static Table,
    pub clause: &'static str,
}

/// Every table a restore writes, owners before what names them.
pub(crate) const STORED: [Stored; 10] = [
    Stored {
        table: &schema::ICON_SETS,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::PROFILES,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::SCRIPTS,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::RULES,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::DISABLED_RULES,
        clause: "",
    },
    Stored {
        table: &schema::PROXY_GROUPS,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::CUSTOM_PROXIES,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
    // Older builds saved proxy providers here too, which nothing reads now.
    Stored {
        table: &schema::CLASH_PROVIDERS,
        clause: "WHERE kind = 'rule' ORDER BY \"order\" NULLS LAST, id",
    },
    Stored {
        table: &schema::PROXY_DIALERS,
        clause: "",
    },
    Stored {
        table: &schema::MITM_MODULES,
        clause: "ORDER BY \"order\" NULLS LAST, id",
    },
];

/// Leaves out the one column no build writes any more.
pub(crate) fn columns(table: &Table) -> impl Iterator<Item = &'static str> {
    let columns = table.columns.iter().map(|(column, _)| *column);
    columns.filter(|column| *column != "match_target")
}

pub(crate) fn position(table: &Table, name: &str) -> usize {
    columns(table)
        .position(|column| column == name)
        .expect("a column of the table")
}

impl Snapshot {
    pub fn read(
        conn: &Connection,
        wanted: impl Fn(&Table) -> bool,
    ) -> Result<(Self, Option<Error>)> {
        let (mut snapshot, mut left_out) = (Snapshot::default(), None);
        for Stored { table, clause } in STORED.iter().filter(|stored| wanted(stored.table)) {
            let (rows, unread) = readable(conn, table, clause, [])?;
            snapshot.rows.insert(table.name, rows);
            left_out = left_out.or(unread);
        }
        Ok((snapshot, left_out))
    }

    pub fn from_json(json: &Json) -> Result<Self> {
        let mut snapshot = Snapshot::default();
        for Stored { table, .. } in &STORED {
            let Some(rows) = json[table.name].as_array() else {
                continue;
            };
            let mut read = vec![];
            for row in rows {
                let values = columns(table).map(|column| match column {
                    "extend_type" => extend_type(&value_of(&row["script_id"])),
                    _ => value_of(&row[column]),
                });
                read.push(normal(table, values.collect())?);
            }
            snapshot.rows.insert(table.name, read);
        }
        Ok(snapshot)
    }

    /// None when the snapshot does not cover `table`, unlike an empty one.
    pub fn of(&self, table: &Table) -> Option<&[Row]> {
        self.rows.get(table.name).map(Vec::as_slice)
    }
}

fn value_of(json: &Json) -> Value {
    match json {
        Json::Null => Value::Null,
        Json::Bool(value) => Value::Integer((*value).into()),
        Json::Number(value) => value.as_i64().map_or(Value::Null, Value::Integer),
        Json::String(value) => Value::Text(value.clone()),
        nested => Value::Text(nested.to_string()),
    }
}

/// `json` as the column holds it, refused unless this build could read it back.
pub(crate) fn stored(table: &Table, column: &str, json: &Json) -> Result<Value> {
    let given = value_of(json);
    let mut value = given.clone();
    let readable = kept(table, column, &mut value);
    let fits = match json {
        _ if is_json(table, column) => value == given,
        Json::Null => true,
        Json::Bool(_) | Json::Number(_) => is_integer(table, column) && given != Value::Null,
        Json::String(_) => !is_integer(table, column),
        Json::Array(_) | Json::Object(_) => false,
    };
    if !readable || !fits {
        let message = format!("{column} cannot hold {json}");
        return Err(ApiError::invalid_field(column, message).into());
    }
    Ok(value)
}

pub(crate) fn readable(
    conn: &Connection,
    table: &'static Table,
    clause: &str,
    params: impl Params,
) -> Result<(Vec<Row>, Option<Error>)> {
    let names: Vec<_> = columns(table).collect();
    let mut query = conn.prepare(&format!(
        "SELECT {} FROM {} {clause}",
        quoted(names.iter().copied()),
        table.name,
    ))?;
    let mut rows = query.query(params)?;
    let (mut read, mut left_out) = (vec![], None);
    while let Some(row) = rows.next()? {
        let values = (0..names.len())
            .map(|index| row.get(index))
            .collect::<rusqlite::Result<Row>>()?;
        match normal(table, values) {
            Ok(row) => read.push(row),
            // A rule or a group left out changes where traffic goes.
            Err(error) if [schema::RULES.name, schema::PROXY_GROUPS.name].contains(&table.name) => {
                return Err(error);
            }
            Err(error) => left_out = Some(error),
        }
    }
    Ok((read, left_out))
}

fn normal(table: &'static Table, mut row: Row) -> Result<Row> {
    for (column, value) in columns(table).zip(&mut row) {
        if !kept(table, column, value) {
            return Err(Error::Unreadable {
                table: table.name,
                column,
            });
        }
    }
    if table.name == schema::PROFILES.name {
        let extend = extend_type(&row[position(table, "script_id")]);
        row[position(table, "extend_type")] = extend;
    }
    Ok(row)
}

/// Older builds read this instead of the script's id.
pub(crate) fn extend_type(script: &Value) -> Value {
    let extend = match script {
        Value::Null => "standard",
        _ => "script",
    };
    Value::Text(extend.into())
}

fn is_integer(table: &Table, column: &str) -> bool {
    table.definition(column).starts_with("INTEGER")
}

/// What a restore stores for JSON that is not what its column holds.
enum Instead {
    RowLost,
    Null,
    Text(&'static str),
    TextUnlessNull(&'static str),
}

type Valid = fn(&Json) -> bool;

fn json_of(table: &Table, column: &str) -> Option<(Valid, Instead)> {
    use Instead::{Null, RowLost, Text, TextUnlessNull};
    Some(match (table.name, column) {
        ("profiles", "selected_map" | "exit_targets") => (is_text_map, Text("{}")),
        ("profiles", "unfold_set") => (is_text_list, Text("[]")),
        ("profiles", "subscription_info") => (is_counts, Null),
        ("profiles", "overrides") => (Json::is_object, Null),
        ("proxy_groups", "definition") => (Json::is_object, Text("{}")),
        ("proxy_groups", "proxies" | "use") => (is_text_list, TextUnlessNull("[]")),
        ("custom_proxies", "definition") => (Json::is_object, RowLost),
        ("custom_proxies", "empty_options") => (is_text_list, Text("[]")),
        ("icon_sets", "icons") => (is_icons, RowLost),
        ("ip_qualities", "quality") => (Json::is_object, RowLost),
        ("mitm_modules", "arguments" | "resources") => (is_text_map, Text("{}")),
        _ => return None,
    })
}

pub(crate) fn is_json(table: &Table, column: &str) -> bool {
    json_of(table, column).is_some()
}

/// Puts `value` in the form a restore stores, or answers false when this build
/// cannot read the row without it. A damaged value that has a default only
/// loses itself.
fn kept(table: &Table, column: &str, value: &mut Value) -> bool {
    let definition = table.definition(column);
    if is_integer(table, column) {
        match value {
            Value::Null | Value::Integer(_) => {}
            Value::Text(text) => match text.trim().parse() {
                Ok(number) => *value = Value::Integer(number),
                Err(_) => return false,
            },
            Value::Real(_) | Value::Blob(_) => return false,
        }
    }
    if let Some((valid, instead)) = json_of(table, column) {
        if json(value).is_some_and(|json| valid(&json)) {
            return true;
        }
        *value = match instead {
            Instead::RowLost => return false,
            Instead::TextUnlessNull(_) if *value == Value::Null => Value::Null,
            Instead::Text(text) | Instead::TextUnlessNull(text) => Value::Text(text.into()),
            Instead::Null => Value::Null,
        };
        return true;
    }
    match (table.name, column) {
        ("profiles", "age_secret_key") => {
            if *value == Value::Text(String::new()) {
                *value = Value::Null;
            }
            true
        }
        ("clash_providers", "behavior") => {
            defaulted(value, "classical");
            one_of(value, &BEHAVIORS)
        }
        ("clash_providers", "format") => {
            defaulted(value, "yaml");
            one_of(value, &FORMATS)
        }
        ("clash_providers", "kind") => one_of(value, &["rule"]),
        ("profiles", "type") => one_of(value, &PROFILE_TYPES.map(|(name, _)| name)),
        ("proxy_groups", "type") => one_of(value, &GROUP_TYPES),
        ("rules", "rule_action") => one_of(value, &rule::ACTIONS),
        _ => *value != Value::Null || !definition.contains("NOT NULL"),
    }
}

pub(crate) const BEHAVIORS: [&str; 3] = ["domain", "ipcidr", "classical"];
pub(crate) const FORMATS: [&str; 3] = ["yaml", "text", "mrs"];
pub(crate) const PROFILE_TYPES: [(&str, ProfileKind); 3] = [
    ("file", ProfileKind::File),
    ("url", ProfileKind::Url),
    ("custom", ProfileKind::Custom),
];
pub(crate) const GROUP_TYPES: [&str; 6] = [
    "select",
    "url-test",
    "fallback",
    "load-balance",
    "relay",
    "smart",
];

fn json(value: &Value) -> Option<Json> {
    match value {
        Value::Text(text) => serde_json::from_str(text).ok(),
        _ => None,
    }
}

fn one_of(value: &Value, names: &[&str]) -> bool {
    matches!(value, Value::Text(text) if names.contains(&text.as_str()))
}

fn defaulted(value: &mut Value, default: &str) {
    if *value == Value::Null {
        *value = Value::Text(default.into());
    }
}

fn is_text_map(json: &Json) -> bool {
    json.as_object()
        .is_some_and(|map| map.values().all(Json::is_string))
}

fn is_text_list(json: &Json) -> bool {
    json.as_array()
        .is_some_and(|list| list.iter().all(Json::is_string))
}

fn is_counts(json: &Json) -> bool {
    json.is_object()
        && ["upload", "download", "total", "expire"]
            .iter()
            .all(|key| json[*key].is_null() || json[*key].is_number())
}

fn is_icons(json: &Json) -> bool {
    json.as_array().is_some_and(|icons| {
        icons
            .iter()
            .all(|icon| icon["name"].is_string() && icon["url"].is_string())
    })
}

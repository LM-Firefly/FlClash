use std::collections::HashSet;
use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};
use url::Url;

use crate::fetch::file_at;
use crate::label::trim;
use crate::record::{self, Delete, Record, Update};
use crate::rows::{self, Rows};
use crate::schema::{ICON_RECORDS, ICON_SETS};
use crate::state::State;
use crate::updates::Item;
use crate::Result;

const RECENT: i64 = 1000;

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Icon {
    pub url: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Search {
    text: String,
}

/// What a document lists, with a name if it has one.
pub(crate) struct Gallery {
    pub name: String,
    pub icons: Json,
}

impl Gallery {
    /// None for what lists no icon.
    pub fn read(text: &str) -> Option<Self> {
        let document: Json = serde_json::from_str(text).ok()?;
        let mut seen = HashSet::new();
        let icons = document["icons"].as_array()?.iter().filter_map(|icon| {
            let url = icon["url"].as_str()?;
            if !is_web(url) || !seen.insert(url) {
                return None;
            }
            let name = trim(icon["name"].as_str().unwrap_or_default());
            let name = match name.is_empty() {
                true => file_at(url).unwrap_or_default(),
                false => name.to_owned(),
            };
            Some(json!({"name": name, "url": url}))
        });
        let icons: Vec<_> = icons.collect();
        (!icons.is_empty()).then(|| Gallery {
            name: trim(document["name"].as_str().unwrap_or_default()).to_owned(),
            icons: icons.into(),
        })
    }
}

fn is_web(url: &str) -> bool {
    Url::parse(url).is_ok_and(|url| ["http", "https"].contains(&url.scheme()) && url.has_host())
}

pub(crate) fn create(tx: &Connection, row: &Map<String, Json>) -> Result<()> {
    record::insert(tx, &ICON_SETS, row, &[])
}

pub(crate) fn update(tx: &Connection, update: Update) -> Result<bool> {
    let Some(mut set) = Record::expected(tx, &ICON_SETS, update.id, &update.edit)? else {
        return Ok(false);
    };
    set.apply(&update.edit, &["order"])?;
    set.write(tx)?;
    Ok(true)
}

pub(crate) fn delete(state: &mut State, Delete { id }: Delete) -> Result<()> {
    state.write(|tx, _| record::delete(tx, &ICON_SETS, id))?;
    state.downloads.end_deleted(Item::IconSet(id));
    Ok(())
}

/// Keeps an icon among the ones offered again.
pub(crate) fn used(tx: &Connection, url: &str) -> Result<()> {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    tx.execute(
        "INSERT INTO icon_records (url, last_accessed) VALUES (?, ?)
         ON CONFLICT (url) DO UPDATE SET last_accessed = excluded.last_accessed",
        params![url, now.unwrap_or_default().as_millis() as i64],
    )?;
    tx.execute(
        "DELETE FROM icon_records WHERE url IN (
           SELECT url FROM icon_records ORDER BY last_accessed DESC LIMIT -1 OFFSET ?)",
        [RECENT],
    )?;
    Ok(())
}

pub(crate) fn forget(tx: &Connection, icon: Icon) -> Result<()> {
    tx.execute("DELETE FROM icon_records WHERE url = ?", [icon.url])?;
    Ok(())
}

pub(crate) fn find(conn: &Connection, search: Search) -> Result<Rows> {
    let clause = "WHERE url LIKE '%' || ? || '%' ORDER BY last_accessed DESC";
    rows::read(conn, &ICON_RECORDS, clause, [search.text])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_gallery_lists_each_web_icon_once() {
        let read = Gallery::read(
            r#"{"name": " Qure ", "description": "x", "icons": [
                {"name": " Hong_Kong.png ", "url": "https://example.com/hk.png"},
                {"url": "https://example.com/a%20b/Japan%20x.svg?raw=true"},
                {"name": "again", "url": "https://example.com/hk.png"},
                {"name": "ftp", "url": "ftp://example.com/b.png"},
                {"name": "relative", "url": "c.png"},
                {"name": "missing"},
                "https://example.com/d.png"
            ]}"#,
        );
        let read = read.unwrap();
        assert_eq!(read.name, "Qure");
        assert_eq!(
            read.icons,
            json!([
                {"name": "Hong_Kong.png", "url": "https://example.com/hk.png"},
                {"name": "Japan x.svg", "url": "https://example.com/a%20b/Japan%20x.svg?raw=true"},
            ])
        );
    }

    #[test]
    fn what_lists_no_icon_is_no_gallery() {
        for text in [
            "not json",
            "[]",
            r#"{"name": "x"}"#,
            r#"{"icons": [{"name": "x", "url": "file:///x.png"}]}"#,
        ] {
            assert!(Gallery::read(text).is_none(), "{text}");
        }
    }
}

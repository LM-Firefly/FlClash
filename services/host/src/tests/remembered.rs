use std::sync::Arc;

use rusqlite::Connection;
use serde_json::{json, Value as Json};

use super::commands::App;
use super::{at, dump, open_state};
use crate::remembered::{Found, TABLE};
use crate::state::State;

fn put(app: &mut App, key: &str, value: &str) {
    let found = json!({"key": key, "value": value});
    app.call("remembered.put", &found).unwrap();
}

fn found(key: &str, value: &str) -> Found {
    serde_json::from_value(json!({"key": key, "value": value})).unwrap()
}

fn has_table(conn: &Connection) -> bool {
    conn.table_exists(None, TABLE).unwrap()
}

#[test]
fn what_was_found_is_shown_at_once_and_after_a_start() {
    let mut app = App::seeded();
    let conn = &app.state.database.conn;
    assert_eq!(app.shown()["topics"][TABLE], json!({}));
    assert!(!has_table(conn), "made by the first write");
    let tables = app.shown()["topics"]["tables"].clone();

    put(&mut app, "a", "1");
    put(&mut app, "b", "not JSON {");
    put(&mut app, "a", "2");

    let expected = json!({"a": "2", "b": "not JSON {"});
    assert_eq!(app.shown()["topics"][TABLE], expected);
    assert_eq!(app.shown()["topics"]["tables"], tables, "no list reads it");
    let topics = Arc::default();
    drop(app.state);
    let _again = open_state(&at(app.home.path()), Arc::clone(&topics)).unwrap();
    let shown: Json = serde_json::from_slice(&topics.watch().0).unwrap();
    assert_eq!(shown["topics"][TABLE], expected);
}

#[test]
fn one_that_cannot_be_read_is_none() {
    let app = App::seeded();
    let conn = &app.state.database.conn;
    conn.execute_batch("CREATE TABLE remembered (key TEXT); INSERT INTO remembered VALUES ('a')")
        .unwrap();
    drop(app.state);
    let topics = Arc::default();
    let _again = open_state(&at(app.home.path()), Arc::clone(&topics)).unwrap();
    let shown: Json = serde_json::from_slice(&topics.watch().0).unwrap();
    assert_eq!(shown["topics"][TABLE], json!({}));
}

#[test]
fn a_backup_leaves_it_out_and_the_database_keeps_it() {
    let mut app = App::seeded();
    let without = dump(&app.state.database.conn);
    put(&mut app, "secret", "only here");
    let copies = tempfile::tempdir().unwrap();
    let path = copies.path().join("database.sqlite");
    app.state.database.back_up(&path).unwrap();

    assert_eq!(dump(&Connection::open(&path).unwrap()), without);
    let bytes = std::fs::read(&path).unwrap();
    let left = bytes.windows(9).any(|bytes| bytes == b"only here");
    assert!(!left, "nor in a page that is free now");
    assert_eq!(app.shown()["topics"][TABLE], json!({"secret": "only here"}));
}

pub(super) fn remember(state: &mut State, value: &str) {
    let value = found("a", value);
    state
        .write(|tx, _| crate::remembered::put(tx, value))
        .unwrap();
}

mod backup;
pub(crate) mod commands;
mod dart;
mod deletion;
#[cfg(target_os = "macos")]
mod domain;
pub(crate) mod fetch;
mod files;
pub(crate) mod host;
mod icon_cache;
mod ip_qualities;
mod moving;
mod names;
pub(crate) mod net;
mod on_demand;
mod passwords;
mod proxy_providers;
mod queries;
mod recipe;
mod remembered;
mod restore;
mod resume;
mod same;
mod settings;
mod store;
pub(crate) mod updates;
mod upgrade;
mod usage;
mod vpn;
pub(crate) mod web_dav;

use std::cell::RefCell;
use std::collections::BTreeMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

use rusqlite::types::Value;
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use crate::state::{Shown, State};
use crate::topics::Topics;
use crate::{CorePort, Home, Host, Own, Result, SettingsStore};

const FILE: &str = "database.sqlite";
const SETTINGS: &str = "shared_preferences.json";

pub(crate) fn at(directory: &Path) -> Home {
    Home {
        data: directory.into(),
        files: directory.into(),
        cache: directory.join("cache"),
    }
}

fn samples(directory: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join(directory)
}

pub(crate) fn sample(name: &str) -> String {
    let path = samples(&format!("{name}.sql"));
    fs::read_to_string(&path).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
}

pub(crate) fn golden(name: &str) -> Json {
    let path = samples(&format!("{name}.json"));
    serde_json::from_str(&fs::read_to_string(path).unwrap()).unwrap()
}

pub(crate) fn seed(directory: &Path, sql: &str) {
    fs::create_dir_all(directory).unwrap();
    let conn = Connection::open(directory.join(FILE)).unwrap();
    conn.execute_batch(&format!(
        "PRAGMA synchronous = OFF; PRAGMA foreign_keys = OFF; {sql}"
    ))
    .unwrap();
}

/// Beside the rows of a backup, which is none without it.
fn describe(staging: &Path) {
    fs::write(staging.join("config.json"), r#"{"version": 1}"#).unwrap();
}

fn start(home: &Path, build: &str) -> (Arc<Host>, CorePort) {
    let store = SettingsStore::from(Own::File(home.join(SETTINGS)));
    Host::start(&at(home), build, store, Box::new(|_| ()), None).unwrap()
}

fn open_state(home: &Home, topics: Arc<Topics>) -> Result<State> {
    let store = SettingsStore::from(Own::File(home.data.join(SETTINGS)));
    State::open_with(home, topics, store, Box::new(|_| ()), Shown::default())
}

fn open(directory: &Path) -> Connection {
    let conn = Connection::open(directory.join(FILE)).unwrap();
    conn.pragma_update(None, "journal_mode", "WAL").unwrap();
    conn.pragma_update(None, "wal_autocheckpoint", 0).unwrap();
    conn
}

/// `dumpOf` in `test/database/state_samples_test.dart` writes the same.
fn dump(conn: &Connection) -> Json {
    let mut query = conn
        .prepare(
            "SELECT type || ' ' || name, name, sql FROM sqlite_master WHERE sql IS NOT NULL \
             ORDER BY type, name",
        )
        .unwrap();
    let mut entities = query.query([]).unwrap();
    let (mut schema, mut tables) = (Map::new(), Map::new());
    while let Some(entity) = entities.next().unwrap() {
        let (key, name): (String, String) = (entity.get(0).unwrap(), entity.get(1).unwrap());
        if key.starts_with("table") {
            tables.insert(name.clone(), rows(conn, &name));
        }
        schema.insert(key, entity.get::<_, String>(2).unwrap().into());
    }
    let version = crate::upgrade::version(conn).unwrap();
    json!({"version": version, "schema": schema, "rows": tables})
}

fn rows(conn: &Connection, table: &str) -> Json {
    let mut query = conn
        .prepare(&format!("SELECT * FROM \"{table}\" ORDER BY 1, 2"))
        .unwrap();
    let names: Vec<_> = query.column_names().map(str::to_owned).collect();
    let rows = query.query_map([], |row| {
        let mut columns = Map::new();
        for (index, name) in names.iter().enumerate() {
            let value = match row.get(index)? {
                Value::Null => Json::Null,
                Value::Integer(value) => value.into(),
                Value::Real(value) => value.into(),
                Value::Text(value) => value.into(),
                Value::Blob(_) => panic!("no column holds a blob"),
            };
            columns.insert(name.clone(), value);
        }
        Ok(Json::from(columns))
    });
    rows.unwrap().collect::<rusqlite::Result<_>>().unwrap()
}

fn dump_of(directory: &Path) -> Json {
    dump(&Connection::open(directory.join(FILE)).unwrap())
}

fn tree(root: &Path) -> BTreeMap<String, String> {
    let mut files = BTreeMap::new();
    let mut pending = vec![root.to_path_buf()];
    while let Some(directory) = pending.pop() {
        for entry in fs::read_dir(directory).unwrap() {
            let path = entry.unwrap().path();
            if path.is_dir() {
                pending.push(path);
                continue;
            }
            let name = path.strip_prefix(root).unwrap().to_str().unwrap();
            if !name.contains(FILE) && name != SETTINGS {
                files.insert(name.replace('\\', "/"), fs::read_to_string(&path).unwrap());
            }
        }
    }
    files
}

/// Breaks off whatever `conn` runs at its `step`th check, of which a statement
/// has one for each `every` instructions, and answers how many there were.
fn break_off(conn: &mut Connection, every: i32, step: usize) -> Arc<AtomicUsize> {
    let seen = Arc::new(AtomicUsize::new(0));
    let count = seen.clone();
    let handler = move || count.fetch_add(1, Ordering::Relaxed) == step;
    conn.progress_handler(every, Some(handler)).unwrap();
    seen
}

type Fails = Box<dyn Fn(usize) -> bool>;

thread_local! {
    static STEPS: RefCell<(usize, Option<Fails>)> = const { RefCell::new((0, None)) };
}

pub(crate) fn step() -> io::Result<()> {
    STEPS.with_borrow_mut(|(at, fails)| {
        let failed = fails.as_ref().is_some_and(|fails| fails(*at));
        *at += 1;
        match failed {
            true => Err(io::ErrorKind::Other.into()),
            false => Ok(()),
        }
    })
}

pub(crate) fn failing<R>(
    fails: impl Fn(usize) -> bool + 'static,
    job: impl FnOnce() -> R,
) -> (R, usize) {
    STEPS.set((0, Some(Box::new(fails))));
    let result = job();
    (result, STEPS.take().0)
}

/// What a power cut leaves: the log written up to each frame, and up to the
/// middle of each.
fn cut_logs(directory: &Path, mut check: impl FnMut(Json)) {
    const HEADER: usize = 32;
    const FRAME: usize = 4096 + 24;
    let log = fs::read(directory.join("database.sqlite-wal")).unwrap();
    assert!(log.len() > HEADER + 2 * FRAME, "the log holds the change");
    let cut = tempfile::tempdir().unwrap();
    for length in (0..=log.len()).step_by(FRAME / 2).chain([log.len()]) {
        fs::copy(directory.join(FILE), cut.path().join(FILE)).unwrap();
        fs::write(cut.path().join("database.sqlite-wal"), &log[..length]).unwrap();
        check(dump_of(cut.path()));
        let _ = fs::remove_file(cut.path().join("database.sqlite-shm"));
    }
}

/// YAML whose last value is `nested` lists deeper with each of `aliases`.
pub(crate) fn deep(aliases: usize, nested: usize) -> String {
    let (open, close) = ("[".repeat(nested), "]".repeat(nested));
    let levels =
        (1..=aliases).map(|level| format!("a{level}: &a{level} {open}*a{}{close}\n", level - 1));
    format!("a0: &a0 [x]\n{}", levels.collect::<String>())
}

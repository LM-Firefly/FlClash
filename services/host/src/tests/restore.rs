use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::Arc;

use concord_proto::ApiError;
use tempfile::TempDir;

use serde_json::{json, Value as Json};

use concord_message::encode;

use super::commands::App;
use super::remembered::remember;
use super::{
    at, break_off, cut_logs, describe, dump, dump_of, failing, golden, open_state, sample, seed,
    tree, FILE,
};
use crate::files;
use crate::remembered;
use crate::restore::{self, Restore, Source};
use crate::settings::pending;
use crate::snapshot::STORED;
use crate::state::State;
use crate::{Database, Error, Home};

struct Case {
    root: TempDir,
}

impl Case {
    fn new(backup: &str) -> Self {
        let case = Case {
            root: tempfile::tempdir().unwrap(),
        };
        seed(&case.home(), &sample("restore/live"));
        seed(&case.staging(), &sample(backup));
        case
    }

    fn home(&self) -> std::path::PathBuf {
        self.root.path().join("home")
    }

    fn staging(&self) -> std::path::PathBuf {
        self.root.path().join("staging")
    }

    fn with_files(self) -> Self {
        for (name, text) in [
            ("profiles/1.yaml", "live 1"),
            ("profiles/7.yaml", "live 7"),
            ("scripts/5.js", "live script"),
            ("providers/rules/2539b4c130d866202bfc80f57036db8e", "no row"),
            ("mitm/modules/1.txt", "live module"),
            ("mitm/modules/9.txt", "only here"),
        ] {
            write(&self.home(), name, text);
        }
        for (name, text) in [
            ("profiles/1.yaml", "backup 1"),
            ("profiles/2.yaml", "backup 2"),
            ("scripts/5.js", "backup script"),
            ("mitm/modules/2.txt", "backup module"),
            ("mitm/resources/bb.json", "attachment"),
            ("mitm/resources/ca.key", "named by no module"),
        ] {
            write(&self.staging(), name, text);
        }
        self
    }

    /// Hands the backup over as the app does, which is once the host is open.
    fn open(&self) -> State {
        let state = open_state(&at(&self.home()), Arc::default()).unwrap();
        let temp = self.home().join("temp");
        fs::create_dir_all(&temp).unwrap();
        fs::rename(self.staging(), temp.join("staging")).unwrap();
        describe(&temp.join("staging"));
        state
    }

    fn restore(&self) -> Result<State, Error> {
        let mut state = self.open();
        restore(&mut state, None)?;
        Ok(state)
    }

    fn files(&self) -> BTreeMap<String, String> {
        let mut files = tree(&self.home());
        files.retain(|name, _| !name.starts_with("temp/staging/"));
        files
    }
}

fn staged(rows: Option<Json>) -> Restore {
    Restore {
        from: "temp/staging".into(),
        source: rows.map_or(Source::Archive { all: true }, Source::Rows),
        settings: None,
    }
}

fn restore(state: &mut State, rows: Option<Json>) -> Result<(), Error> {
    restore::run(state, staged(rows)).map(drop)
}

fn write(root: &Path, name: &str, text: &str) {
    let path = root.join(name);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, text).unwrap();
}

/// The settings of a restore stay beside its rows until they are saved too.
fn without_pending(mut dump: Json) -> Json {
    let schema = dump["schema"].as_object_mut().unwrap();
    schema.remove(&format!("table {}", pending::TABLE));
    dump["rows"].as_object_mut().unwrap().remove(pending::TABLE);
    dump
}

#[test]
fn a_backup_takes_the_place_of_the_rows_here() {
    for (backup, expected) in [
        ("upgrade/v0.9.6-pre.3", "restore/current-replace"),
        ("upgrade/v0.8.99-pre.1", "restore/older-replace"),
    ] {
        let state = Case::new(backup).restore().unwrap();
        assert_eq!(dump(&state.database.conn), golden(expected), "{backup}");
    }
}

#[test]
fn a_restore_leaves_what_was_found_here() {
    let case = Case::new("upgrade/v0.9.6-pre.3");
    seed(
        &case.staging(),
        "CREATE TABLE remembered (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
         INSERT INTO remembered VALUES ('a', 'theirs'), ('b', 'theirs')",
    );
    let mut state = case.open();
    remember(&mut state, "ours");
    restore(&mut state, None).unwrap();
    let kept = remembered::all(&state.database.conn).unwrap();
    assert_eq!(kept, BTreeMap::from([("a".into(), "ours".into())]));
}

/// `test/database/state_samples_test.dart` writes them.
#[test]
fn rows_from_before_there_was_a_database_all_arrive() {
    let home = tempfile::tempdir().unwrap();
    let mut state = State::open(&at(home.path()), Arc::default()).unwrap();
    let rows = golden("restore/rows");
    write(home.path(), "profiles/before.yaml", "of the settings");
    restore(&mut state, Some(rows.clone())).unwrap();
    let source = text(home.path().join("profiles/before.yaml"));
    assert_eq!(source.as_deref(), Some("of the settings"));
    let held = dump(&state.database.conn)["rows"].clone();
    for (table, given) in rows.as_object().unwrap() {
        let (held, given) = (held[table].as_array().unwrap(), given.as_array().unwrap());
        assert!(!given.is_empty() && held.len() == given.len(), "{table}");
        for row in given {
            let has = |held: &&Json| {
                let mut columns = row.as_object().unwrap().iter();
                columns.all(|(name, value)| match (value, &held[name]) {
                    (Json::Bool(value), held) => held == &json!(i64::from(*value)),
                    (Json::Object(_) | Json::Array(_), Json::String(text)) => {
                        serde_json::from_str::<Json>(text).unwrap() == *value
                    }
                    (value, held) => held == value,
                })
            };
            assert!(
                held.iter().any(|held| has(&held)),
                "{table}: {row}\n{held:?}"
            );
        }
    }
    let kinds = held["profiles"].as_array().unwrap().iter();
    let kinds: Vec<_> = kinds
        .map(|row| (row["script_id"].is_null(), &row["extend_type"]))
        .collect();
    assert_eq!(
        kinds,
        [(true, &json!("standard")), (false, &json!("script"))]
    );
}

#[test]
fn profiles_alone_leave_the_icon_sets() {
    let case = Case::new("upgrade/v0.9.6-pre.3");
    let mut state = case.open();
    let icons = |state: &State| dump(&state.database.conn)["rows"]["icon_sets"].clone();
    let before = icons(&state);
    let profiles = Restore {
        source: Source::Archive { all: false },
        ..staged(None)
    };
    restore::run(&mut state, profiles).unwrap();
    assert_eq!(icons(&state), before);
}

#[test]
fn a_backup_with_a_row_this_build_cannot_read_changes_nothing() {
    let fraction = |column: &str| {
        format!(
            "CREATE TABLE odd AS SELECT * FROM scripts; UPDATE odd SET {column} = 4.5 WHERE id = 4;
             DROP TABLE scripts; ALTER TABLE odd RENAME TO scripts;"
        )
    };
    let (id, time) = (fraction("id"), fraction("last_update_time"));
    let odd = [
        (
            "profiles",
            "UPDATE profiles SET type = 'tomorrow' WHERE id = 1",
        ),
        ("rules", "UPDATE rules SET rule_action = 'QUANTUM'"),
        ("proxy_groups", "UPDATE proxy_groups SET type = 'tomorrow'"),
        (
            "custom_proxies",
            "UPDATE custom_proxies SET definition = '[]'",
        ),
        (
            "clash_providers",
            "UPDATE clash_providers SET behavior = 'quantum'",
        ),
        ("icon_sets", "UPDATE icon_sets SET icons = '{'"),
        ("scripts", id.as_str()),
        ("scripts", time.as_str()),
    ];
    for (table, sql) in odd {
        let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
        seed(&case.staging(), sql);
        let before = (dump_of(&case.home()), case.files());
        let error = ApiError::from(case.restore().err().expect(sql));
        assert!(error.message.contains(table), "{sql}: {error}");
        let data = serde_json::to_value(error.data).unwrap();
        assert_eq!(data["reason"], "unreadable_backup", "{sql}");
        assert_eq!((dump_of(&case.home()), case.files()), before, "{sql}");
    }
}

#[test]
fn what_a_restore_does_not_need_cannot_fail_it() {
    let case = Case::new("upgrade/v0.9.6-pre.3");
    let odd = "UPDATE profiles SET selected_map = 'x', exit_targets = '[]', overrides = '[';
         UPDATE ip_qualities SET quality = 'x', checked_at = 1.5";
    seed(&case.staging(), odd);
    let state = case.restore().unwrap();
    let rows = dump(&state.database.conn)["rows"].clone();
    let profiles = rows["profiles"].as_array().unwrap();
    assert!(!profiles.is_empty());
    assert!(profiles.iter().all(|row| row["selected_map"] == "{}"));
    assert_eq!(rows["ip_qualities"], json!([]));

    let case = Case::new("upgrade/v0.9.6-pre.3");
    seed(&case.staging(), "UPDATE icon_sets SET icons = '{'");
    let profiles = Restore {
        source: Source::Archive { all: false },
        ..staged(None)
    };
    restore::run(&mut case.open(), profiles).unwrap();
}

#[test]
fn a_backup_from_before_keeps_the_dns_it_resolved_with() {
    let case = Case::new("upgrade/v0.9.7");
    let state = case.restore().unwrap();
    let dns = |rows: &Json| -> Vec<(Json, Json)> {
        let rows = rows["rows"]["profiles"].as_array().unwrap().iter();
        rows.map(|row| (row["id"].clone(), row["overrides"].clone()))
            .collect()
    };
    let restored = dns(&dump(&state.database.conn));
    assert_eq!(restored, dns(&golden("upgrade/v0.9.7")));
}

#[test]
fn a_backup_is_refused_by_its_version() {
    for (version, newer) in [(0, false), (31, true)] {
        let case = Case::new("upgrade/v0.9.6-pre.3");
        seed(&case.staging(), &format!("PRAGMA user_version = {version}"));
        let error = case.restore().err().unwrap();
        assert_eq!(matches!(error, Error::NewerBackup), newer, "{error}");
        assert_eq!(matches!(error, Error::InvalidBackup), !newer, "{error}");
    }
    let case = Case::new("upgrade/v0.9.6-pre.3");
    fs::write(case.staging().join("database.sqlite"), "short").unwrap();
    let error = case.restore().err().unwrap();
    assert!(matches!(error, Error::InvalidBackup), "{error}");
}

#[test]
fn files_follow_the_rows_that_name_them() {
    let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
    case.restore().unwrap();
    let files = case.files();
    let text = |name: &str| files.get(name).map(String::as_str);
    assert_eq!(text("profiles/1.yaml"), Some("backup 1"));
    assert_eq!(text("profiles/2.yaml"), Some("backup 2"));
    assert_eq!(text("profiles/7.yaml"), None, "its row is gone");
    assert_eq!(text("scripts/5.js"), Some("backup script"));
    assert_eq!(text("mitm/modules/2.txt"), Some("backup module"));
    assert_eq!(text("mitm/resources/bb.json"), Some("attachment"));
    assert_eq!(text("mitm/resources/ca.key"), None);
    assert_eq!(text("mitm/modules/1.txt"), None, "it came from another URL");
    assert_eq!(text("mitm/modules/9.txt"), None, "its row is gone");
}

#[test]
fn a_backup_carries_only_attachments_and_only_from_their_directory() {
    let case = Case::new("upgrade/v0.9.6-pre.3");
    let resources = r#"{"a":"../ca.key","b":"/ca.key","c":"..","d":"","e":"x/y",
        "inline:f":"f","HTTPS://g":"g","Inline:h":"h","i":"i"}"#;
    let odd = format!("UPDATE mitm_modules SET resources = '{resources}' WHERE url IS NULL");
    seed(&case.staging(), &odd);
    for name in ["ca.key", "resources/x/y", "resources/f", "resources/g"] {
        write(&case.staging(), &format!("mitm/{name}"), "theirs");
    }
    for name in ["h", "i"] {
        write(&case.staging(), &format!("mitm/resources/{name}"), "ours");
    }
    let state = case.restore().unwrap();
    let placed: Vec<_> = case.files().into_keys().collect();
    assert_eq!(placed, ["mitm/resources/h", "mitm/resources/i"]);
    let copy = case.root.path().join("copy");
    let mut entries = state.database.back_up(&copy).unwrap();
    entries.retain(|entry| entry.contains("ca.key") || entry.starts_with("mitm/resources"));
    assert_eq!(entries, placed);
}

#[test]
fn a_backup_names_the_files_its_rows_need() {
    let case = Case::new("restore/live");
    fs::remove_file(case.home().join("database.sqlite")).unwrap();
    seed(&case.home(), &sample("upgrade/v0.9.6-pre.3"));
    let database = Database::open(&at(&case.home())).unwrap();
    let copy = case.root.path().join("copy");
    fs::create_dir(&copy).unwrap();
    let entries = database.back_up(&copy.join("database.sqlite")).unwrap();
    assert_eq!(
        entries,
        [
            "mitm/modules/2.txt",
            "mitm/resources/bb.json",
            "profiles/1.yaml",
            "profiles/2.yaml",
            "profiles/3.yaml",
            "profiles/4.yaml",
            "profiles/5.yaml",
            "providers/rules/2539b4c130d866202bfc80f57036db8e",
            "scripts/4.js",
            "scripts/5.js",
        ]
    );
    assert_eq!(dump_of(&copy), dump(&database.conn));
}

#[test]
fn a_restore_broken_off_anywhere_changes_neither_rows_nor_files() {
    let mut step = 0;
    loop {
        let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
        let mut state = case.open();
        let before = (dump(&state.database.conn), case.files());
        let seen = break_off(&mut state.database.conn, 40, step);
        let done = restore(&mut state, None).is_ok();
        let checks = seen.load(Ordering::Relaxed);
        drop(state);
        if done {
            let restored = without_pending(dump_of(&case.home()));
            assert_eq!(restored, golden("restore/current-replace"));
            if checks <= step {
                break;
            }
            step += 1;
            continue;
        }
        assert!(checks > step, "fails by itself");
        assert_eq!((dump_of(&case.home()), case.files()), before, "step {step}");
        step += 1;
    }
    assert!(step > 10, "{step}");
}

#[test]
fn a_restore_out_of_space_changes_neither_rows_nor_files() {
    let mut failures = 0;
    for spare in 0.. {
        let case = Case::new("upgrade/v0.8.99-pre.1").with_files();
        let twenty_pages = "INSERT INTO scripts (id, label, last_update_time)
             WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 40)
             SELECT 100 + i, hex(zeroblob(1000)), 0 FROM n";
        seed(&case.staging(), twenty_pages);
        let mut state = case.open();
        let conn = &state.database.conn;
        let before = (dump(conn), case.files());
        let pages: i64 = conn
            .pragma_query_value(None, "page_count", |row| row.get(0))
            .unwrap();
        conn.pragma_update(None, "max_page_count", pages + spare)
            .unwrap();
        if restore(&mut state, None).is_ok() {
            break;
        }
        let after = (dump(&state.database.conn), case.files());
        assert_eq!(after, before, "{spare} spare pages");
        failures += 1;
    }
    assert!(failures > 3, "{failures}");
}

fn text(path: impl AsRef<Path>) -> Option<String> {
    fs::read_to_string(path).ok()
}

#[test]
fn a_restore_whose_files_fail_anywhere_loses_none() {
    let broken = |fails: Box<dyn Fn(usize) -> bool>| {
        let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
        let mut state = case.open();
        let before = (dump(&state.database.conn), case.files());
        let run = || restore(&mut state, None);
        let (done, steps) = failing(fails, run);
        let after = dump(&state.database.conn);
        (case, before, after, done, steps)
    };
    let (.., steps) = broken(Box::new(|_| false));
    assert!(steps > 20, "{steps}");
    let mut undone = 0;
    for step in 0..steps {
        let (case, before, after, done, _) = broken(Box::new(move |at| at == step));
        if let Err(error) = done {
            assert!(matches!(error, Error::Io { .. }), "{step}: {error}");
            assert_eq!((after, case.files()), before, "{step}");
            undone += 1;
        }

        let (case, (rows, files), after, ..) = broken(Box::new(move |at| at >= step));
        let _ = files::clear_temp(&case.home());
        if after != rows {
            continue;
        }
        for (name, held) in files {
            let places = [case.home(), case.home().join("temp/replaced")];
            let found = places.map(|root| text(root.join(&name)));
            assert!(found.contains(&Some(held)), "killed at {step}: {name}");
        }
    }
    assert!(undone > 5, "{undone}");
}

#[test]
fn what_cannot_be_put_back_is_named_with_its_original() {
    let mut named = 0;
    for first in 0..20 {
        for second in first + 1..first + 8 {
            let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
            let mut state = case.open();
            let before = case.files();
            let fails = move |at| at == first || at == second;
            let (done, _) = failing(fails, || restore(&mut state, None));
            let Err(error) = done else { continue };
            let Error::NotPutBack { files, .. } = &error else {
                let mut left = case.files();
                left.retain(|name, _| !name.starts_with("temp/"));
                assert!(left == before, "{first}, {second}: {error}");
                continue;
            };
            let answer = error.to_string();
            for (file, original) in files {
                let name = file.strip_prefix(case.home()).unwrap().to_str().unwrap();
                let name = name.replace('\\', "/");
                assert!(answer.contains(file.to_str().unwrap()), "{answer}");
                assert_eq!(original.is_some(), before.contains_key(&name), "{name}");
                let Some(original) = original else { continue };
                assert_eq!(text(original).as_ref(), before.get(&name), "{name}");
                assert!(answer.contains(original.to_str().unwrap()), "{answer}");
                named += 1;
            }
        }
    }
    assert!(named > 0);
}

#[test]
fn a_file_that_cannot_be_placed_takes_the_others_back() {
    let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
    fs::remove_file(case.home().join("scripts/5.js")).unwrap();
    write(&case.home(), "scripts/5.js/in the way", "a directory");
    let before = (dump_of(&case.home()), case.files());
    let error = case.restore().err().unwrap();
    assert!(matches!(error, Error::Io { .. }), "{error}");
    assert_eq!((dump_of(&case.home()), case.files()), before);
}

#[test]
fn a_power_cut_leaves_the_old_rows_or_the_new() {
    let case = Case::new("upgrade/v0.9.6-pre.3");
    let mut state = case.open();
    let conn = &state.database.conn;
    conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE); PRAGMA wal_autocheckpoint = 0")
        .unwrap();
    let (before, after) = (dump(conn), golden("restore/current-replace"));
    restore(&mut state, None).unwrap();
    let (mut old, mut new) = (0, 0);
    cut_logs(&case.home(), |found| {
        if found == before {
            old += 1;
        } else {
            assert_eq!(without_pending(found), after);
            new += 1;
        }
    });
    assert!(old > 2 && new > 0, "{old} old, {new} new");
}

#[test]
fn a_sweep_takes_only_what_no_row_names() {
    let case = Case::new("restore/live").with_files();
    let database = Database::open(&at(&case.home())).unwrap();
    database
        .conn
        .execute_batch("UPDATE profiles SET type = 'tomorrow' WHERE id = 7")
        .unwrap();
    for name in [
        "profiles/2.yaml",
        "profiles/sources/empty.yaml",
        "profiles/sources/1.yaml",
        "profiles/sources/2.yaml",
        "profiles/providers/1/rules/a",
        "profiles/providers/2/rules/a",
        "scripts/notes.txt",
        "mitm/modules/3.txt",
    ] {
        write(&case.home(), name, "");
    }
    database.sweep().unwrap();
    let kept: Vec<_> = case.files().into_keys().collect();
    assert_eq!(
        kept,
        [
            "mitm/modules/1.txt",
            "mitm/modules/9.txt",
            "profiles/1.yaml",
            "profiles/7.yaml",
            "profiles/providers/1/rules/a",
            "profiles/sources/1.yaml",
            "profiles/sources/empty.yaml",
            "scripts/5.js",
        ]
    );
}

#[test]
fn a_restore_shows_every_table_it_changed() {
    let mut app = App::seeded();
    let empty = app.home.path().join("temp/staging");
    fs::create_dir_all(&empty).unwrap();
    drop(Database::open(&at(&empty)).unwrap());
    describe(&empty);
    let before = app.shown();
    let params = json!({"from": "temp/staging", "source": {"archive": {"all": true}}});
    let restore: Restore = serde_json::from_value(params).unwrap();
    let run = |state: &mut State| encode(&restore::run(state, restore)?);
    app.state.run(run).unwrap();
    let after = app.shown();
    assert_eq!(after["topics"]["profiles"], json!([]));
    let rows = app.contents();
    let kept: Vec<_> = rows.as_object().unwrap().keys().collect();
    assert_eq!(kept, ["icon_records", "ip_qualities"]);
    for table in STORED.iter().map(|stored| stored.table.name) {
        let of = |shown: &Json| shown["topics"]["tables"][table].as_u64();
        assert!(table == "profiles" || of(&after) > of(&before), "{table}");
    }
}

#[test]
fn a_database_and_its_files_may_lie_apart() {
    let case = Case::new("upgrade/v0.9.6-pre.3").with_files();
    let home = Home {
        data: case.home(),
        files: case.root.path().join("shared"),
        cache: case.root.path().join("cache"),
    };
    let mut state = open_state(&home, Arc::default()).unwrap();
    fs::create_dir_all(home.files.join("temp")).unwrap();
    fs::rename(case.staging(), home.files.join("temp/staging")).unwrap();
    describe(&home.files.join("temp/staging"));
    let before = case.files();
    restore(&mut state, None).unwrap();
    assert_eq!(case.files(), before);
    let profile = fs::read_to_string(home.files.join("profiles/2.yaml"));
    assert_eq!(profile.unwrap(), "backup 2");
    assert!(!home.files.join(FILE).exists());
}

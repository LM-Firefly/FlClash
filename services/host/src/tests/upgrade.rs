use std::fs;
use std::sync::atomic::Ordering;

use rusqlite::Connection;

use super::{at, break_off, cut_logs, dump, dump_of, golden, open, sample, samples, seed};
use crate::upgrade::{run, version};
use crate::{schema, Database};

fn names() -> Vec<String> {
    let mut names: Vec<_> = fs::read_dir(samples("upgrade"))
        .unwrap()
        .map(|entry| entry.unwrap().path())
        .filter(|path| path.extension().is_some_and(|kind| kind == "sql"))
        .map(|path| path.file_stem().unwrap().to_str().unwrap().to_owned())
        .collect();
    names.sort();
    assert!(names.len() >= 20, "{names:?}");
    names
}

#[test]
fn every_sample_upgrades_to_what_drift_made_of_it() {
    for name in names() {
        let mut conn = in_memory(&name);
        run(&mut conn).unwrap_or_else(|error| panic!("{name}: {error}"));
        assert_eq!(dump(&conn), golden(&format!("upgrade/{name}")), "{name}");
        run(&mut conn).unwrap();
        assert_eq!(dump(&conn), golden(&format!("upgrade/{name}")), "{name}");
    }
}

#[test]
fn dns_left_alone_after_the_upgrade_is_not_turned_on_again() {
    let home = tempfile::tempdir().unwrap();
    seed(home.path(), &sample("upgrade/v0.9.7"));
    drop(Database::open(&at(home.path())).unwrap());
    let untouched = r#"{"dns":{"ipv6":true},"dns-override-keys":["ipv6"]}"#;
    let change = format!("UPDATE profiles SET overrides = '{untouched}' WHERE id = 6");
    open(home.path()).execute_batch(&change).unwrap();
    let database = Database::open(&at(home.path())).unwrap();
    let mut query = database
        .conn
        .prepare("SELECT overrides FROM profiles WHERE id = 6");
    let kept: String = query
        .as_mut()
        .unwrap()
        .query_row([], |row| row.get(0))
        .unwrap();
    assert_eq!(kept, untouched);
}

#[test]
fn a_new_database_is_the_one_drift_creates() {
    let home = tempfile::tempdir().unwrap();
    let database = Database::open(&at(home.path())).unwrap();
    assert_eq!(dump(&database.conn), golden("upgrade/new"));
    let on: bool = database
        .conn
        .pragma_query_value(None, "foreign_keys", |row| row.get(0))
        .unwrap();
    assert!(on);
}

#[test]
fn a_creation_cut_short_is_taken_up_again() {
    let mut conn = Connection::open_in_memory().unwrap();
    conn.execute_batch(&schema::PROFILES.create_as("profiles"))
        .unwrap();
    run(&mut conn).unwrap();
    assert_eq!(dump(&conn), golden("upgrade/new"));
}

#[test]
fn an_upgrade_broken_off_anywhere_changes_nothing() {
    for name in names() {
        let mut step = 0;
        loop {
            let home = tempfile::tempdir().unwrap();
            seed(home.path(), &sample(&format!("upgrade/{name}")));
            let before = dump_of(home.path());
            let mut conn = open(home.path());
            let seen = break_off(&mut conn, 40, step);
            let done = run(&mut conn).is_ok();
            let checks = seen.load(Ordering::Relaxed);
            drop(conn);
            let after = dump_of(home.path());
            if done {
                assert!(checks <= step, "{name}: step {step} was not broken off");
                assert_eq!(after, golden(&format!("upgrade/{name}")), "{name}");
                break;
            }
            assert!(checks > step, "{name}: fails by itself");
            assert_eq!(after, before, "{name} at step {step}");
            step += 1 + step / 8;
        }
        let version = version(&in_memory(&name)).unwrap();
        assert!(step > 0 || version >= schema::VERSION, "{name}");
    }
}

fn in_memory(name: &str) -> Connection {
    let conn = Connection::open_in_memory().unwrap();
    let sql = sample(&format!("upgrade/{name}"));
    // On again, as the bundled SQLite opens a file.
    conn.execute_batch(&format!(
        "PRAGMA foreign_keys = OFF; {sql}; PRAGMA foreign_keys = ON"
    ))
    .unwrap();
    conn
}

#[test]
fn an_upgrade_out_of_space_changes_nothing() {
    let name = "upgrade/v0.8.92-pre.1";
    let mut failures = 0;
    for spare in 0.. {
        let home = tempfile::tempdir().unwrap();
        seed(home.path(), &sample(name));
        let before = dump_of(home.path());
        let mut conn = open(home.path());
        let pages: i64 = conn
            .pragma_query_value(None, "page_count", |row| row.get(0))
            .unwrap();
        conn.pragma_update(None, "max_page_count", pages + spare)
            .unwrap();
        let done = run(&mut conn).is_ok();
        drop(conn);
        if done {
            assert_eq!(dump_of(home.path()), golden(name));
            break;
        }
        assert_eq!(dump_of(home.path()), before, "{spare} spare pages");
        failures += 1;
    }
    assert!(failures > 3, "{failures}");
}

#[test]
fn a_power_cut_leaves_the_old_database_or_the_new() {
    for name in ["upgrade/v0.8.92-pre.1", "upgrade/v0.8.99-pre.1"] {
        let home = tempfile::tempdir().unwrap();
        seed(home.path(), &sample(name));
        let (before, after) = (dump_of(home.path()), golden(name));
        let mut conn = open(home.path());
        run(&mut conn).unwrap();
        let (mut old, mut new) = (0, 0);
        cut_logs(home.path(), |found| {
            if found == before {
                assert_eq!(new, 0, "{name}: a longer log reads as the old one");
                old += 1;
            } else {
                assert_eq!(found, after, "{name}");
                new += 1;
            }
        });
        assert!(old > 2 && new > 0, "{name}: {old} old, {new} new");
    }
}

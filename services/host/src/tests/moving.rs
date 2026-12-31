//! A host takes over what the app kept of the settings itself.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde_json::{json, Map, Value as Json};
use tempfile::TempDir;

use super::{at, sample, seed, FILE, SETTINGS};
use crate::settings::edits::Edits;
use crate::settings::store::{Former, Own, SettingsStore};
use crate::settings::upgrades;
use crate::state::{Shown, State};
use crate::worker::Owned;
use crate::{Host, Result};

struct Phone(TempDir);

impl Phone {
    fn new() -> Self {
        Phone(tempfile::tempdir().unwrap())
    }

    fn home(&self) -> &Path {
        self.0.path()
    }

    fn path(&self) -> PathBuf {
        self.home().join(SETTINGS)
    }

    fn store(&self, former: Former) -> SettingsStore {
        let own = Own::File(self.path());
        SettingsStore { own, former }
    }

    fn open(&self, former: Former) -> Result<State> {
        let (home, log) = (at(self.home()), Box::new(|_: &str| ()));
        let store = self.store(former);
        State::open_with(&home, Arc::default(), store, log, Shown::default())
    }

    fn kept(&self) -> Map<String, Json> {
        serde_json::from_str(&fs::read_to_string(self.path()).unwrap()).unwrap()
    }

    fn is_empty(&self) -> bool {
        fs::read_dir(self.home()).unwrap().next().is_none()
    }

    /// No save works meanwhile.
    fn blocked<R>(&self, job: impl FnOnce() -> R) -> R {
        let in_the_way = self.path().with_added_extension("tmp");
        fs::create_dir(&in_the_way).unwrap();
        let result = job();
        fs::remove_dir(&in_the_way).unwrap();
        result
    }
}

/// Of this version, so that a start has nothing to change in them.
fn values(mode: &str) -> Map<String, Json> {
    let config = json!({"patchClashConfig": {"mode": mode}, "newer": 1}).to_string();
    let values = json!({
        "config": config,
        "host_credential": "name:password",
        "version": 1,
        "upgradeVersion": upgrades::LATEST,
    });
    serde_json::from_value(values).unwrap()
}

fn read(mode: &str) -> Former {
    Former::Read(values(mode))
}

fn mode(state: &State) -> Json {
    state.settings().patch()["mode"].clone()
}

#[test]
fn the_first_save_has_every_key_though_none_was_changed() {
    let phone = Phone::new();
    assert_eq!(mode(&phone.open(read("global")).unwrap()), "global");
    let kept = phone.kept();
    let kept = kept.into_iter();
    let kept: Map<_, _> = kept
        .map(|(key, value)| (key.strip_prefix("flutter.").unwrap().to_owned(), value))
        .collect();
    assert_eq!(kept, values("global"));
}

#[test]
fn a_move_cut_short_is_made_by_the_next_start() {
    let phone = Phone::new();
    fs::write(phone.path().with_added_extension("tmp"), "{\"flutter.con").unwrap();
    assert_eq!(mode(&phone.open(read("global")).unwrap()), "global");
    assert_eq!(phone.kept()["flutter.version"], 1);
    assert_eq!(fs::read_dir(phone.home()).unwrap().count(), 2, "it is gone");
}

#[test]
fn once_the_host_has_stored_any_the_former_ones_are_not_looked_at() {
    let phone = Phone::new();
    drop(phone.open(read("global")).unwrap());
    let mut others = values("direct");
    others.insert("clash_config".into(), "{\"mode\":\"direct\"}".into());
    others.insert("host_credential".into(), "other:other".into());
    let before = phone.kept();
    let damaged = Map::from_iter([("config".into(), "{".into())]);
    for former in [
        Former::Read(others),
        Former::Read(Map::new()),
        Former::Read(damaged),
        Former::Unreadable,
        Former::None,
    ] {
        assert_eq!(mode(&phone.open(former).unwrap()), "global");
        assert_eq!(phone.kept(), before);
    }

    fs::write(phone.path(), "{").unwrap();
    let error = phone.open(read("global")).err().expect("it is damaged");
    assert_eq!(target(error), "settings");
    assert_eq!(fs::read_to_string(phone.path()).unwrap(), "{");
}

fn target(error: crate::Error) -> Json {
    let error = concord_proto::ApiError::from(error);
    serde_json::to_value(error.data).unwrap()["target"].clone()
}

#[test]
fn what_cannot_be_read_is_no_new_install() {
    let phone = Phone::new();
    let error = phone.open(Former::Unreadable).err().expect("no settings");
    assert_eq!(target(error), "storage", "a reset is of no help");
    assert!(phone.is_empty());

    for (key, value, expected) in [
        ("config", json!("{"), "settings"),
        ("version", json!(2), "newer_settings"),
    ] {
        let mut values = values("global");
        values.insert(key.into(), value);
        let error = phone.open(Former::Read(values)).err().expect("no settings");
        assert_eq!(target(error), expected);
        assert!(phone.is_empty(), "{key}");
    }

    let state = phone.open(Former::Read(Map::new())).unwrap();
    assert_eq!(mode(&state), "rule");
    assert!(phone.kept().contains_key("flutter.host_credential"));
}

#[test]
fn a_move_that_cannot_be_saved_starts_and_is_tried_again() {
    let phone = Phone::new();
    let mut state = phone.blocked(|| {
        drop(phone.open(read("global")).unwrap());
        let mut state = phone.open(read("global")).unwrap();
        assert!(!phone.path().exists());
        assert!(state.due().is_some());
        state.flush().unwrap_err();
        let edits = Edits::default().set("/patchClashConfig/ipv6", true);
        state.edit(edits).unwrap();
        state
    });
    state.wake();
    assert_eq!(phone.kept()["flutter.host_credential"], "name:password");
    drop(state);
    let state = phone.open(read("direct")).unwrap();
    assert_eq!(mode(&state), "global");
    assert_eq!(state.settings().patch()["ipv6"], true);
}

/// The app clears what it kept before it has the host erase the rest.
#[test]
fn an_erase_that_did_not_reach_the_host_leaves_the_data_whole() {
    let phone = Phone::new();
    seed(phone.home(), &sample("restore/live"));
    let profiles = |state: &State| -> i64 {
        let conn = &state.database.conn;
        let count = "SELECT count(*) FROM profiles";
        conn.query_row(count, [], |row| row.get(0)).unwrap()
    };
    let there = {
        let state = phone.blocked(|| phone.open(read("global")).unwrap());
        profiles(&state)
    };
    assert!(there > 0);

    fs::remove_file(phone.path()).unwrap();
    let state = phone.open(Former::Read(Map::new())).unwrap();
    let found = (mode(&state), profiles(&state));
    assert_eq!(found, ("rule".into(), there), "as after a reset");
    drop(state);

    fs::remove_file(phone.path()).unwrap();
    drop(phone.open(read("global")).unwrap());
    let state = phone.open(Former::Read(Map::new())).unwrap();
    assert_eq!((mode(&state), profiles(&state)), ("global".into(), there));
}

#[tokio::test]
async fn a_host_that_only_erases_stores_no_settings() {
    let phone = Phone::new();
    seed(phone.home(), &sample("restore/live"));
    let store = phone.store(Former::Unreadable);
    let (host, _) = Host::start(&at(phone.home()), "1", store, Box::new(|_| ()), None).unwrap();
    host.erase().await.unwrap();
    assert!(!phone.home().join(FILE).exists());
    assert!(phone.is_empty());
}

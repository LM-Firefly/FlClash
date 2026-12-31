//! What a start finds where a restore or an erase was cut short, and the
//! settings of a backup.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};
use tempfile::TempDir;

use super::{at, failing, golden, sample, seed, start, FILE, SETTINGS};
use crate::database::{erase, finish_erase, ERASING};
use crate::restore::{self, Restore, Restored, Source};
use crate::settings::edits::Edits;
use crate::settings::pending::{Pending, TABLE};
use crate::settings::store::{Own, SettingsStore};
use crate::snapshot::STORED;
use crate::state::{Shown, State};
use crate::{Error, Home, Result};

struct Case(TempDir);

impl Case {
    /// A device with rows and settings of its own, all of them saved.
    fn new() -> Self {
        let case = Case(tempfile::tempdir().unwrap());
        seed(case.home(), &sample("restore/live"));
        let mut state = case.open().unwrap();
        state.edit(own()).unwrap();
        drop(state);
        case
    }

    fn home(&self) -> &Path {
        self.0.path()
    }

    fn path(&self) -> PathBuf {
        self.home().join(SETTINGS)
    }

    fn open(&self) -> Result<State> {
        self.open_with(SettingsStore::from(Own::File(self.path())))
    }

    fn open_with(&self, store: SettingsStore) -> Result<State> {
        let (home, log) = (at(self.home()), Box::new(|_: &str| ()));
        State::open_with(&home, Arc::default(), store, log, Shown::default())
    }

    /// The settings by the names the app has for them.
    fn values(&self) -> Map<String, Json> {
        let values: Map<String, Json> = read(&self.path());
        let named = values.into_iter();
        let named = named.map(|(key, value)| (key.replace("flutter.", ""), value));
        named.collect()
    }

    fn write(&self, values: &Map<String, Json>) {
        let named = values.iter();
        let named = named.map(|(key, value)| (format!("flutter.{key}"), value.clone()));
        let named: Map<_, _> = named.collect();
        fs::write(self.path(), Json::from(named).to_string()).unwrap();
    }

    fn unpack(&self, config: &Json, rows: Option<&str>) {
        let staging = self.home().join("temp/staging");
        let _ = fs::remove_dir_all(&staging);
        fs::create_dir_all(&staging).unwrap();
        fs::write(staging.join("config.json"), config.to_string()).unwrap();
        if let Some(rows) = rows {
            seed(&staging, &sample(rows));
        }
    }

    fn pending(&self) -> bool {
        let conn = Connection::open(self.home().join(FILE)).unwrap();
        conn.table_exists(None, TABLE).unwrap()
    }

    /// No save works while `blocked`.
    fn block(&self, blocked: bool) {
        let in_the_way = self.path().with_added_extension("tmp");
        let done = if blocked {
            fs::create_dir(&in_the_way)
        } else {
            fs::remove_dir(&in_the_way)
        };
        done.unwrap();
    }
}

fn read(path: &Path) -> Map<String, Json> {
    serde_json::from_str(&fs::read_to_string(path).unwrap()).unwrap()
}

fn own() -> Edits {
    Edits::default()
        .set("/patchClashConfig/mode", "global")
        .set("/currentProfileId", 7)
}

fn backup() -> Json {
    json!({"version": 1, "currentProfileId": 2, "patchClashConfig": {"mode": "direct"}})
}

const ROWS: &str = "upgrade/v0.9.6-pre.3";

fn restore(state: &mut State, all: bool) -> Result<Restored> {
    let restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all },
        settings: None,
    };
    restore::run(state, restore)
}

/// The mode, the current profile and whether its rows are those of the backup.
fn held(state: &State) -> (Json, Option<i64>, bool) {
    let conn = &state.database.conn;
    let count = "SELECT count(*) FROM profiles WHERE id = 2";
    let restored: i64 = conn.query_row(count, [], |row| row.get(0)).unwrap();
    let settings = state.settings();
    let mode = settings.patch()["mode"].clone();
    (mode, settings.current_profile(), restored > 0)
}

fn before() -> (Json, Option<i64>, bool) {
    ("global".into(), Some(7), false)
}

fn after() -> (Json, Option<i64>, bool) {
    ("direct".into(), Some(2), true)
}

fn stored(case: &Case) -> Json {
    let text = read(&case.path())["flutter.config"].clone();
    serde_json::from_str(text.as_str().unwrap()).unwrap()
}

#[test]
fn a_restore_takes_rows_and_settings() {
    let case = Case::new();
    let mut state = case.open().unwrap();
    assert_eq!(held(&state), before());
    case.unpack(&backup(), Some(ROWS));
    let restored = restore(&mut state, true).unwrap();
    let whole = Restored {
        port_reset: None,
        rows: true,
    };
    assert_eq!(restored, whole);
    assert_eq!(held(&state), after());
    assert_eq!(stored(&case)["patchClashConfig"]["mode"], "direct");
    assert!(!case.pending(), "nothing is left to be saved");
    state.flush().unwrap();
}

#[test]
fn a_restore_of_the_profiles_leaves_the_settings() {
    let case = Case::new();
    let mut state = case.open().unwrap();
    case.unpack(&backup(), Some(ROWS));
    restore(&mut state, false).unwrap();
    assert_eq!(held(&state), ("global".into(), Some(7), true));
    assert!(!case.pending());
}

#[test]
fn a_restore_that_fails_anywhere_leaves_rows_and_settings() {
    let case = Case::new();
    let store = fs::read_to_string(case.path()).unwrap();
    let mut state = case.open().unwrap();
    case.unpack(&backup(), Some(ROWS));
    let full = "CREATE TRIGGER full BEFORE INSERT ON proxy_groups BEGIN
        SELECT RAISE(ABORT, 'full'); END";
    let conn = &state.database.conn;
    conn.execute_batch(full).unwrap();
    let error = restore(&mut state, true).unwrap_err();
    assert!(error.to_string().contains("full"), "{error}");
    assert_eq!(held(&state), before());
    drop(state);
    assert!(!case.pending());
    assert_eq!(fs::read_to_string(case.path()).unwrap(), store);
    assert_eq!(held(&case.open().unwrap()), before());
}

/// Rows and settings are committed, and the store still has the old ones.
fn cut_short(case: &Case) {
    let mut state = case.open().unwrap();
    case.unpack(&backup(), Some(ROWS));
    case.block(true);
    restore(&mut state, true).unwrap();
    assert_eq!(held(&state), after(), "shown though it is not saved");
    let error = state.flush().unwrap_err();
    assert!(error.to_string().contains(SETTINGS), "{error}");
    drop(state);
    case.block(false);
    assert!(case.pending());
    assert_eq!(stored(case)["patchClashConfig"]["mode"], "global");
}

#[test]
fn settings_that_were_not_saved_are_saved_by_the_next_start() {
    let case = Case::new();
    cut_short(&case);
    case.block(true);
    assert_eq!(held(&case.open().unwrap()), after());
    assert!(case.pending());
    case.block(false);
    let state = case.open().unwrap();
    assert_eq!(held(&state), after());
    assert_eq!(stored(&case)["patchClashConfig"]["mode"], "direct");
    drop(state);
    assert!(!case.pending());
    assert_eq!(held(&case.open().unwrap()), after());
}

#[test]
fn settings_that_were_saved_are_not_taken_over_again() {
    let case = Case::new();
    cut_short(&case);
    let conn = Connection::open(case.home().join(FILE)).unwrap();
    let saved = Pending::read(&conn).unwrap().unwrap().config;
    drop(conn);
    let mut later: Json = serde_json::from_str(&saved).unwrap();
    later["patchClashConfig"]["mode"] = "rule".into();
    let mut values = case.values();
    values.insert("config".into(), later.to_string().into());
    case.write(&values);
    let written = fs::read_to_string(case.path()).unwrap();
    let state = case.open().unwrap();
    assert_eq!(held(&state), ("rule".into(), Some(2), true));
    drop(state);
    assert!(!case.pending());
    assert_eq!(fs::read_to_string(case.path()).unwrap(), written);
}

#[test]
fn a_backup_keeps_what_belongs_to_this_device() {
    let case = Case::new();
    let mut state = case.open().unwrap();
    let account = json!({"uri": "http://dav", "user": "me", "password": "p", "fileName": "x"});
    let apps = json!({"enable": true, "acceptList": ["here"]});
    let device = Edits::default()
        .set("/davProps", account)
        .set("/tailscale/authKey", "key")
        .set("/vpnProps/accessControlProps", apps);
    state.edit(device).unwrap();
    let own = state.settings();
    let mut config = backup();
    config["tailscale"] = json!({"authKey": "theirs", "enable": true});
    config["patchClashConfig"] = json!({
        "mixed-port": 70000, "external-controller": "127.0.0.1:9090", "mitm": {"enable": true},
    });
    case.unpack(&config, None);
    let restored = restore(&mut state, true).unwrap();
    assert_eq!(restored.port_reset, Some(70000.into()));
    let found = state.settings();
    assert_eq!(found.json()["davProps"], own.json()["davProps"]);
    assert_eq!(found.tailscale()["authKey"], "key");
    assert_eq!(found.tailscale()["inbound"], own.tailscale()["inbound"]);
    assert_eq!(found.json()["vpnProps"], own.json()["vpnProps"]);
    assert_eq!(found.patch()["mixed-port"], 7890);
    assert_eq!(found.patch()["secret"].as_str().unwrap().len(), 32);
    assert_eq!(found.tailscale()["enable"], true);
    assert_eq!(found.patch()["mitm"]["enable"], true);

    let mut config = backup();
    config["davProps"] = json!({"uri": "http://other", "user": "you", "password": ""});
    config["vpnProps"] = json!({"accessControlProps": {"rejectList": ["there"]}});
    case.unpack(&config, None);
    assert_eq!(restore(&mut state, true).unwrap(), Restored::default());
    let found = state.settings();
    assert_eq!(found.json()["davProps"]["user"], "you");
    let apps = &found.json()["vpnProps"]["accessControlProps"];
    assert_eq!(
        (&apps["enable"], &apps["acceptList"]),
        (&json!(false), &json!([]))
    );
}

#[test]
fn a_backup_neither_holds_nor_turns_on_mcp() {
    let mcp = |state: &State| state.settings().json()["mcp"].clone();
    let mut config = backup();
    config["mcp"] = json!({
        "enable": true, "port": 1234, "allowLan": true, "allowTailscale": true, "token": "theirs",
        "allowEditing": true,
    });
    for enable in [false, true] {
        let case = Case::new();
        let mut state = case.open().unwrap();
        let own = Edits::default()
            .set("/mcp/enable", enable)
            .set("/mcp/port", 2345);
        state.edit(own).unwrap();
        let own = mcp(&state);
        assert_eq!(own["token"] != "", enable);
        case.unpack(&config, None);
        restore(&mut state, true).unwrap();
        assert_eq!(mcp(&state), own);

        let staging = case.home().join("temp/staging");
        fs::create_dir_all(&staging).unwrap();
        state.back_up(&staging).unwrap();
        let config = Json::from(read(&staging.join("config.json")));
        let usual = json!({
            "enable": false, "port": 9191, "allowLan": false, "allowTailscale": false, "token": "",
            "allowEditing": false,
        });
        assert_eq!(config["mcp"], usual);
    }
}

#[test]
fn a_port_nothing_can_listen_on_is_told_once() {
    let case = Case::new();
    let mut values = case.values();
    let config = json!({"patchClashConfig": {"mixed-port": 0}}).to_string();
    values.insert("config".into(), config.into());
    case.write(&values);
    let told = || {
        let topics = Arc::default();
        let store = SettingsStore::from(Own::File(case.path()));
        let log = Box::new(|_: &str| ());
        let state = State::open_with(
            &at(case.home()),
            Arc::clone(&topics),
            store,
            log,
            Shown::default(),
        );
        let port = state.unwrap().settings().patch()["mixed-port"].clone();
        let (snapshot, _) = topics.watch();
        let snapshot: Json = serde_json::from_slice(&snapshot).unwrap();
        (port, snapshot["topics"]["port_reset"].clone())
    };
    assert_eq!(told(), (7890.into(), 0.into()));
    assert_eq!(told(), (7890.into(), Json::Null));
}

#[test]
fn only_an_archive_this_build_can_read_is_restored() {
    let case = Case::new();
    let mut state = case.open().unwrap();
    for (config, newer) in [
        (json!([]), false),
        (json!({"version": -1}), false),
        (json!({"version": "1"}), false),
        (json!({"version": null}), false),
        (json!({"version": 2}), true),
    ] {
        case.unpack(&config, Some(ROWS));
        match restore(&mut state, true).unwrap_err() {
            Error::InvalidBackup => assert!(!newer, "{config}"),
            Error::NewerBackup => assert!(newer, "{config}"),
            error => panic!("{config}: {error}"),
        }
    }
    fs::remove_file(case.home().join("temp/staging/config.json")).unwrap();
    let error = restore(&mut state, true).unwrap_err();
    assert!(matches!(error, Error::InvalidBackup), "{error}");
    assert_eq!(held(&state), before());
}

#[test]
fn a_backup_from_before_the_database_takes_the_place_of_all_but_the_icon_sets() {
    let Json::Array(cases) = golden("settings/stores") else {
        panic!("a list");
    };
    let from_before = |given: &&Json| !given["found"]["rows"]["profiles"].is_null();
    let given = cases.iter().find(from_before).expect("one with profiles");
    let case = Case::new();
    let mut state = case.open().unwrap();
    case.unpack(&given["given"]["config"], None);
    restore(&mut state, true).unwrap();
    for table in STORED.iter().map(|stored| stored.table.name) {
        let count = format!("SELECT count(*) FROM {table}");
        let conn = &state.database.conn;
        let found: i64 = conn.query_row(&count, [], |row| row.get(0)).unwrap();
        let expected = match table {
            "icon_sets" => 1,
            table => given["found"]["rows"][table].as_array().map_or(0, Vec::len),
        };
        assert_eq!(found, expected as i64, "{table}");
    }
    let app = &given["given"]["config"]["appSetting"]["locale"];
    assert_eq!(&state.settings().app()["locale"], app);
}

#[test]
fn a_backup_restores_to_the_settings_it_was_made_of() {
    let case = Case::new();
    let mut state = case.open().unwrap();
    state
        .edit(
            Edits::default()
                .set("/tailscale/authKey", "key")
                .set("/themeProps/listStyle", "segmented"),
        )
        .unwrap();
    let made_of = state.settings();
    let staging = case.home().join("temp/staging");
    fs::create_dir_all(&staging).unwrap();
    state.back_up(&staging).unwrap();
    let config = Json::from(read(&staging.join("config.json")));
    assert_eq!(
        (&config["version"], &config["tailscale"]["authKey"]),
        (&1.into(), &"".into())
    );
    state
        .edit(mode_and_list_style("direct", "divided"))
        .unwrap();
    restore(&mut state, true).unwrap();
    assert_eq!(state.settings().json(), made_of.json());
}

#[test]
fn a_setting_the_app_no_longer_has_costs_none_of_those_beside_it() {
    let case = Case::new();
    let tailscale = |routes: bool| {
        json!({
            "enable": true, "controlUrl": "https://control.example",
            "acceptRoutes": routes, "exitNodeAllowLanAccess": true,
        })
    };
    let kept = |state: &State| {
        let settings = state.settings();
        let found = settings.tailscale();
        let locale = &settings.app()["locale"];
        json!([
            found["enable"],
            found["controlUrl"],
            found["acceptRoutes"],
            locale
        ])
    };
    let expected = |routes: bool| json!([true, "https://control.example", routes, "ja"]);
    let app = json!({"restoreStrategy": "override", "locale": "ja"});
    let (mut values, mut config) = (case.values(), stored(&case));
    config["appSettingProps"] = app.clone();
    config["tailscale"] = tailscale(true);
    values.insert("config".into(), config.to_string().into());
    case.write(&values);
    let mut state = case.open().unwrap();
    assert_eq!(kept(&state), expected(true), "the settings as stored");
    let mut config = backup();
    config["appSettingProps"] = app;
    config["tailscale"] = tailscale(false);
    case.unpack(&config, Some(ROWS));
    restore(&mut state, true).unwrap();
    assert_eq!(kept(&state), expected(false), "a backup");
}

fn mode_and_list_style(mode: &str, list_style: &str) -> Edits {
    Edits::default()
        .set("/patchClashConfig/mode", mode)
        .set("/themeProps/listStyle", list_style)
}

/// Files of every kind an erase has to do with.
fn furnished() -> Case {
    let case = Case::new();
    for name in [
        "profiles/1.yaml",
        "temp/a",
        "usage.sqlite",
        "usage.sqlite-wal",
        "geoip.dat",
    ] {
        let path = case.home().join(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, "").unwrap();
    }
    case
}

fn names(case: &Case) -> Vec<String> {
    let found = fs::read_dir(case.home()).unwrap();
    let found = found.map(|entry| entry.unwrap().file_name().into_string().unwrap());
    let mut found: Vec<_> = found.filter(|name| !name.ends_with("-shm")).collect();
    found.sort();
    found
}

#[test]
fn an_erase_cut_short_anywhere_is_undone_or_finished_by_the_next_start() {
    let (mut untouched, mut fresh) = (0, 0);
    for step in 0.. {
        let case = furnished();
        let files = names(&case);
        let settings = fs::read_to_string(case.path()).unwrap();
        let place = Own::File(case.path());
        let ended = move |at: usize| at >= step;
        let (done, _) = failing(ended, || erase(&at(case.home()), &place, |_| ()));
        let there = case.home().join(FILE).exists();
        if !there {
            fs::write(case.home().join("database.sqlite-wal"), "of the old one").unwrap();
        }
        let state = case.open().unwrap();
        assert!(!case.home().join(ERASING).exists(), "step {step}");
        if there {
            assert_eq!(held(&state), before(), "step {step}");
            drop(state);
            assert_eq!(names(&case), files, "step {step}");
            assert_eq!(fs::read_to_string(case.path()).unwrap(), settings);
            untouched += 1;
        } else {
            let conn = &state.database.conn;
            let count = "SELECT count(*) FROM profiles";
            let profiles: i64 = conn.query_row(count, [], |row| row.get(0)).unwrap();
            let current = state.settings().current_profile();
            assert_eq!((profiles, current), (0, None), "step {step}");
            assert_eq!(state.settings().patch()["mode"], "rule", "step {step}");
            for gone in ["profiles", "usage.sqlite", "usage.sqlite-wal"] {
                assert!(!case.home().join(gone).exists(), "{gone} at step {step}");
            }
            assert!(case.home().join("geoip.dat").exists());
            fresh += 1;
        }
        if done.is_ok() {
            break;
        }
    }
    assert!(untouched == 2 && fresh > 5, "{untouched} {fresh}");
}

#[test]
fn an_erase_that_cannot_begin_changes_nothing() {
    let case = furnished();
    let files = names(&case);
    let (done, _) = failing(
        |at| at == 1,
        || erase(&at(case.home()), &Own::File(case.path()), |_| ()),
    );
    assert!(done.is_err());
    assert_eq!(names(&case), files);
    assert_eq!(held(&case.open().unwrap()), before());
}

#[cfg(unix)]
#[test]
fn what_an_erase_cannot_remove_is_told_and_does_not_stop_the_next_start() {
    use std::os::unix::fs::PermissionsExt;

    let case = furnished();
    let locked = case.home().join("locked");
    fs::create_dir(&locked).unwrap();
    fs::write(locked.join("state"), "").unwrap();
    let allow = |mode| fs::set_permissions(&locked, fs::Permissions::from_mode(mode)).unwrap();
    allow(0o500);
    let told = erase(&at(case.home()), &Own::File(case.path()), |_| ());
    let opened = case.open();
    allow(0o700);
    assert!(told.unwrap_err().to_string().contains("locked"));
    assert_eq!(opened.unwrap().settings().current_profile(), None);
    let names = names(&case);
    assert!(names.contains(&"locked".into()), "{names:?}");
    for gone in [ERASING, "profiles", "usage.sqlite"] {
        assert!(!names.contains(&gone.into()), "{gone}");
    }
}

#[cfg(unix)]
#[test]
fn an_erase_that_cannot_clear_the_settings_goes_on_until_it_can() {
    use std::os::unix::fs::PermissionsExt;

    let kept = tempfile::tempdir().unwrap();
    let allow = |mode| fs::set_permissions(kept.path(), fs::Permissions::from_mode(mode)).unwrap();
    let places = [
        Own::File(kept.path().join("settings.json")),
        #[cfg(target_os = "macos")]
        Own::Domain(kept.path().join("settings").to_str().unwrap().into()),
    ];
    for own in places {
        let case = furnished();
        let home = at(case.home());
        let text = Map::from_iter([("config".to_owned(), "{}".into())]);
        own.write(&text).unwrap();
        allow(0o500);
        for _ in 0..2 {
            erase(&home, &own, |_| ()).unwrap_err();
        }
        let told = concord_proto::ApiError::from(finish_erase(&home, &own, |_| ()).unwrap_err());
        allow(0o700);
        let data = serde_json::to_value(told.data).unwrap();
        assert_eq!(data, golden("wire/unavailable")["erase"], "{own:?}");
        assert!(told.message.contains("settings"), "{}", told.message);
        assert!(case.home().join(ERASING).exists(), "{own:?}");
        assert_eq!(own.read().unwrap(), text, "{own:?}");

        finish_erase(&home, &own, |_| ()).unwrap();
        assert!(!case.home().join(ERASING).exists(), "{own:?}");
        assert_eq!(own.read().unwrap(), Map::new(), "{own:?}");
    }
}

#[test]
fn a_mark_left_beside_a_later_database_erases_nothing() {
    let case = furnished();
    let place = Own::File(case.path());
    let _ = failing(|at| at >= 3, || erase(&at(case.home()), &place, |_| ()));
    assert!(case.home().join(ERASING).exists());
    seed(case.home(), &sample("restore/live"));
    assert_eq!(held(&case.open().unwrap()), before());
    assert!(!case.home().join(ERASING).exists());
}

#[test]
fn the_log_of_a_database_that_is_gone_goes_before_the_next_one() {
    let root = tempfile::tempdir().unwrap();
    let [data, files, cache] = ["data", "files", "cache"].map(|name| root.path().join(name));
    let home = Home { data, files, cache };
    for path in [&home.data, &home.files] {
        fs::create_dir(path).unwrap();
    }
    let logs = ["database.sqlite-wal", "database.sqlite-shm"].map(|name| home.data.join(name));
    for path in logs.iter().chain([&home.data.join(ERASING)]) {
        fs::write(path, "").unwrap();
    }
    finish_erase(&home, &Own::File(home.data.join(SETTINGS)), |_| ()).unwrap();
    assert!(logs.iter().all(|path| !path.exists()));
    assert!(!home.data.join(ERASING).exists());
}

#[tokio::test]
async fn only_damaged_settings_can_be_reset() {
    let case = Case::new();
    let start = || start(case.home(), "1").0;
    let whole = fs::read_to_string(case.path()).unwrap();
    let host = start();
    host.reset_settings().await.unwrap_err();
    assert_eq!(
        host.settings.borrow().as_ref().unwrap().0.patch()["mode"],
        "global"
    );
    host.close().await.unwrap();
    host.reset_settings().await.unwrap_err();
    assert_eq!(fs::read_to_string(case.path()).unwrap(), whole);

    fs::write(case.path(), "{").unwrap();
    let host = start();
    host.reset_settings().await.unwrap();
    assert!(!case.path().exists());
    host.close().await.unwrap();
    let state = case.open().unwrap();
    assert_eq!(held(&state), ("rule".into(), None, false));
    let count = "SELECT count(*) FROM profiles";
    let conn = &state.database.conn;
    let kept: i64 = conn.query_row(count, [], |row| row.get(0)).unwrap();
    assert!(kept > 0, "the profiles stay");
}

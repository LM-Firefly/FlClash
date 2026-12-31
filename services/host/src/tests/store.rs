use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use concord_common::sync::lock;
use concord_proto::ErrorData;
use regex::Regex;
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use super::{at, dump, dump_of, golden, sample, seed, start, tree};
use crate::settings::edits::Edits;
use crate::settings::effects::Effects;
use crate::settings::pending::Pending;
use crate::settings::store::{Former, Own, SettingsStore};
use crate::settings::{former, password, read, upgrades, Settings, SETTINGS};
use crate::state::{Shown, State};
use crate::topics::Topics;
use crate::worker::Owned;
use crate::{Error, Result};

const FILE: &str = "shared_preferences.json";

fn cases(name: &str) -> Vec<Json> {
    let Json::Array(cases) = golden(&format!("settings/{name}")) else {
        panic!("{name} is a list");
    };
    cases
}

/// The values of `found` that are not the default ones, by path. The keys of
/// overrides are a set, which the app keeps in the order they were chosen.
fn changes(found: &Json) -> Json {
    fn visit(path: String, found: &Json, usual: &Json, changes: &mut Map<String, Json>) {
        match (found.as_object(), usual.as_object()) {
            (Some(found), Some(usual)) if !usual.is_empty() => {
                for (name, value) in found {
                    let usual = usual.get(name).unwrap_or(&Json::Null);
                    visit(format!("{path}/{name}"), value, usual, changes);
                }
            }
            _ if found != usual => {
                changes.insert(path, found.clone());
            }
            _ => {}
        }
    }
    let mut changes = Map::new();
    let usual = read(SETTINGS, &json!({}));
    let mut found = found.clone();
    if let Some(stored) = found["davProps"]["password"].as_str() {
        found["davProps"]["password"] = password::shown(stored).into();
    }
    visit(String::new(), &found, &usual, &mut changes);
    sorted(&changes.into())
}

fn dav_password(settings: &Json) -> Option<String> {
    let stored = settings["davProps"]["password"].as_str()?;
    Some(password::shown(stored))
}

fn sorted(changes: &Json) -> Json {
    let mut changes = changes.clone();
    for (path, value) in changes.as_object_mut().unwrap() {
        if let (true, Some(keys)) = (path.ends_with("override-keys"), value.as_array_mut()) {
            keys.sort_by_key(ToString::to_string);
        }
    }
    changes
}

fn renamed(given: &Json) -> Json {
    former::renamed(given.as_object().unwrap().clone()).into()
}

#[test]
fn former_names_and_values_read_as_they_do_in_the_app() {
    for case in cases("former") {
        let found = read(SETTINGS, &renamed(&case["given"]));
        assert_eq!(changes(&found), sorted(&case["found"]), "{}", case["name"]);
    }
}

#[test]
fn upgrades_change_what_they_do_in_the_app() {
    for case in cases("upgraded") {
        for (from, expected) in case["found from"].as_array().unwrap().iter().enumerate() {
            let mut found = read(SETTINGS, &renamed(&case["given"]));
            upgrades::run(&mut found, from as i64);
            assert_eq!(
                changes(&found),
                sorted(expected),
                "{} from {from}",
                case["name"]
            );
        }
    }
}

fn unset(path: &str) -> Edits {
    serde_json::from_value(json!({"unset": [path]})).unwrap()
}

/// `values` by their keys, as the app's own store has them.
fn stored(given: &Json) -> Map<String, Json> {
    let mut values = Map::new();
    for key in ["config", "clash_config"] {
        if !given[key].is_null() {
            values.insert(key.into(), given[key].to_string().into());
        }
    }
    for key in ["version", "upgradeVersion"] {
        if given[key] != 0 {
            values.insert(key.into(), given[key].clone());
        }
    }
    values
}

fn write(directory: &Path, values: &Map<String, Json>) {
    let named = values.iter();
    let named: Map<_, _> = named
        .map(|(key, value)| (format!("flutter.{key}"), value.clone()))
        .collect();
    fs::write(directory.join(FILE), json!(named).to_string()).unwrap();
}

fn kept(directory: &Path) -> Json {
    serde_json::from_str(&fs::read_to_string(directory.join(FILE)).unwrap()).unwrap()
}

fn open(directory: &Path) -> Result<State> {
    let store = SettingsStore::from(Own::File(directory.join(FILE)));
    open_on(directory, store, Arc::default(), Shown::default())
}

fn open_on(
    directory: &Path,
    store: SettingsStore,
    topics: Arc<Topics>,
    shown: Shown,
) -> Result<State> {
    State::open_with(&at(directory), topics, store, Box::new(|_| ()), shown)
}

/// Ids are made on the spot: one shows as its place among them.
fn with_own_ids(found: &str) -> Json {
    let mut ids = BTreeMap::new();
    let made = Regex::new(r"\b\d{15,}\b").unwrap();
    let own = made.replace_all(found, |found: &regex::Captures| {
        let next = ids.len() + 1;
        ids.entry(found[0].to_owned()).or_insert(next).to_string()
    });
    serde_json::from_str(&own).unwrap()
}

#[test]
fn a_new_install_starts_with_what_its_platform_does() {
    let directory = tempfile::tempdir().unwrap();
    let found = open(directory.path()).unwrap().settings();
    let own = |name: &str, elsewhere: &str, there: bool| {
        let platforms = golden("settings/platforms");
        let own = if there {
            format!("{name} {elsewhere}")
        } else {
            name.to_owned()
        };
        platforms[own].clone()
    };
    let widgets = own("dashboardWidgets", "", false);
    assert_eq!(found.app()["dashboardWidgets"], widgets);
    let bypassed = own("bypassDomain", "on Windows", cfg!(windows));
    assert_eq!(found.network()["bypassDomain"], bypassed);
    let keys = own("hotKeyActions", "on Windows", cfg!(windows));
    assert_eq!(found.json()["hotKeyActions"], keys);
}

#[test]
fn only_a_new_install_fills_the_row_icons() {
    let filled = |directory: &Path| {
        let settings = open(directory).unwrap().settings();
        settings.json()["themeProps"]["filledPrefixIcons"].clone()
    };
    let new = tempfile::tempdir().unwrap();
    assert_eq!(filled(new.path()), true);
    assert_eq!(filled(new.path()), true, "once more");

    for config in [json!({}), json!({"themeProps": {"themeMode": "dark"}})] {
        let old = tempfile::tempdir().unwrap();
        write(old.path(), &stored(&json!({"config": config})));
        assert_eq!(filled(old.path()), false, "{config}");
    }
}

#[test]
fn rows_stay_divided_until_another_style_is_chosen() {
    let style = |state: State| state.settings().json()["themeProps"]["listStyle"].clone();
    let new = tempfile::tempdir().unwrap();
    assert_eq!(style(open(new.path()).unwrap()), "divided");

    let old = tempfile::tempdir().unwrap();
    let config = json!({"themeProps": {"themeMode": "dark"}});
    write(old.path(), &stored(&json!({"config": config})));
    assert_eq!(style(open(old.path()).unwrap()), "divided");
}

#[test]
fn stores_open_as_they_do_in_the_app() {
    for case in cases("stores") {
        let name = &case["name"];
        let directory = tempfile::tempdir().unwrap();
        let home = directory.path();
        for profile in ["first", "second"] {
            let path = home.join(format!("profiles/{profile}.yaml"));
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, format!("# {profile}")).unwrap();
        }
        write(home, &stored(&case["given"]));
        let before = kept(home);
        let state = match open(home) {
            Ok(state) => state,
            Err(error) => {
                assert_eq!(case["found"], "refused", "{name}: {error}");
                assert_eq!(kept(home), before, "{name}");
                continue;
            }
        };
        let new_install = name.as_str().unwrap().starts_with("a new install");
        if cfg!(windows) && new_install {
            continue;
        }
        let mut expected = case["found"].clone();
        if new_install {
            // The app filled no row icons; a new install of the host does.
            expected["settings"]["/themeProps/filledPrefixIcons"] = true.into();
        }
        let expected = &expected;
        let settings = state.settings();
        drop(state);
        let conn = Connection::open(home.join("database.sqlite")).unwrap();
        let of = |table: &str| super::rows(&conn, table);
        let mut files = tree(home);
        files.retain(|name, _| {
            !name.contains(FILE) && !name.contains("first") && !name.contains("second")
        });
        let found = json!({
            "settings": changes(settings.json()),
            "profiles": of("profiles"),
            "rules": of("rules"),
            "scripts": of("scripts"),
            "disabled_rules": of("disabled_rules"),
            "files": files,
        });
        let found = with_own_ids(&found.to_string());
        check(name, &found, expected);
        let after = kept(home);
        assert_eq!(after["flutter.version"], expected["version"], "{name}");
        assert_eq!(
            after["flutter.upgradeVersion"], expected["upgradeVersion"],
            "{name}"
        );
        assert!(after.get("flutter.clash_config").is_none() || expected["clearsClash"] == false);
        let again = open(home).unwrap();
        assert_eq!(again.settings().json(), settings.json(), "{name} once more");
    }
}

/// Rows as the database holds them, without the ids, times and places that are
/// given to them on the way in.
fn without_ids(rows: &Json) -> Vec<BTreeMap<&str, Json>> {
    let given = ["extend_type", "id", "last_update_time", "order"];
    let as_held = |value: &Json| match value {
        Json::Bool(value) => i64::from(*value).into(),
        Json::Array(_) | Json::Object(_) => value.to_string().into(),
        value => value.clone(),
    };
    let rows = rows.as_array().map(Vec::as_slice).unwrap_or_default();
    let rows = rows.iter().map(|row| {
        let columns = row.as_object().unwrap().iter();
        let columns = columns.map(|(name, value)| match name.as_str() {
            name if name.ends_with("_id") => (name, (!value.is_null()).into()),
            name => (name, as_held(value)),
        });
        let columns = columns.filter(|(name, value)| !given.contains(name) && !value.is_null());
        columns.collect()
    });
    rows.collect()
}

fn check(name: &Json, found: &Json, expected: &Json) {
    let mut own = sorted(&expected["settings"]);
    let mut held = found["settings"].clone();
    // The id of the current profile and the secret are made on the spot.
    for settings in [&mut own, &mut held] {
        let settings = settings.as_object_mut().unwrap();
        settings.remove("/patchClashConfig/secret");
        if !expected["rows"].is_null() {
            settings.remove("/currentProfileId");
        }
    }
    assert_eq!(held, own, "{name}");
    for table in ["profiles", "rules", "scripts", "disabled_rules"] {
        let [held, own] = [&found[table], &expected["rows"][table]].map(without_ids);
        assert_eq!(held, own, "{name} {table}");
    }
    let contents = |files: &Json| {
        let files = files.as_object().unwrap().values();
        let mut contents: Vec<_> = files
            .map(|text| text.as_str().unwrap().to_owned())
            .collect();
        contents.sort();
        contents
    };
    assert_eq!(
        contents(&found["files"]),
        contents(&expected["files"]),
        "{name}"
    );
}

#[test]
fn a_change_asks_for_what_it_does_in_the_app() {
    let asked = golden("settings/asked");
    for (path, names) in asked.as_object().unwrap() {
        let names = names.as_array().unwrap();
        let has = |name: &str| names.contains(&name.into());
        let expected = Effects {
            patch: has("patch"),
            apply: has("apply"),
            switched: has("switched"),
            listening: has("listening"),
        };
        assert_eq!(Effects::of(&format!("/{path}")), expected, "{path}");
    }
}

#[test]
fn an_edit_is_all_or_nothing() {
    let directory = tempfile::tempdir().unwrap();
    let mut state = open(directory.path()).unwrap();
    let before = state.settings();
    let refused = |state: &mut State, edits: Edits, path: &str| {
        let error = state.edit(edits).unwrap_err();
        let ErrorData::InvalidParams { path: Some(named) } = &error.data else {
            panic!("{path}: {error}");
        };
        assert_eq!(named, path);
        assert_eq!(state.settings().json(), before.json());
    };
    let mode = |edits: Edits| edits.set("/patchClashConfig/mode", "global");
    for (path, value) in [
        ("/patchClashConfig/mixed-port", json!(0)),
        ("/patchClashConfig/mixed-port", json!("7890")),
        ("/patchClashConfig/mode", json!("sideways")),
        ("/patchClashConfig/mode", Json::Null),
        ("/patchClashConfig/nothing", json!(1)),
        ("/davProps/user", json!("me")),
        ("/patchClashConfig/mode/deeper", json!(1)),
        ("/themeProps", json!({"pureBlack": "yes"})),
        ("patchClashConfig", json!({})),
    ] {
        refused(&mut state, mode(Edits::default()).set(path, value), path);
    }
    let effects = state.edit(mode(Edits::default())).unwrap();
    assert!(effects.patch && !effects.apply);
    assert_eq!(state.settings().patch()["mode"], "global");
    let again = state.edit(mode(Edits::default())).unwrap();
    assert_eq!(again, Effects::default());
    state.edit(unset("/patchClashConfig/mode")).unwrap();
    assert_eq!(state.settings().json(), before.json());
}

#[test]
fn a_group_asks_for_what_its_changed_values_do() {
    let directory = tempfile::tempdir().unwrap();
    let mut state = open(directory.path()).unwrap();
    let before = state.settings();
    let patch = Effects {
        patch: true,
        ..Effects::default()
    };
    let both = Effects {
        apply: true,
        ..patch
    };
    for (group, changed, expected) in [
        (
            "/patchClashConfig/tun",
            vec![("/enable", json!(true))],
            patch,
        ),
        (
            "/appSettingProps",
            vec![("/trafficStatistics", json!(false))],
            patch,
        ),
        (
            "/appSettingProps",
            vec![("/locale", json!("en"))],
            Effects::default(),
        ),
        ("/patchClashConfig", vec![("/mode", json!("global"))], patch),
        (
            "/patchClashConfig",
            vec![("/mode", json!("direct")), ("/hosts", json!({"a/b": "c"}))],
            both,
        ),
        (
            "/patchClashConfig",
            vec![("/external-controller", json!("127.0.0.1:9090"))],
            patch,
        ),
    ] {
        let mut value = before.json().pointer(group).unwrap().clone();
        for (path, new) in changed {
            let held = value.pointer_mut(path).unwrap();
            assert_ne!(*held, new, "{group}{path}");
            *held = new;
        }
        let set = state.edit(Edits::default().set(group, value.clone()));
        assert_eq!(set.unwrap(), expected, "{group} {value}");
        let back = state.edit(unset(group));
        assert_eq!(back.unwrap(), expected, "{group} back from {value}");
        let again = state.edit(unset(group));
        assert_eq!(again.unwrap(), Effects::default());
    }
}

#[test]
fn what_a_field_says_of_itself_decides_whether_it_can_be_null() {
    let directory = tempfile::tempdir().unwrap();
    let mut state = open(directory.path()).unwrap();
    let color = |state: &State| state.settings().json()["themeProps"]["primaryColor"].clone();
    let first = color(&state);
    assert!(first.is_number());
    let path = "/themeProps/primaryColor";
    state.edit(Edits::default().set(path, Json::Null)).unwrap();
    assert_eq!(color(&state), Json::Null);
    state.edit(unset(path)).unwrap();
    assert_eq!(color(&state), first);

    let account = json!({"uri": "http://dav", "user": "me", "password": "one", "fileName": "x"});
    state
        .edit(Edits::default().set("/davProps", account))
        .unwrap();
    let password = |state: &State| dav_password(state.settings().json());
    assert_eq!(password(&state).unwrap(), "one");
    let set = |value: Json| Edits::default().set("/davProps/password", value);
    state.edit(set("changed-since".into())).unwrap();
    assert_eq!(password(&state).unwrap(), "changed-since");
    assert!(!state
        .settings()
        .json()
        .to_string()
        .contains("changed-since"));
    state.edit(set(Json::Null)).unwrap_err();
    state.edit(unset("/davProps/uri")).unwrap_err();
    state.edit(unset("/davProps/fileName")).unwrap();
    let name = state.settings().json()["davProps"]["fileName"].clone();
    assert_eq!(name, "backup.zip");
    state
        .edit(Edits::default().set("/davProps", Json::Null))
        .unwrap();
}

#[test]
fn rows_that_cannot_be_written_leave_the_settings() {
    let directory = tempfile::tempdir().unwrap();
    let mut state = open(directory.path()).unwrap();
    let edits = || Edits::default().set("/currentProfileId", 7);
    let failed = state.write_with(edits(), |tx, _| {
        Ok(tx.execute_batch("INSERT INTO nowhere VALUES (1)")?)
    });
    assert!(matches!(failed, Err(Error::Sqlite(_))));
    assert_eq!(state.settings().current_profile(), None);
    let (_, effects) = state.write_with(edits(), |_, _| Ok(())).unwrap();
    assert!(effects.switched);
    assert_eq!(state.settings().current_profile(), Some(7));
}

#[test]
fn what_this_build_does_not_know_stays_stored() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let config = json!({
        "newer": 1,
        "appSettingProps": {"newer": [2], "locale": "en"},
        "patchClashConfig": {"tun": {"newer": 3}},
    });
    let given = json!({"config": config, "clash_config": null, "version": 1, "upgradeVersion": 9});
    write(home, &stored(&given));
    let mut state = open(home).unwrap();
    state
        .edit(Edits::default().set("/patchClashConfig/mode", "direct"))
        .unwrap();
    drop(state);
    let text = kept(home)["flutter.config"].as_str().unwrap().to_owned();
    let saved: Json = serde_json::from_str(&text).unwrap();
    assert_eq!(saved["newer"], 1);
    assert_eq!(saved["appSettingProps"]["newer"], json!([2]));
    assert_eq!(saved["patchClashConfig"]["tun"]["newer"], 3);
    assert_eq!(saved["patchClashConfig"]["mode"], "direct");
}

#[test]
fn a_damaged_store_is_left_as_it_is() {
    for text in [
        "{",
        "{\"flutter.config\": \"{\"}",
        "{\"flutter.config\": \"[]\"}",
        "\u{0}\u{0}",
    ] {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join(FILE);
        fs::write(&path, text).unwrap();
        assert!(
            matches!(open(directory.path()), Err(Error::Refused(_))),
            "{text}"
        );
        assert_eq!(fs::read_to_string(&path).unwrap(), text);
        assert!(!directory.path().join("database.sqlite").exists(), "{text}");
    }
}

fn first_install() -> Json {
    let cases = cases("stores").into_iter();
    let mut cases = cases.filter(|case| !case["found"]["rows"].is_null());
    let case = cases.find(|case| !case["given"]["clash_config"].is_null());
    case.expect("one from before the database with both parts")["given"].clone()
}

#[test]
fn rows_that_cannot_be_taken_over_leave_the_store() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    drop(State::open(&at(home), Arc::default()).unwrap());
    let conn = Connection::open(home.join("database.sqlite")).unwrap();
    let full =
        "CREATE TRIGGER full BEFORE INSERT ON profiles BEGIN SELECT RAISE(ABORT, 'full'); END";
    conn.execute_batch(full).unwrap();
    write(home, &stored(&first_install()));
    let before = kept(home);
    let error = open(home).err().expect("no row can be written");
    assert!(error.to_string().contains("full"), "{error}");
    assert_eq!(kept(home), before);
    conn.execute_batch("DROP TRIGGER full").unwrap();
    open(home).unwrap();
    assert_ne!(kept(home), before);
}

/// As a newer build left it, before an older one wrote settings with rows in them again.
#[test]
fn rows_taken_over_delete_none_that_are_here() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    seed(home, &sample("restore/live"));
    fs::create_dir(home.join("profiles")).unwrap();
    fs::write(home.join("profiles/7.yaml"), "live").unwrap();
    let without_order = |mut dump: Json| {
        let tables = dump["rows"].as_object_mut().unwrap().values_mut();
        for row in tables.flat_map(|rows| rows.as_array_mut().unwrap()) {
            row.as_object_mut().unwrap().remove("order");
        }
        dump["rows"].clone()
    };
    let before = without_order(dump_of(home));
    write(home, &stored(&first_install()));
    let state = open(home).unwrap();
    let conn = &state.database.conn;
    let after = without_order(dump(conn));
    for (table, rows) in before.as_object().unwrap() {
        let after = after[table].as_array().unwrap();
        for row in rows.as_array().unwrap() {
            assert!(after.contains(row), "{table}: {row}");
        }
    }
    let added = after["profiles"].as_array().unwrap().len();
    assert_eq!(added, before["profiles"].as_array().unwrap().len() + 2);
    let shared = "SELECT count(*) - count(DISTINCT \"order\") FROM rules";
    let shared: i64 = conn.query_row(shared, [], |row| row.get(0)).unwrap();
    assert_eq!(shared, 0);
    assert_eq!(
        fs::read_to_string(home.join("profiles/7.yaml")).unwrap(),
        "live"
    );
}

#[test]
fn a_start_that_cannot_save_an_upgrade_goes_on_without() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    write(home, &stored(&first_install()));
    let before = kept(home);
    let in_the_way = home.join("shared_preferences.json.tmp");
    fs::create_dir(&in_the_way).unwrap();
    for _ in 0..2 {
        assert_taken_over_once(&open(home).unwrap());
        assert_eq!(kept(home), before);
    }
    fs::remove_dir(&in_the_way).unwrap();
    assert_taken_over_once(&open(home).unwrap());
    assert_ne!(kept(home), before);
}

/// The rows of [`first_install`], and that the settings name one of them.
fn assert_taken_over_once(state: &State) {
    let current = "SELECT count(*), count(*) FILTER (WHERE id = ?) FROM profiles";
    let conn = &state.database.conn;
    let found = conn.query_row(current, [state.settings().current_profile()], |row| {
        Ok((row.get(0)?, row.get(1)?))
    });
    assert_eq!(found.unwrap(), (2, 1));
}

#[test]
fn settings_split_from_their_rows_outlive_a_first_save_that_failed() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let open = || {
        let store = SettingsStore {
            own: Own::File(home.join(FILE)),
            former: Former::Read(stored(&first_install())),
        };
        open_on(home, store, Arc::default(), Shown::default()).unwrap()
    };
    let is_pending = |state: &State| {
        let found = Pending::read(&state.database.conn).unwrap();
        found.is_some()
    };
    let in_the_way = home.join("shared_preferences.json.tmp");
    fs::create_dir(&in_the_way).unwrap();
    let first = open().settings();
    let state = open();
    assert_taken_over_once(&state);
    assert_eq!(state.settings().json(), first.json());
    assert!(is_pending(&state) && !home.join(FILE).exists());
    drop(state);
    fs::remove_dir(&in_the_way).unwrap();
    for _ in 0..2 {
        let state = open();
        assert_taken_over_once(&state);
        assert_eq!(state.settings().json(), first.json());
        assert!(!is_pending(&state));
    }
}

fn saved_mode(directory: &Path) -> Json {
    let text = kept(directory)["flutter.config"]
        .as_str()
        .unwrap()
        .to_owned();
    let config: Json = serde_json::from_str(&text).unwrap();
    config["patchClashConfig"]["mode"].clone()
}

fn mode(mode: &str) -> Edits {
    Edits::default().set("/patchClashConfig/mode", mode)
}

#[test]
fn a_failed_save_is_tried_once_more_and_then_with_the_next_change() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let logged = Arc::new(Mutex::new(vec![]));
    let log = {
        let logged = logged.clone();
        Box::new(move |line: &str| lock(&logged).push(line.to_owned()))
    };
    let store = SettingsStore::from(Own::File(home.join(FILE)));
    let topics = Arc::new(Topics::default());
    let mut state =
        State::open_with(&at(home), topics.clone(), store, log, Shown::default()).unwrap();
    let unsaved = || {
        let snapshot: Json = serde_json::from_slice(&topics.watch().0).unwrap();
        snapshot["topics"]["unsaved"].clone()
    };
    assert_eq!(unsaved(), Json::Null);
    let before = kept(home);
    let in_the_way = home.join("shared_preferences.json.tmp");
    fs::create_dir(&in_the_way).unwrap();
    state.edit(mode("direct")).unwrap();
    let due = state.due().expect("a change is to be saved");
    state.edit(mode("global")).unwrap();
    assert_eq!(state.due(), Some(due), "more changes put it off no further");
    state.wake();
    assert_eq!(kept(home), before);
    assert!(unsaved().as_str().unwrap().contains(FILE));
    assert!(state.due().is_some(), "tried once more");
    state.wake();
    assert_eq!(state.due(), None, "and not again by itself");
    let lines = lock(&logged).clone();
    assert_eq!(lines.len(), 2, "{lines:?}");
    assert!(lines[0].contains(FILE), "{lines:?}");
    let error = state.flush().unwrap_err();
    assert!(error.to_string().contains(FILE), "{error}");
    assert_eq!(state.settings().patch()["mode"], "global");
    fs::remove_dir(&in_the_way).unwrap();
    state
        .edit(Edits::default().set("/vpnProps/ipv6", true))
        .unwrap();
    assert_eq!(state.settings().json()["vpnProps"]["ipv6"], true);
    state.wake();
    assert_eq!(unsaved(), Json::Null);
    assert_eq!(saved_mode(home), "global");
}

#[test]
fn an_edit_is_shown_once_it_returns() {
    let directory = tempfile::tempdir().unwrap();
    let topics = Arc::new(Topics::default());
    let store = Own::File(directory.path().join(FILE)).into();
    let mut state = open_on(directory.path(), store, topics.clone(), Shown::default()).unwrap();
    let shown = || {
        let (snapshot, _) = topics.watch();
        let snapshot: Json = serde_json::from_slice(&snapshot).unwrap();
        snapshot["topics"]["patchClashConfig"]["mode"].clone()
    };
    state.edit(mode("direct")).unwrap();
    assert_eq!(shown(), "direct");
    state.write_with(mode("global"), |_, _| Ok(())).unwrap();
    assert_eq!(shown(), "global");
}

#[test]
fn the_credential_and_the_secret_are_made_once() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let opened = || {
        let (store, shown) = (
            SettingsStore::from(Own::File(home.join(FILE))),
            Shown::default(),
        );
        let state = open_on(home, store, Arc::default(), shown.clone()).unwrap();
        let credential = shown.borrow().as_ref().unwrap().1.clone();
        (state, credential)
    };
    let (mut state, credential) = opened();
    assert_eq!(credential.find(':'), Some(16));
    let path = "/patchClashConfig/external-controller";
    let secret = |state: &State| {
        state.settings().patch()["secret"]
            .as_str()
            .unwrap()
            .to_owned()
    };
    assert_eq!(secret(&state), "");
    state
        .edit(Edits::default().set(path, "127.0.0.1:9090"))
        .unwrap();
    let made = secret(&state);
    assert_eq!(made.len(), 32);
    drop(state);
    let (mut state, again) = opened();
    assert_eq!(again, credential);
    assert_eq!(secret(&state), made);
    state.edit(Edits::default().set(path, "")).unwrap();
    assert_eq!(secret(&state), "");
}

#[tokio::test]
async fn a_host_saves_a_change_soon_and_shows_it_at_once() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let (host, _core) = start(home, "test");
    let edits = mode("global").set("/onDemand/enable", true);
    let effects = host.state.run(|state| state.edit(edits)).await.unwrap();
    assert!(effects.patch && effects.listening);
    let (settings, credential) = host.settings.borrow().clone().unwrap();
    assert_eq!(settings.patch()["mode"], "global");
    assert!(settings.on_demand().enable);
    assert!(credential.contains(':'));
    let soon = Instant::now() + Duration::from_secs(10);
    while saved_mode(home) != "global" {
        assert!(Instant::now() < soon, "nothing was saved");
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    host.close().await.unwrap();
    assert!(host.settings.borrow().is_none(), "a closed host has none");
}

#[test]
fn a_plain_password_is_hidden_as_soon_as_it_is_read() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let dav = json!({"uri": "https://dav.example", "user": "someone", "password": "sample"});
    let given = json!({
        "config": {"davProps": dav}, "clash_config": null, "version": 1, "upgradeVersion": 9,
    });
    write(home, &stored(&given));
    let found = open(home).unwrap().settings();
    let password = dav_password(found.json());
    assert_eq!(password.as_deref(), Some("sample"));
    assert!(!kept(home).to_string().contains("sample"));
    assert_eq!(open(home).unwrap().settings().json(), found.json());
}

#[test]
fn a_secret_made_at_a_start_is_the_one_of_the_next() {
    let directory = tempfile::tempdir().unwrap();
    let home = directory.path();
    let config = json!({"patchClashConfig": {"external-controller": "127.0.0.1:9090"}});
    let given = json!({"config": config, "clash_config": null, "version": 1, "upgradeVersion": 9});
    write(home, &stored(&given));
    let secret = || open(home).unwrap().settings().patch()["secret"].clone();
    let made = secret();
    assert_ne!(made, "");
    assert_eq!(secret(), made);
}

/// Each fails a build with its assertions on when it names no setting.
#[test]
fn every_group_the_host_reads_is_there() {
    let settings = Settings::read(&json!({}));
    for group in [
        settings.app(),
        settings.network(),
        settings.vpn(),
        settings.patch(),
        settings.tailscale(),
        settings.proxies_style(),
    ] {
        assert!(group.json().is_object());
    }
    assert!(settings.web_dav().is_null());
    assert!(settings.hot_keys().is_array());
    assert_eq!(settings.current_profile(), None);
    assert!(!settings.on_demand().enable);
    assert!(!settings.asks_for_tun() && !settings.decrypts() && !settings.joins_tailnet());
}

#[test]
#[should_panic(expected = "no setting is called mods")]
fn a_misspelled_setting_fails_a_test() {
    let _ = Settings::read(&json!({})).patch()["mods"];
}

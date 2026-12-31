use std::collections::BTreeMap;
use std::fs;
use std::sync::atomic::Ordering;
use std::sync::Arc;

use serde_json::{json, Value as Json};

use super::commands::App;
use super::{at, break_off, tree};
use crate::files::{clear_temp, keep_private, rule_set_entry, Changes};
use crate::state::State;

const ADS: &str = "https://rules.example/ads.mrs";
const STAGED: &str = "temp/given";

impl App {
    fn with_files(files: &[&str]) -> Self {
        let app = App::seeded();
        for file in files {
            app.put(file, "old");
        }
        app.put(STAGED, "new");
        app
    }

    fn put(&self, file: &str, text: &str) {
        let path = self.home.path().join(file);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }

    fn files(&self) -> BTreeMap<String, String> {
        tree(self.home.path())
    }

    fn done(&mut self, method: &str, params: Json) -> Json {
        let answer = self.call(method, &params);
        answer.unwrap_or_else(|error| panic!("{method} {params}: {error}"))["result"].take()
    }

    fn module(&self, id: i64) -> Json {
        let modules = &self.contents()["mitm_modules"];
        let module = modules.as_array().unwrap().iter();
        module.clone().find(|row| row["id"] == id).unwrap().clone()
    }
}

fn holding(files: &[(&str, &str)]) -> BTreeMap<String, String> {
    let files = files.iter().chain(&[(STAGED, "new")]);
    files
        .map(|(name, text)| ((*name).into(), (*text).into()))
        .collect()
}

#[test]
fn a_command_changes_its_rows_and_files_together() {
    let old = rule_set_entry(61, ADS);
    let compiled = format!("{old}.mrs");
    let profile = json!({
        "id": 5, "type": "file", "label": "New", "url": "", "auto_update": false,
        "auto_update_duration_millis": 0, "selected_map": {}, "unfold_set": [],
    });
    for (method, params, before, after) in [
        (
            "profiles.create",
            json!({"row": profile, "file": STAGED}),
            vec![],
            vec![("profiles/5.yaml", "new")],
        ),
        (
            "profiles.update",
            json!({"id": 1, "set": {"last_update_date": 5}, "file": STAGED}),
            vec!["profiles/1.yaml", "profiles/sources/1.yaml"],
            vec![
                ("profiles/1.yaml", "new"),
                ("profiles/sources/1.yaml", "old"),
            ],
        ),
        (
            "profiles.delete",
            json!({"id": 1}),
            vec![
                "profiles/1.yaml",
                "profiles/sources/1.yaml",
                "profiles/providers/1/proxies/a",
                "profiles/2.yaml",
                "profiles/providers/2/proxies/a",
            ],
            vec![
                ("profiles/2.yaml", "old"),
                ("profiles/providers/2/proxies/a", "old"),
            ],
        ),
        (
            "scripts.update",
            json!({"id": 7, "set": {"label": "Named"}, "file": STAGED}),
            vec!["scripts/7.js"],
            vec![("scripts/7.js", "new")],
        ),
        (
            "scripts.delete",
            json!({"id": 7}),
            vec!["scripts/7.js", "scripts/8.js"],
            vec![("scripts/8.js", "old")],
        ),
        (
            "rule_sets.update",
            json!({"id": 61, "set": {"url": "https://a.example"}}),
            vec![&old, &compiled],
            vec![],
        ),
        (
            "rule_sets.delete",
            json!({"id": 61}),
            vec![&old, &compiled],
            vec![],
        ),
        (
            "modules.update",
            json!({"id": 72, "unset": ["resources/a~1b.bin"], "file": STAGED}),
            vec!["mitm/modules/72.txt", "mitm/resources/given.bin"],
            vec![("mitm/modules/72.txt", "new")],
        ),
        (
            "modules.delete",
            json!({"id": 72}),
            vec![
                "mitm/modules/72.txt",
                "mitm/resources/given.bin",
                "mitm/resources/fetched.js",
            ],
            vec![("mitm/resources/fetched.js", "old")],
        ),
    ] {
        for step in 0.. {
            let mut app = App::with_files(&before);
            let (rows, files) = (app.contents(), app.files());
            let seen = break_off(&mut app.state.database.conn, 4, step);
            let done = app.call(method, &params);
            let conn = &mut app.state.database.conn;
            conn.progress_handler(0, None::<fn() -> bool>).unwrap();
            if seen.load(Ordering::Relaxed) <= step {
                done.unwrap_or_else(|error| panic!("{method}: {error}"));
                assert!(step > 0, "{method}");
                assert_ne!(app.contents(), rows, "{method}");
                assert_eq!(app.files(), holding(&after), "{method}");
                break;
            }
            assert!(done.is_err(), "{method} at {step}");
            assert_eq!(app.contents(), rows, "{method} at {step}");
            assert_eq!(app.files(), files, "{method} at {step}");
        }
    }
}

fn refuses(app: &mut App, file: &str) {
    let (rows, files) = (app.contents(), app.files());
    let edit = json!({"id": 7, "set": {"label": "Named"}, "file": file});
    assert!(app.call("scripts.update", &edit).is_err(), "{file}");
    assert_eq!(app.contents(), rows, "{file}");
    assert_eq!(app.files(), files, "{file}");
}

#[test]
fn a_file_that_cannot_be_placed_leaves_the_row() {
    refuses(&mut App::with_files(&["scripts/7.js/taken"]), STAGED);
    refuses(&mut App::with_files(&["scripts/7.js"]), "temp/missing");
}

#[test]
fn only_a_file_in_temp_is_placed() {
    let outside = tempfile::tempdir().unwrap();
    let secret = outside.path().join("secret");
    fs::write(&secret, "secret").unwrap();
    let mut app = App::with_files(&["scripts/7.js", "mitm/ca.key"]);
    let beside = outside.path().file_name().unwrap().to_str().unwrap();
    for file in [
        secret.to_str().unwrap(),
        &format!("../{beside}/secret"),
        &format!("temp/../../{beside}/secret"),
        "mitm/ca.key",
        "temp/../mitm/ca.key",
        "temp//given",
        "temp",
    ] {
        refuses(&mut app, file);
    }
    let edit = json!({"id": 7, "file": STAGED});
    assert_eq!(app.done("scripts.update", edit), json!(true));
}

#[test]
fn an_edit_of_a_row_that_changed_is_dropped() {
    let left = rule_set_entry(61, "x");
    let mut app = App::with_files(&["scripts/7.js", &left]);
    let rows = app.contents();
    let files = app.files();
    for (method, id, column, seen) in [
        ("scripts.update", 7, "url", json!("x")),
        ("scripts.update", 99, "url", json!("x")),
        ("profiles.update", 1, "url", json!("x")),
        ("modules.update", 71, "url", json!("x")),
        ("rule_sets.update", 61, "url", json!("x")),
        ("icon_sets.update", 81, "last_update_time", json!(5)),
    ] {
        let edit = json!({"id": id, "expect": {column: seen}, "set": {"url": "y"}, "file": STAGED});
        assert_eq!(app.done(method, edit), json!(false), "{method} {id}");
    }
    assert_eq!(app.contents(), rows);
    assert_eq!(app.files(), files);
}

#[test]
fn a_module_that_comes_to_ask_for_consent_is_turned_off() {
    let asks = json!({"scripts": 1, "asks_consent": false});
    let mut app = App::with_files(&[]);
    app.done("modules.update", json!({"id": 72, "read": asks}));
    let module = app.module(72);
    assert_eq!(
        (&module["enabled"], &module["accepted"]),
        (&json!(0), &Json::Null)
    );

    let agreed = json!({"id": 72, "set": {"enabled": true, "accepted": true}});
    app.done("modules.update", agreed);
    app.done(
        "modules.update",
        json!({"id": 72, "read": {"scripts": 5, "asks_consent": true}}),
    );
    let module = app.module(72);
    assert_eq!(
        (&module["enabled"], &module["scripts"]),
        (&json!(1), &json!(5))
    );

    let row = json!({
        "id": 74, "name": "New", "description": "", "arguments": {}, "resources": {},
        "last_update_time": 5,
    });
    app.done("modules.create", json!({"row": row, "read": asks}));
    let module = app.module(74);
    assert_eq!(
        (&module["enabled"], &module["accepted"]),
        (&json!(0), &Json::Null)
    );
}

#[test]
fn what_was_agreed_to_at_one_url_does_not_hold_at_another() {
    let mut app = App::with_files(&[]);
    let agreed = json!({"id": 71, "set": {"enabled": true, "accepted": true}});
    app.done("modules.update", agreed);
    let before = app.contents();
    let moved = json!({"id": 71, "set": {"url": "https://b.example", "accepted": true}});
    let refused = app.call("modules.update", &moved).unwrap_err();
    assert!(refused.message.contains("another url"), "{refused}");
    assert_eq!(app.contents(), before);

    let quiet = json!({"scripts": 0, "asks_consent": false});
    let mut read = moved;
    read["read"] = quiet;
    app.done("modules.update", read);
    let module = app.module(71);
    assert_eq!(
        (&module["enabled"], &module["accepted"]),
        (&json!(1), &Json::Null)
    );
}

#[test]
fn a_new_module_goes_to_the_end_it_is_asked_for_after_others_were_deleted() {
    let mut app = App::with_files(&[]);
    let mut create = |id: i64, first: bool| {
        let row = json!({
            "id": id, "name": "New", "description": "", "arguments": {}, "resources": {},
            "last_update_time": 5,
        });
        let quiet = json!({"scripts": 0, "asks_consent": false});
        app.done(
            "modules.create",
            json!({"row": row, "read": quiet, "first": first}),
        );
        if id == 74 {
            app.done("modules.delete", json!({"id": 71}));
            app.done("modules.delete", json!({"id": 72}));
        }
    };
    create(74, false);
    create(73, false);
    create(75, true);
    let orders = [75, 74, 73].map(|id| app.module(id)["order"].clone());
    assert_eq!(orders, [json!(0), json!(1), json!(2)]);
}

#[test]
fn a_module_keeps_an_attachment_another_one_uses() {
    let given = "mitm/resources/given.bin";
    let mut app = App::with_files(&[given]);
    let row = json!({
        "id": 74, "name": "New", "description": "", "arguments": {},
        "resources": {"mine": "given.bin"}, "last_update_time": 5,
    });
    let quiet = json!({"scripts": 0, "asks_consent": false});
    app.done("modules.create", json!({"row": row, "read": quiet}));
    app.done("modules.delete", json!({"id": 72}));
    assert_eq!(app.files(), holding(&[(given, "old")]));

    let attach = |name: &str| json!({"id": 74, "key": "a/b~", "name": name, "file": STAGED});
    assert!(app.call("modules.attach", &attach("../74.txt")).is_err());
    assert_eq!(app.done("modules.attach", attach("next.bin")), json!(true));
    let next = "mitm/resources/next.bin";
    assert_eq!(app.files(), holding(&[(given, "old"), (next, "new")]));
    assert_eq!(app.module(74)["resources"]["a/b~"], "next.bin");
    app.done(
        "modules.update",
        json!({"id": 74, "unset": ["resources/mine"]}),
    );
    assert_eq!(app.files(), holding(&[(next, "new")]));
}

/// Stops where a kill would: neither settled nor put back.
fn replace_and_stop(home: &std::path::Path, text: &str) {
    fs::create_dir_all(home.join("temp")).unwrap();
    fs::write(home.join(STAGED), text).unwrap();
    let mut changes = Changes::new(home);
    changes.place(STAGED, "scripts/7.js").unwrap();
    std::mem::forget(changes);
}

#[test]
fn an_original_nobody_took_back_is_never_lost() {
    let App { home, state, .. } = App::with_files(&["scripts/7.js"]);
    drop(state);
    replace_and_stop(home.path(), "second");
    replace_and_stop(home.path(), "third");
    clear_temp(home.path()).unwrap();
    let mut state = State::open(&at(home.path()), Arc::default()).unwrap();
    let kept = [
        ("scripts/7.js", "third"),
        ("temp/replaced/scripts/7.js", "old"),
        ("temp/replaced/scripts/7.js.1", "second"),
    ];
    let kept = kept.map(|(name, text)| (name.to_owned(), text.to_owned()));
    assert_eq!(tree(home.path()), BTreeMap::from(kept.clone()));

    fs::write(home.path().join(STAGED), "third").unwrap();
    let placed = state.write(|_, files| files.place(STAGED, "scripts/7.js"));
    placed.unwrap();
    fs::remove_file(home.path().join(STAGED)).unwrap();
    assert_eq!(tree(home.path()), BTreeMap::from(kept));
}

#[cfg(unix)]
#[test]
fn a_directory_others_could_enter_becomes_private() {
    use std::os::unix::fs::PermissionsExt;

    let home = tempfile::tempdir().unwrap();
    let mode = || fs::metadata(home.path()).unwrap().permissions().mode() & 0o777;
    fs::set_permissions(home.path(), fs::Permissions::from_mode(0o755)).unwrap();
    keep_private(home.path()).unwrap();
    assert_eq!(mode(), 0o700);
    assert!(keep_private(&home.path().join("none")).is_err());
}

#[cfg(unix)]
#[test]
fn a_file_that_cannot_be_put_back_leaves_its_original() {
    use crate::Error;
    use std::os::unix::fs::PermissionsExt;

    let app = App::with_files(&["scripts/7.js", "scripts/8.js"]);
    let scripts = app.home.path().join("scripts");
    let may_write = |mode| fs::set_permissions(&scripts, fs::Permissions::from_mode(mode)).unwrap();
    let mut changes = Changes::new(app.home.path());
    changes.place(STAGED, "scripts/7.js").unwrap();
    changes.place(STAGED, "profiles/1.yaml").unwrap();
    may_write(0o555);
    let error = changes.put_back(Error::InvalidBackup);
    may_write(0o755);
    let Error::NotPutBack { files, .. } = error else {
        panic!("{error}");
    };
    let [(file, Some(original))] = &files[..] else {
        panic!("{files:?}");
    };
    assert_eq!(file, &scripts.join("7.js"));
    assert_eq!(fs::read_to_string(original).unwrap(), "old");
    assert!(!app.files().contains_key("profiles/1.yaml"));
}

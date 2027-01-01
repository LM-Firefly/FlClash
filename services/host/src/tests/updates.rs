use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::pin::pin;
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex, Once};
use std::thread;
use std::time::SystemTime;

use concord_proto::{ApiError, ErrorData};
use futures_util::{poll, FutureExt};
use serde_json::value::to_raw_value;
use serde_json::{json, Map, Value as Json};
use tokio::runtime::Builder;

use super::commands::fill;
use super::fetch::{profile, App, FakeCore};
use super::net::{net_through, page, serve};
use super::{deep, describe, open};
use crate::engine::tests::handed::Hold;
use crate::fetch::{Change, AT_ONCE};
use crate::files::{module_entry, resolve, rule_set_entry, script_entry};
use crate::methods::{self, Method};
use crate::modules::{recheck, Read};
use crate::net::Net;
use crate::recipe::{HostFacts, Setup};
use crate::restore::{self, Restore, Source};
use crate::schema::{self, CLASH_PROVIDERS, ICON_SETS, MITM_MODULES, PROFILES};
use crate::settings::Settings;
use crate::state::State;
use crate::updates::downloads::Mark;
use crate::updates::{seconds, After, Due, Item, New, Now, Router, Updates};
use crate::worker::Worker;

mod saved;

const PLAIN: &str = "plain";
const ICON: &str = "icon";
const ENCRYPTED: &str = "-----BEGIN AGE ENCRYPTED FILE-----";
const NAMELESS: &str = "name%20less.sgmodule";
const ASKS: &str = "asks";
const SCRIPTS: &str = "scripts";
const UNREADABLE: &str = "unreadable";
const EMPTY: &str = "empty";
const OUTSIDE: &str = "outside";
const UNREAD: &str = "unread";

/// What the last part of a URL stands for.
fn content(of: &str) -> String {
    const RULE: &str = "[Rule]\nDOMAIN,a.example,DIRECT\n";
    match of {
        PLAIN => format!("#!name=Its own\n{RULE}"),
        ICON => format!("#!name=Its own\n#!icon=https://a.example/icon.png\n{RULE}"),
        NAMELESS => RULE.to_owned(),
        ASKS => "#!name=Its own\n[General]\ntun-included-routes = 10.0.0.0/8\n".to_owned(),
        SCRIPTS => {
            let script = |name| {
                format!(
                    "{name} = type=http-request,pattern=^http,script-path=https://m.example/a.js\n"
                )
            };
            format!("#!name=Its own\n[Script]\n{}{}", script("a"), script("b"))
        }
        set if set.starts_with("icons") => gallery("Theirs", &[set]).to_string(),
        config if config.starts_with("config") => format!("proxies: []\n# {config}\n"),
        text => text.replace("%20", " "),
    }
}

fn gallery(name: &str, icons: &[&str]) -> Json {
    let icon = |of: &&str| json!({"name": of, "url": format!("https://icons.example/{of}")});
    json!({"name": name, "icons": icons.iter().map(icon).collect::<Vec<_>>()})
}

/// What the Core answers of a module that is downloaded.
pub(crate) fn view(text: &str) -> Result<Json, ApiError> {
    let is = |name| text == content(name);
    if is(UNREADABLE) {
        return Err(ApiError::rejected_because("module", "refused"));
    }
    let scripts = if is(SCRIPTS) { vec![1, 2] } else { vec![] };
    let mut meta = match is(NAMELESS) {
        true => json!({}),
        false => json!({"name": "Its own"}),
    };
    if is(ICON) {
        meta["icon"] = "https://a.example/icon.png".into();
    }
    let routes = if is(EMPTY) || is(OUTSIDE) || is(UNREAD) {
        vec![]
    } else {
        vec!["10.0.0.0/8"]
    };
    let ignored = if is(OUTSIDE) {
        json!([{"line": 1, "text": text, "reason": "section"}])
    } else if is(UNREAD) {
        json!([{"line": 1, "text": "[Other]", "reason": "section", "detail": "Other"}])
    } else {
        json!([])
    };
    Ok(json!({
        "format": "surge", "meta": meta, "arguments": [], "resources": [],
        "declaredScripts": scripts, "asksConsent": is(ASKS), "issues": {}, "views": {},
        "rules": [], "ruleSets": [], "network": {"routeAddress": routes}, "ignored": ignored,
    }))
}

fn module(id: usize, enabled: u8, accepted: Option<u8>) -> Json {
    json!({
        "id": id, "name": id.to_string(), "enabled": enabled, "accepted": accepted,
        "scripts": 0, "asks_consent": 0, "last_update_time": 1, "arguments": {}, "resources": {},
    })
}

fn place(root: &Path, id: usize, text: &str) {
    let path = resolve(root, &module_entry(id as i64));
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, content(text)).unwrap();
}

/// A module is its text if it has a file, `enabled` and `accepted`.
async fn restored(modules: &[(Option<&str>, u8, Option<u8>)]) -> Arc<App> {
    let app = Arc::new(App::new(&json!({})));
    let staging = app.home.path().join("temp/staging");
    let mut rows = vec![];
    for (id, (text, enabled, accepted)) in (1..).zip(modules) {
        rows.push(module(id, *enabled, *accepted));
        if let Some(text) = text {
            place(&staging, id, text);
        }
    }
    fill(&staging, &json!({"mitm_modules": rows}));
    describe(&staging);
    let restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        settings: None,
    };
    let updates = Updates::new(Site::of(&app, None));
    let stored = app.state.change(|state| restore::run(state, restore));
    stored.await.unwrap();
    updates.restored().await.unwrap();
    app
}

async fn consents(app: &App) -> Json {
    let rows = app.rows(&MITM_MODULES).await;
    let rows = rows.as_array().unwrap().iter();
    let columns = ["enabled", "accepted", "scripts", "asks_consent"];
    rows.map(|row| Json::from(columns.map(|column| row[column].clone()).to_vec()))
        .collect()
}

#[tokio::test]
async fn a_restored_module_that_asks_is_off_until_the_user_agrees() {
    let modules = [
        (Some(PLAIN), 1, None),
        (Some(ASKS), 1, None),
        (Some(ASKS), 1, Some(0)),
        (Some(SCRIPTS), 1, None),
        (Some(SCRIPTS), 1, Some(1)),
        (Some(ASKS), 0, Some(0)),
        (None, 1, None),
    ];
    let app = restored(&modules).await;
    let expected = json!([
        [1, null, 0, 0],
        [0, null, 0, 1],
        [0, null, 0, 1],
        [0, null, 2, 0],
        [1, 1, 2, 0],
        [0, 0, 0, 1],
        [1, null, 0, 1],
    ]);
    assert_eq!(consents(&app).await, expected);
}

async fn icons(app: &App) -> Json {
    let rows = app.rows(&MITM_MODULES).await;
    let rows = rows.as_array().unwrap().iter();
    rows.map(|row| row["icon"].clone()).collect()
}

#[tokio::test]
async fn a_module_kept_without_an_icon_gets_the_one_its_text_names() {
    let text = |icon| format!("#!name=Its own\n#!icon={icon}\n[Rule]\nDOMAIN,a.example,DIRECT\n");
    let modules = [
        (Some(PLAIN), 1, None),
        (None, 1, None),
        (Some(ASKS), 1, Some(1)),
    ];
    let app = restored(&modules).await;
    assert_eq!(icons(&app).await, json!(["", null, ""]));
    let before = consents(&app).await;

    run(
        app.home.path(),
        "UPDATE mitm_modules SET icon = NULL WHERE id < 3",
    );
    let file = |id| resolve(app.home.path(), &module_entry(id));
    fs::write(file(1), text("https://a.example/icon.png")).unwrap();
    fs::write(file(3), text("https://a.example/other.png")).unwrap();
    let updates = Updates::new(Site::of(&app, None));
    updates.read_icons().await.unwrap();
    assert_eq!(
        icons(&app).await,
        json!(["https://a.example/icon.png", null, ""])
    );
    assert_eq!(consents(&app).await, before);
}

#[tokio::test]
async fn an_update_takes_the_icon_with_the_text() {
    let (app, site, _) = seeded(|_, _| ());
    let updates = Updates::new(site);
    moved(&updates, Item::Module(1), ICON).await.unwrap();
    assert_eq!(icons(&app).await, json!(["https://a.example/icon.png"]));
    moved(&updates, Item::Module(1), PLAIN).await.unwrap();
    assert_eq!(icons(&app).await, json!([""]));
}

#[tokio::test]
async fn a_deep_module_is_checked_on_a_stack_that_holds_it() {
    let app = restored(&[(Some(PLAIN), 1, None)]).await;
    let file = resolve(app.home.path(), &module_entry(1));
    fs::write(file, format!("{}http: {{}}\n", deep(1, 240))).unwrap();
    let updates = Updates::new(Site::of(&app, None));
    updates.restored().await.unwrap();
    assert_eq!(consents(&app).await, json!([[1, null, 0, 0]]));
}

#[tokio::test]
async fn a_module_that_could_not_be_read_stays_out_of_the_recipe() {
    for (text, agreed, runs) in [
        (UNREADABLE, None, false),
        (UNREADABLE, Some(1), false),
        (ASKS, None, false),
        (ASKS, Some(1), true),
        (PLAIN, None, true),
    ] {
        let app = restored(&[(Some(text), 1, agreed)]).await;
        run(app.home.path(), "UPDATE mitm_modules SET enabled = 1");
        if text == UNREADABLE {
            let file = resolve(app.home.path(), &module_entry(1));
            fs::remove_file(&file).unwrap();
            fs::create_dir(file).unwrap();
        }

        let settings = Settings::read(&json!({"patchClashConfig": {"mitm": {"enable": true}}}));
        let read = |state: &mut State| Ok(Setup::read(&state.database.conn, settings, None)?);
        let setup = app.state.run(read).await.unwrap();
        let source = setup.source(&app.host, None).unwrap();
        let recipe = setup.recipe(&app.host, false, source);
        let compose = recipe.compose(&[]);
        let mut patch = compose["patch"].as_array().unwrap().iter();
        let mitm = patch.find(|change| change["path"] == "/mitm").unwrap();
        let module = &mitm["value"]["modules"][0];
        assert_eq!(module["name"], "1");
        assert_eq!(module["enabled"] != false, runs, "{text} {agreed:?}");
        assert_eq!(module["text"] == content(text), runs, "{text} {agreed:?}");
    }
}

/// Changes the module between its being read and what was found being kept.
async fn rechecked(app: &App, change: impl FnOnce(&Path)) {
    let row = app.rows(&MITM_MODULES).await[0].clone();
    let home = app.home.path().to_path_buf();
    change(&home);
    let recheck = app.state.change(move |state| {
        state.write(|tx, _| {
            let read = (Read::of(&[], true), String::new());
            recheck(tx, &home, &row, Some(&content(ASKS)), Some(&read))
        })
    });
    recheck.await.unwrap();
}

#[tokio::test]
async fn a_module_changed_while_it_was_read_is_left_to_what_changed_it() {
    type Change = fn(&Path);
    let changes: [(Change, bool); 6] = [
        (|_| {}, false),
        (|home| place(home, 1, PLAIN), true),
        (
            |home| run(home, "UPDATE mitm_modules SET url = 'https://a.example'"),
            true,
        ),
        (
            |home| run(home, "UPDATE mitm_modules SET arguments = '{\"a\":\"b\"}'"),
            true,
        ),
        // Neither says what a module asks for.
        (
            |home| run(home, "UPDATE mitm_modules SET resources = '{\"a\":\"b\"}'"),
            false,
        ),
        (
            |home| run(home, "UPDATE mitm_modules SET enabled = 1"),
            false,
        ),
    ];
    for (index, (change, is_left)) in changes.into_iter().enumerate() {
        let app = restored(&[(Some(ASKS), 1, None)]).await;
        let enabled = u8::from(index != 5);
        let sql = format!("UPDATE mitm_modules SET asks_consent = 0, enabled = {enabled}");
        run(app.home.path(), &sql);
        rechecked(&app, change).await;
        let expected = if is_left {
            json!([[1, null, 0, 0]])
        } else {
            json!([[0, null, 0, 1]])
        };
        assert_eq!(consents(&app).await, expected, "{index}");
    }

    let app = restored(&[(Some(ASKS), 1, None)]).await;
    rechecked(&app, |home| run(home, "DELETE FROM mitm_modules")).await;
    assert_eq!(consents(&app).await, json!([]));
}

fn run(home: &Path, sql: &str) {
    open(home).execute_batch(sql).unwrap();
}

pub(crate) struct Site {
    app: Arc<App>,
    pub core: Arc<Mutex<Option<FakeCore>>>,
    net: Net,
    settings: Json,
    tunnel_up: bool,
}

impl Site {
    /// The Core is also asked for each page, as `web.get`.
    pub fn of(app: &Arc<App>, core: Option<FakeCore>) -> Self {
        let core = Arc::new(Mutex::new(core));
        let web = core.clone();
        let port = serve(move |url, _| {
            let core: FakeCore = web.lock().unwrap().clone()?;
            let body = core.answer("web.get", &json!({"url": url})).ok()?;
            let body: Vec<u8> = body.as_str()?.chars().map(|of| of as u8).collect();
            Some(page(&[], &body))
        });
        Site {
            app: app.clone(),
            core,
            net: net_through(port),
            settings: json!({
                "currentProfileId": 1, "patchClashConfig": {"mitm": {"enable": true}},
            }),
            tunnel_up: false,
        }
    }
}

impl Now for Site {
    type Core = FakeCore;

    fn state(&self) -> &Worker<State> {
        &self.app.state
    }

    fn host(&self) -> &HostFacts {
        &self.app.host
    }

    fn net(&self) -> &Net {
        &self.net
    }

    fn settings(&self) -> Result<Settings, ApiError> {
        if self.settings.is_null() {
            let shown = self.app.shown.borrow();
            let shown = shown.as_ref().map(|(settings, _)| settings.clone());
            return shown.ok_or_else(|| ApiError::unavailable("host", "it is closed"));
        }
        Ok(Settings::read(&self.settings))
    }

    fn core(&self) -> Option<FakeCore> {
        self.core.lock().unwrap().clone()
    }

    fn router(&self) -> Option<Router<FakeCore>> {
        let core = self.core()?;
        Some(Router {
            core,
            is_followed: false,
        })
    }

    fn is_tunnel_up(&self) -> bool {
        self.tunnel_up
    }
}

type Asked = Arc<Mutex<Vec<String>>>;

/// Serves the last part of a URL as what is there, and keeps what it was asked.
/// `meanwhile` runs when a download has its body.
fn serving(meanwhile: impl Fn(&str) + Send + Sync + 'static) -> (FakeCore, Asked) {
    let asked = Asked::default();
    let kept = asked.clone();
    let core = FakeCore::answering(move |method, params| {
        let url = params["url"].as_str().unwrap_or_default();
        let body = url.rsplit('/').next().unwrap();
        let answer = match method {
            "mitm.readModule" => return view(params["text"].as_str().unwrap()),
            "geo.update" => {
                let kind = params["type"].as_str().unwrap();
                kept.lock().unwrap().push(kind.to_owned());
                return Ok(json!({}));
            }
            "web.get" => content(body).into(),
            "ruleSet.inspect" => return Ok(json!({"behavior": "domain", "format": "mrs"})),
            _ => panic!("{method}"),
        };
        kept.lock().unwrap().push(body.to_owned());
        meanwhile(body);
        if body == "refused" {
            return Err(ApiError::internal("no connection"));
        }
        Ok(answer)
    });
    (core, asked)
}

fn url(body: &str) -> String {
    format!("http://files.example/{body}")
}

/// Profile 1 is custom and takes nodes from 2 and rules from set 1; 4 runs script 1.
fn everything() -> Json {
    let mut profiles = vec![];
    for (id, label) in [(1, "Mine"), (2, "Used"), (3, "Unused"), (4, "Scripted")] {
        let mut profile = profile(&url(&format!("config{id}")));
        profile["id"] = id.into();
        profile["label"] = label.into();
        profile["order"] = id.into();
        profiles.push(profile);
    }
    profiles[0]["type"] = "custom".into();
    profiles[0]["url"] = "".into();
    profiles[3]["script_id"] = 1.into();
    let mut module = module(1, 1, None);
    module["url"] = url(PLAIN).into();
    json!({
        "scripts": [
            {"id": 1, "label": "a", "url": url("script1"), "last_update_time": 1},
            {"id": 2, "label": "b", "url": url("script2"), "last_update_time": 1},
        ],
        "profiles": profiles,
        "proxy_groups": [{
            "id": 1, "profile_id": 1, "name": "G", "type": "select", "use": ["Used"],
            "definition": {},
        }],
        "rules": [{
            "id": 1, "profile_id": 1, "rule_action": "RULE_SET", "rule_provider": "ads",
            "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
        }],
        "clash_providers": [
            {"id": 1, "kind": "rule", "label": "ads", "url": url("rules1"),
             "behavior": "classical", "format": "yaml"},
            {"id": 2, "kind": "rule", "label": "other", "url": url("rules2"),
             "behavior": "classical", "format": "yaml"},
        ],
        "icon_sets": [
            {"id": 1, "name": "Icons", "url": url("icons1"), "icons": "[]", "last_update_time": 1},
        ],
        "mitm_modules": [module],
    })
}

fn file_of(app: &App, item: Item) -> PathBuf {
    let entry = match item {
        Item::Profile(id) => format!("profiles/{id}.yaml"),
        Item::Script(id) => script_entry(id),
        Item::RuleSet(id) => rule_set_entry(id, &url(&format!("rules{id}"))),
        Item::Module(id) => module_entry(id),
        Item::IconSet(_) | Item::Geo(_) => panic!("{item:?} has no file"),
    };
    resolve(app.home.path(), &entry)
}

fn held(app: &App, item: Item) -> Option<String> {
    fs::read_to_string(file_of(app, item)).ok()
}

/// `meanwhile` runs when a download has its body, before the host reads it.
fn seeded(meanwhile: impl Fn(&App, &str) + Send + Sync + 'static) -> (Arc<App>, Site, Asked) {
    let app = Arc::new(App::new(&everything()));
    let seen = app.clone();
    let (core, asked) = serving(move |body| meanwhile(&seen, body));
    let site = Site::of(&app, Some(core));
    (app, site, asked)
}

/// Queued at once, so what a download does later comes after it.
fn command(app: &App, method: &'static str, params: Json) {
    let Some(Method::Command(run)) = methods::find(method) else {
        panic!("{method} is no command");
    };
    let params = to_raw_value(&params).unwrap();
    let ran = move |state: &mut State| state.run(|state| run(state, Some(&params)));
    drop(app.state.run(ran));
}

fn stage(app: &App) {
    let staging = app.home.path().join("temp/staging");
    fs::create_dir_all(&staging).unwrap();
    fill(&staging, &everything());
    describe(&staging);
}

fn restoring(app: &App) {
    stage(app);
    drop(app.state.change(|state| {
        let restore = Restore {
            from: "temp/staging".into(),
            source: Source::Archive { all: true },
            settings: None,
        };
        restore::run(state, restore)
    }));
}

fn updating(app: &App) -> Json {
    topic(app, "updating")
}

fn topic(app: &App, name: &str) -> Json {
    let shown: Json = serde_json::from_slice(&app.topics.watch().0).unwrap();
    shown["topics"][name].clone()
}

#[tokio::test]
async fn an_update_lands_and_says_what_is_left_to_do() {
    let forced = |force| After::Apply { force };
    for (item, current, mitm, after) in [
        (Item::Profile(2), 2, true, forced(false)),
        (Item::Profile(2), 1, true, forced(true)),
        (Item::Profile(3), 1, true, After::Nothing),
        (Item::Script(1), 4, true, forced(false)),
        (Item::Script(2), 4, true, After::Nothing),
        (Item::RuleSet(1), 1, true, After::Reload("ads".into())),
        (Item::RuleSet(1), 2, true, After::Nothing),
        (Item::RuleSet(2), 1, true, After::Nothing),
        (Item::Module(1), 1, true, After::Refetch(1)),
        (Item::Module(1), 1, false, After::Nothing),
    ] {
        let (app, mut site, asked) = seeded(|_, _| ());
        site.settings["currentProfileId"] = current.into();
        site.settings["patchClashConfig"]["mitm"]["enable"] = mitm.into();
        let file = file_of(&app, item);
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, "old").unwrap();
        let updates = Updates::new(site);
        assert_eq!(updates.update(item).await.unwrap(), after, "{item:?}");
        let asked = asked.lock().unwrap().first().map(|asked| content(asked));
        assert!(asked.is_some() && held(&app, item) == asked, "{item:?}");
        assert_eq!(left_in(&app, "temp"), 0);
    }
    for item in [Item::Profile(1), Item::Script(9), Item::RuleSet(9)] {
        let (_, site, asked) = seeded(|_, _| ());
        let updated = Updates::new(site).update(item).await;
        assert!(is_superseded(&updated), "{item:?}");
        assert!(asked.lock().unwrap().is_empty(), "{item:?}");
    }
}

#[tokio::test]
async fn an_update_keeps_what_its_row_says_of_it() {
    let (app, site, _) = seeded(|_, _| ());
    let arguments = r#"{ "b": "1", "a": "2" }"#;
    let resources = r#"{"own.js": "given.js"}"#;
    let sql =
        format!("UPDATE mitm_modules SET arguments = '{arguments}', resources = '{resources}'");
    run(app.home.path(), &sql);
    let updates = Updates::new(site);
    for item in [
        Item::Profile(2),
        Item::Script(1),
        Item::RuleSet(1),
        Item::Module(1),
    ] {
        updates.update(item).await.unwrap();
    }
    assert!(app.rows(&PROFILES).await[1]["last_update_date"].as_i64() > Some(1_700_000_000));
    assert_eq!(app.rows(&PROFILES).await[1]["label"], "Used");
    assert!(app.rows(&schema::SCRIPTS).await[0]["last_update_time"].as_i64() > Some(1_700_000_000));
    let set = &app.rows(&CLASH_PROVIDERS).await[0];
    assert_eq!(
        (&set["behavior"], &set["format"]),
        (&json!("domain"), &json!("mrs"))
    );
    let module = &app.rows(&MITM_MODULES).await[0];
    assert_eq!(
        (&module["name"], &module["enabled"]),
        (&json!("Its own"), &json!(1))
    );
    assert_eq!(module["resources"], json!({}), "the Core has its files");
    assert!(module["last_update_time"].as_i64() > Some(1_700_000_000));
}

fn is_superseded(result: &Result<After, ApiError>) -> bool {
    let conflict = result.as_ref().err().map(|error| &error.data);
    matches!(conflict, Some(ErrorData::Conflict { state: Some(state) }) if state == "superseded")
}

fn left_in(app: &App, directory: &str) -> usize {
    let directory = app.home.path().join(directory);
    let entries = fs::read_dir(directory).into_iter().flatten();
    let files = entries.filter(|entry| entry.as_ref().unwrap().path().is_file());
    files.count()
}

#[tokio::test]
async fn what_replaces_a_file_ends_its_download() {
    type Meanwhile = fn(&App);
    fn save(app: &App, method: &'static str) {
        fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
        command(app, method, json!({"id": 1, "file": "temp/mine"}));
    }
    let (profile, script, set, module) = (
        Item::Profile(2),
        Item::Script(1),
        Item::RuleSet(1),
        Item::Module(1),
    );
    let mine = Some("mine");
    let cases: [(Item, Meanwhile, Option<&str>); 13] = [
        (
            profile,
            |app| {
                fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
                command(
                    app,
                    "profiles.update",
                    json!({"id": 2, "file": "temp/mine"}),
                );
            },
            mine,
        ),
        (script, |app| save(app, "scripts.update"), mine),
        (module, |app| save(app, "modules.update"), mine),
        (
            profile,
            |app| command(app, "profiles.delete", json!({"id": 2})),
            None,
        ),
        (
            script,
            |app| command(app, "scripts.delete", json!({"id": 1})),
            None,
        ),
        (
            set,
            |app| command(app, "rule_sets.delete", json!({"id": 1})),
            None,
        ),
        (
            module,
            |app| command(app, "modules.delete", json!({"id": 1})),
            None,
        ),
        (
            set,
            |app| {
                let set = json!({"url": "https://other.example"});
                command(app, "rule_sets.update", json!({"id": 1, "set": set}));
            },
            None,
        ),
        (
            module,
            |app| {
                let set = json!({"arguments": {"a": "b"}});
                command(app, "modules.update", json!({"id": 1, "set": set}));
            },
            None,
        ),
        // What follows changes nothing the download is for, and so ends nothing.
        (
            profile,
            |app| {
                let set = json!({"label": "Used by me"});
                command(app, "profiles.update", json!({"id": 2, "set": set}));
            },
            Some("config2"),
        ),
        (
            script,
            |app| command(app, "scripts.delete", json!({"id": 2})),
            Some("script1"),
        ),
        (profile, |app| save(app, "scripts.update"), Some("config2")),
        (
            script,
            |app| {
                let missing = json!({"id": 1, "file": "temp/missing"});
                command(app, "scripts.update", missing);
            },
            Some("script1"),
        ),
    ];
    for (index, (item, meanwhile, kept)) in cases.into_iter().enumerate() {
        let (app, site, _) = seeded(move |app, _| meanwhile(app));
        let updated = Updates::new(site).update(item).await;
        let has_ended = kept.is_none_or(|kept| kept == "mine");
        assert_eq!(is_superseded(&updated), has_ended, "{index}");
        assert_eq!(updated.is_ok(), !has_ended, "{index}");
        assert_eq!(held(&app, item), kept.map(content), "{index}");
        let _ = fs::remove_file(app.home.path().join("temp/mine"));
        assert_eq!(left_in(&app, "temp"), 0, "{index}");
        assert_eq!(left_in(&app, "providers/rules"), 0, "{index}");
    }
}

#[tokio::test]
async fn a_restore_and_a_close_end_every_download() {
    let items = [
        Item::Profile(2),
        Item::Script(1),
        Item::RuleSet(1),
        Item::Module(1),
    ];
    for item in items {
        let (app, site, _) = seeded(|app, _| restoring(app));
        let updated = Updates::new(site).update(item).await;
        assert!(is_superseded(&updated), "{item:?}");
        assert_eq!(held(&app, item), None, "{item:?}");
        assert_eq!(left_in(&app, "providers/rules"), 0);

        let (app, site, _) = seeded(|app, _| drop(app.state.close(|| Ok(()))));
        assert!(Updates::new(site).update(item).await.is_err());
        assert_eq!(held(&app, item), None, "{item:?}");
        assert_eq!(
            (left_in(&app, "temp"), left_in(&app, "providers/rules")),
            (0, 0)
        );
    }
}

#[tokio::test]
async fn clients_see_what_is_being_updated() {
    let seen = Arc::new(Mutex::new(vec![]));
    let kept = seen.clone();
    let (app, site, _) = seeded(move |app, _| kept.lock().unwrap().push(updating(app)));
    let updates = Updates::new(site);
    let mut expected = vec![];
    for (item, key) in [
        (Item::Profile(2), "profile_2"),
        (Item::Script(1), "script_1"),
        (Item::RuleSet(1), "rule_provider_1"),
        (Item::Module(1), "mitm_module_1"),
    ] {
        updates.update(item).await.unwrap();
        app.rows(&PROFILES).await;
        assert_eq!(updating(&app), json!([]));
        expected.push(json!([key]));
    }
    assert_eq!(*seen.lock().unwrap(), expected);
}

#[tokio::test]
async fn a_deleted_row_is_no_longer_being_updated() {
    let shown = Arc::new(Mutex::new(Json::Null));
    let kept = shown.clone();
    let (_, site, _) = seeded(move |app, _| {
        command(app, "profiles.delete", json!({"id": 2}));
        let (told, handled) = channel();
        drop(app.state.run(move |_| {
            told.send(()).unwrap();
            Ok(())
        }));
        handled.recv().unwrap();
        *kept.lock().unwrap() = updating(app);
    });
    let updated = Updates::new(site).update(Item::Profile(2)).await;
    assert!(is_superseded(&updated));
    assert_eq!(*shown.lock().unwrap(), json!([]));
}

#[tokio::test]
async fn a_text_that_is_no_module_changes_nothing() {
    for text in [EMPTY, OUTSIDE] {
        let mut rows = everything();
        rows["mitm_modules"][0]["url"] = url(text).into();
        let app = Arc::new(App::new(&rows));
        let (core, _) = serving(|_| ());
        let before = app.rows(&MITM_MODULES).await;
        let updates = Updates::new(Site::of(&app, Some(core)));
        let error = updates.update(Item::Module(1)).await.unwrap_err();
        assert_eq!(error.data.kind(), "invalid_params", "{error}");
        assert_eq!(app.rows(&MITM_MODULES).await, before);
        assert_eq!(held(&app, Item::Module(1)), None);
        assert_eq!(updating(&app), json!([]));
    }
}

#[tokio::test]
async fn a_module_of_sections_the_core_does_not_read_is_still_one() {
    let mut rows = everything();
    rows["mitm_modules"][0]["url"] = url(UNREAD).into();
    let app = Arc::new(App::new(&rows));
    let (core, _) = serving(|_| ());
    let updates = Updates::new(Site::of(&app, Some(core)));
    updates.update(Item::Module(1)).await.unwrap();
    assert!(held(&app, Item::Module(1)).is_some());
}

#[tokio::test]
async fn an_empty_rule_set_does_not_replace_the_one_there() {
    let app = Arc::new(App::new(&everything()));
    let home = app.home.path().to_path_buf();
    let body = Arc::new(Mutex::new("a.example"));
    let served = body.clone();
    let core = FakeCore::answering(move |method, params| {
        if method == "web.get" {
            return Ok((*served.lock().unwrap()).into());
        }
        let file = home.join("providers/rules");
        let text = fs::read_to_string(file.join(params["name"].as_str().unwrap())).unwrap();
        let is_empty = text.lines().all(|line| line.starts_with('#'));
        match is_empty && params["refuseEmpty"] == true {
            true => Err(ApiError::rejected_because("rule_set_empty", "empty")),
            false => Ok(json!({"behavior": "domain", "format": "text"})),
        }
    });
    let updates = Updates::new(Site::of(&app, Some(core)));
    updates.update(Item::RuleSet(1)).await.unwrap();
    let before = app.rows(&CLASH_PROVIDERS).await;
    for empty in ["", "# nothing\n"] {
        *body.lock().unwrap() = empty;
        let error = updates.update(Item::RuleSet(1)).await.unwrap_err();
        assert_eq!(error.data.kind(), "rejected", "{error}");
        assert_eq!(held(&app, Item::RuleSet(1)).unwrap(), "a.example");
        assert_eq!(app.rows(&CLASH_PROVIDERS).await, before);
    }
}

#[tokio::test]
async fn a_module_that_comes_to_ask_is_turned_off() {
    let mut rows = everything();
    rows["mitm_modules"][0]["url"] = url(SCRIPTS).into();
    let app = Arc::new(App::new(&rows));
    let (core, asked) = serving(|_| ());
    let updates = Updates::new(Site::of(&app, Some(core)));
    updates.check(Due::Modules, &|_, _| ()).await.unwrap();
    assert_eq!(consents(&app).await, json!([[0, null, 2, 0]]));
    assert_eq!(*asked.lock().unwrap(), [SCRIPTS]);
}

#[tokio::test]
async fn a_script_is_kept_as_text() {
    let app = Arc::new(App::new(&everything()));
    let core = FakeCore::answering(|_, _| Ok("\u{ef}\u{bb}\u{bf}a\u{ff}b".into()));
    let updates = Updates::new(Site::of(&app, Some(core)));
    updates.update(Item::Script(1)).await.unwrap();
    assert_eq!(held(&app, Item::Script(1)).unwrap(), "a\u{fffd}b");
}

type Reports = Mutex<Vec<(Item, Result<After, ApiError>)>>;

fn items(reports: &Reports) -> Vec<Item> {
    let reports = reports.lock().unwrap();
    reports.iter().map(|(item, _)| *item).collect()
}

#[tokio::test]
async fn a_check_downloads_what_is_due() {
    let now = seconds(SystemTime::now());
    let hour = 60 * 60;
    let all = |settings: Json| json!({"patchClashConfig": settings});
    let mitm = json!({"enable": true});
    let none: [&str; 0] = [];
    let ages = |rows: &mut Json, age: i64| {
        for script in rows["scripts"].as_array_mut().unwrap() {
            script["last_update_time"] = (now - age).into();
        }
        for table in ["icon_sets", "mitm_modules"] {
            rows[table][0]["last_update_time"] = (now - age).into();
        }
    };
    let fresh = |rows: &mut Json| ages(rows, 23 * hour);
    let old = |rows: &mut Json| ages(rows, 25 * hour);
    let rest = ["script1", "script2", "rules1", "rules2", "icons1", PLAIN];
    type Change<'a> = &'a dyn Fn(&mut Json);
    let cases: [(Change, Json, Due, Vec<&str>); 10] = [
        (&old, all(json!({"mitm": mitm})), Due::All, rest.to_vec()),
        (&old, all(json!({})), Due::All, rest[..5].to_vec()),
        (
            &old,
            all(json!({"mitm": mitm})),
            Due::Modules,
            rest[5..].to_vec(),
        ),
        (&old, all(json!({})), Due::Modules, none.to_vec()),
        // A set has no time but its file's; a module whose file is gone is fetched.
        (
            &fresh,
            all(json!({"mitm": mitm})),
            Due::All,
            vec!["rules1", "rules2", PLAIN],
        ),
        (
            &old,
            all(json!({"mitm": mitm, "geo-update-interval": 26})),
            Due::All,
            vec!["rules1", "rules2", PLAIN],
        ),
        (
            &old,
            all(json!({"mitm": mitm, "geo-auto-update": false})),
            Due::All,
            vec![PLAIN],
        ),
        (
            &|rows| {
                fresh(rows);
                for (index, last) in [Json::Null, (now - 2 * hour).into(), (now - hour / 2).into()]
                    .into_iter()
                    .enumerate()
                {
                    let profile = &mut rows["profiles"][index + 1];
                    profile["auto_update"] = 1.into();
                    profile["auto_update_duration_millis"] = (hour * 1000).into();
                    profile["last_update_date"] = last;
                }
            },
            all(json!({"geo-auto-update": false})),
            Due::All,
            vec!["config2", "config3"],
        ),
        (
            &|rows| {
                old(rows);
                rows["mitm_modules"][0]["enabled"] = 0.into();
            },
            all(json!({"mitm": mitm})),
            Due::Modules,
            vec![PLAIN],
        ),
        (
            &|rows| {
                old(rows);
                rows["mitm_modules"][0]["url"] = Json::Null;
                rows["scripts"][0]["url"] = Json::Null;
                rows["clash_providers"][0]["url"] = "".into();
                rows["icon_sets"][0]["url"] = "".into();
            },
            all(json!({"mitm": mitm})),
            Due::All,
            vec!["script2", "rules2"],
        ),
    ];
    for (index, (change, settings, due, expected)) in cases.into_iter().enumerate() {
        let mut rows = everything();
        change(&mut rows);
        let app = Arc::new(App::new(&rows));
        let (core, asked) = serving(|_| ());
        let mut site = Site::of(&app, Some(core));
        site.settings = settings;
        let updates = Updates::new(site);
        updates.check(due, &|_, _| ()).await.unwrap();
        assert_eq!(*asked.lock().unwrap(), expected, "{index}");
        asked.lock().unwrap().clear();
        updates.check(due, &|_, _| ()).await.unwrap();
        assert_eq!(*asked.lock().unwrap(), none, "{index} again");
    }
}

#[tokio::test]
async fn a_check_reads_each_row_when_its_turn_comes() {
    let (_, site, asked) = seeded(|app, body| {
        if body == "script1" {
            command(app, "scripts.delete", json!({"id": 2}));
            command(app, "rule_sets.delete", json!({"id": 1}));
        }
    });
    let reports = Reports::default();
    let updates = Updates::new(site);
    let report = |item, result| reports.lock().unwrap().push((item, result));
    let checks = tokio::join!(
        updates.check(Due::All, &report),
        updates.check(Due::All, &report)
    );
    assert!(checks.0.is_ok() && checks.1.is_ok());
    let expected = ["script1", "rules2", "icons1", PLAIN];
    assert_eq!(*asked.lock().unwrap(), expected);
    let expected = [
        Item::Script(1),
        Item::RuleSet(2),
        Item::IconSet(1),
        Item::Module(1),
    ];
    assert_eq!(items(&reports), expected);
}

/// More scripts and more subscriptions than are updated at once.
fn many() -> (Json, i64) {
    let mut rows = everything();
    let last = 3 + AT_ONCE as i64;
    for id in 3..=last {
        let script = json!({
            "id": id, "label": id.to_string(), "url": url(&format!("script{id}")),
            "last_update_time": 1,
        });
        rows["scripts"].as_array_mut().unwrap().push(script);
    }
    for id in 5..=last {
        let mut row = profile(&url(&format!("config{id}")));
        (row["id"], row["label"], row["order"]) = (id.into(), id.to_string().into(), id.into());
        rows["profiles"].as_array_mut().unwrap().push(row);
    }
    (rows, last)
}

#[tokio::test]
async fn what_is_saved_while_an_update_of_all_waits_is_kept() {
    for is_profile in [false, true] {
        let (rows, last) = many();
        let (of, body, method): (fn(i64) -> Item, _, _) = match is_profile {
            true => (Item::Profile, "config", "profiles.update"),
            false => (Item::Script, "script", "scripts.update"),
        };
        let app = Arc::new(App::new(&rows));
        let (seen, first) = (app.clone(), Once::new());
        let (core, asked) = serving(move |_| {
            first.call_once(|| {
                fs::write(seen.home.path().join("temp/mine"), "mine").unwrap();
                command(&seen, method, json!({"id": last, "file": "temp/mine"}));
            });
        });
        let updates = Updates::new(Site::of(&app, Some(core)));
        let under_way = Mark::start(&app.state, of(2)).await.unwrap();
        let reports = Reports::default();
        let report = |item, result| reports.lock().unwrap().push((item, result));
        match is_profile {
            true => updates.update_profiles(&report).await.unwrap(),
            false => updates.update_all(&report).await.unwrap(),
        }
        assert_eq!(held(&app, of(last)).as_deref(), Some("mine"));
        let asked = asked.lock().unwrap().clone();
        assert!(asked.contains(&format!("{body}{}", last - 1)), "{asked:?}");
        for left in [2, last] {
            assert!(!asked.contains(&format!("{body}{left}")), "{asked:?}");
            assert!(!items(&reports).contains(&of(left)), "{left}");
        }
        let download = under_way.download;
        let is_left = app
            .state
            .run(move |state| Ok(state.downloads.has(download)));
        assert!(is_left.await.unwrap(), "who began it goes on with it");
        drop(under_way);
        app.rows(&PROFILES).await;
        assert_eq!(updating(&app), json!([]));
    }
}

/// After each turn of the state that the update takes until it asks for something.
#[tokio::test]
async fn what_is_saved_as_an_update_of_all_starts_is_kept() {
    for (item, id, method, body) in [
        (Item::Profile(3), 3, "profiles.update", "config3"),
        (Item::Script(2), 2, "scripts.update", "script2"),
    ] {
        let (table, _) = method.split_once('.').unwrap();
        let mut only = everything()[table].take();
        only.as_array_mut().unwrap().retain(|row| row["id"] == id);
        let rows = json!({table: only});
        for turns in 1.. {
            let app = Arc::new(App::new(&rows));
            let (core, asked) = serving(|_| ());
            let site = Site::of(&app, Some(core));
            let net = site.net.clone();
            fs::create_dir_all(app.home.path().join("temp")).unwrap();
            fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
            let updates = Updates::new(site);
            let report = |_, _| ();
            let mut updating = match item {
                Item::Profile(_) => updates.update_profiles(&report).boxed(),
                _ => updates.update_all(&report).boxed(),
            };
            let (mut is_begun, mut is_asking) = (false, false);
            for turn in 1..=turns {
                let held = Hold::on(&app.state);
                assert!(poll!(&mut updating).is_pending());
                is_asking = poll!(pin!(net.ended())).is_pending();
                let begun = app
                    .state
                    .run(move |state| Ok(state.downloads.is_any_for(item)));
                if turn == turns {
                    command(&app, method, json!({"id": id, "file": "temp/mine"}));
                }
                drop(held);
                is_begun = begun.await.unwrap();
                app.rows(&PROFILES).await;
            }
            updating.await.unwrap();
            let kept = held(&app, item);
            assert!(
                !is_begun || kept.as_deref() == Some("mine"),
                "{item:?} {turns}"
            );
            assert!(turns < 50, "{item:?} is never asked for");
            if is_begun && is_asking {
                assert!(asked.lock().unwrap().contains(&body.to_owned()));
                break;
            }
        }
    }
}

#[tokio::test]
async fn what_is_saved_while_an_update_waits_for_a_config_is_kept() {
    let app = Arc::new(App::new(&everything()));
    let tried = Mutex::new(BTreeSet::new());
    let core = FakeCore::answering(move |_, params| {
        match tried.lock().unwrap().insert(params["url"].to_string()) {
            true => Err(ApiError::internal("no connection")),
            false => Ok(content("config3").into()),
        }
    });
    let updates = Updates::new(Site::of(&app, Some(core)));
    fs::create_dir_all(app.home.path().join("temp")).unwrap();
    let saves = [
        (Item::Profile(3), 3, "profiles.update"),
        (Item::Script(2), 2, "scripts.update"),
    ];
    for (item, id, method) in saves {
        updates.update(item).await.unwrap_err();
        assert_eq!(updating(&app), json!([]));
        fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
        command(&app, method, json!({"id": id, "file": "temp/mine"}));
        app.rows(&PROFILES).await;
    }
    updates.update(Item::Script(1)).await.unwrap_err();
    let reports = Reports::default();
    let report = |item, result| reports.lock().unwrap().push((item, result));
    updates.applied(&report).await;
    for (item, ..) in saves {
        assert_eq!(held(&app, item).as_deref(), Some("mine"), "{item:?}");
    }
    assert_eq!(items(&reports), [Item::Script(1)]);
}

#[tokio::test]
async fn what_is_saved_as_a_check_finds_it_due_is_kept() {
    let rows = json!({"scripts": everything()["scripts"]});
    let app = Arc::new(App::new(&rows));
    let site = Site::of(&app, Some(serving(|_| ()).0));
    fs::create_dir_all(app.home.path().join("temp")).unwrap();
    fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
    let asked_for = Mark::start(&app.state, Item::Script(2)).await.unwrap();
    let updates = Updates::new(site);
    let report = |_, _| ();
    let mut checking = updates.check(Due::All, &report).boxed();
    for turn in ["what there is", "whether the first is due"] {
        let held = Hold::on(&app.state);
        assert!(poll!(&mut checking).is_pending(), "{turn}");
        if turn != "what there is" {
            command(
                &app,
                "scripts.update",
                json!({"id": 1, "file": "temp/mine"}),
            );
        }
        drop(held);
        app.rows(&PROFILES).await;
    }
    checking.await.unwrap();
    assert_eq!(held(&app, Item::Script(1)).as_deref(), Some("mine"));
    let download = asked_for.download;
    let is_left = app
        .state
        .run(move |state| Ok(state.downloads.has(download)));
    assert!(is_left.await.unwrap(), "the user's own update goes on");
}

#[tokio::test]
async fn what_got_no_connection_is_tried_once_more_when_a_config_applies() {
    let mut rows = everything();
    for (id, body) in [(1, "refused"), (2, "refused")] {
        rows["profiles"][id]["url"] = url(body).into();
    }
    rows["mitm_modules"][0]["url"] = url(UNREADABLE).into();
    let app = Arc::new(App::new(&rows));
    let (core, asked) = serving(|_| ());
    let updates = Updates::new(Site::of(&app, Some(core)));
    let error = updates.update(Item::Profile(2)).await.unwrap_err();
    assert!(matches!(
        error.data,
        ErrorData::Rejected { reason: Some(reason), .. } if reason == "request_connection"
    ));
    updates.update(Item::Module(1)).await.unwrap_err();
    asked.lock().unwrap().clear();

    let reports = Reports::default();
    let report = |item, result| reports.lock().unwrap().push((item, result));
    updates.applied(&report).await;
    updates.applied(&report).await;
    assert_eq!(items(&reports), [Item::Profile(2)]);
    assert_eq!(*asked.lock().unwrap(), ["refused"]);

    updates.update(Item::Profile(2)).await.unwrap_err();
    updates.update(Item::Profile(3)).await.unwrap_err();
    let set = json!({"url": url("config2")});
    command(&app, "profiles.update", json!({"id": 2, "set": set}));
    updates.update(Item::Profile(2)).await.unwrap();
    updates.applied(&report).await;
    assert_eq!(items(&reports), [Item::Profile(2), Item::Profile(3)]);

    updates.update(Item::Profile(3)).await.unwrap_err();
    stage(&app);
    let restore = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        settings: None,
    };
    let stored = app.state.change(|state| restore::run(state, restore));
    stored.await.unwrap();
    updates.restored().await.unwrap();
    updates.applied(&report).await;
    assert_eq!(items(&reports).len(), 2);
}

#[tokio::test]
async fn every_subscription_updates_and_one_failure_stops_no_other() {
    let mut rows = everything();
    rows["profiles"][1]["url"] = url("refused").into();
    let app = Arc::new(App::new(&rows));
    let (core, asked) = serving(|_| ());
    let updates = Updates::new(Site::of(&app, Some(core)));
    let reports = Reports::default();
    let report = |item, result| reports.lock().unwrap().push((item, result));
    let both = tokio::join!(
        updates.update_profiles(&report),
        updates.update_profiles(&report)
    );
    assert!(both.0.is_ok() && both.1.is_ok());
    let reports = reports.lock().unwrap();
    let mut ended: Vec<_> = reports
        .iter()
        .map(|(item, result)| (*item, result.is_ok()))
        .collect();
    ended.sort();
    let expected = [
        (Item::Profile(2), false),
        (Item::Profile(3), true),
        (Item::Profile(4), true),
    ];
    assert_eq!(ended, expected);
    assert_eq!(asked.lock().unwrap().len(), 3);
}

#[tokio::test]
async fn a_new_url_takes_hold_once_it_gave_a_file() {
    for item in [Item::Script(1), Item::Module(1)] {
        let row = |rows: Json| (rows[0]["url"].clone(), rows[0]["accepted"].clone());
        let table = match item {
            Item::Script(_) => &schema::SCRIPTS,
            _ => &MITM_MODULES,
        };
        let (app, site, _) = seeded(|_, _| ());
        run(app.home.path(), "UPDATE mitm_modules SET accepted = 1");
        let updates = Updates::new(site);
        let before = row(app.rows(table).await);
        moved(&updates, item, "refused").await.unwrap_err();
        assert_eq!(row(app.rows(table).await), before, "{item:?}");
        assert_eq!(held(&app, item), None);
        updates.applied(&|item, _| panic!("{item:?}")).await;

        let done = moved(&updates, item, "other").await;
        let after = match item {
            Item::Script(_) => After::Nothing,
            _ => After::Refetch(1),
        };
        assert_eq!(done.unwrap(), after);
        let row = row(app.rows(table).await);
        assert_eq!(row, (url("other").into(), Json::Null), "{item:?}");
        assert_eq!(held(&app, item).as_deref(), Some("other"));
    }
}

#[tokio::test]
async fn an_empty_script_does_not_replace_the_last() {
    let (app, site, _) = seeded(|_, _| ());
    let file = file_of(&app, Item::Script(1));
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, "old").unwrap();
    let done = moved(&Updates::new(site), Item::Script(1), "%20").await;
    assert_eq!(done.unwrap_err().data.kind(), "invalid_params");
    assert_eq!(held(&app, Item::Script(1)).as_deref(), Some("old"));
}

#[tokio::test]
async fn a_module_moved_to_one_that_asks_is_turned_off() {
    let (app, site, _) = seeded(|_, _| ());
    run(app.home.path(), "UPDATE mitm_modules SET accepted = 1");
    let updates = Updates::new(site);
    moved(&updates, Item::Module(1), ASKS).await.unwrap();
    assert_eq!(consents(&app).await, json!([[0, null, 0, 1]]));
}

#[tokio::test]
async fn a_move_that_lost_to_a_change_fails() {
    let (app, site, _) = seeded(|app, _| command(app, "scripts.delete", json!({"id": 1})));
    let updates = Updates::new(site);
    let done = moved(&updates, Item::Script(1), "other").await;
    assert!(is_superseded(&done));
    assert_eq!(
        app.rows(&schema::SCRIPTS).await.as_array().unwrap().len(),
        1
    );
    assert_eq!(held(&app, Item::Script(1)), None);
}

async fn fetched(updates: &Updates<Site>, item: Item, to: Option<&str>) -> Result<After, ApiError> {
    match to {
        Some(to) => moved(updates, item, to).await,
        None => updates.update(item).await,
    }
}

async fn moved(updates: &Updates<Site>, item: Item, to: &str) -> Result<After, ApiError> {
    let url = url(to);
    let change = Change {
        url: Some(&url),
        ..Change::default()
    };
    updates.change(item, change).await
}

/// On a thread of its own, for the one that calls it is in a download.
fn land_meanwhile(app: &Arc<App>, item: Item, to: Option<&'static str>) {
    let app = app.clone();
    let landing = thread::spawn(move || {
        let (core, _) = serving(|_| ());
        let updates = Updates::new(Site::of(&app, Some(core)));
        let runtime = Builder::new_current_thread().build().unwrap();
        runtime.block_on(fetched(&updates, item, to)).unwrap();
    });
    landing.join().unwrap();
}

#[tokio::test]
async fn of_two_downloads_the_one_started_last_lands() {
    for (item, table) in [
        (Item::Script(1), &schema::SCRIPTS),
        (Item::Module(1), &MITM_MODULES),
        (Item::RuleSet(1), &CLASH_PROVIDERS),
        (Item::IconSet(1), &ICON_SETS),
    ] {
        for (first, meanwhile) in [
            (None, None),
            (Some("moved"), None),
            (None, Some("moved")),
            (Some("moved"), Some("later")),
        ] {
            let of_item = |to| match (item, to) {
                (Item::IconSet(_), "moved") => "icons2",
                (Item::IconSet(_), _) => "icons3",
                _ => to,
            };
            let (first, meanwhile) = (first.map(of_item), meanwhile.map(of_item));
            let what = format!("{item:?} {first:?} {meanwhile:?}");
            let app = Arc::new(App::new(&everything()));
            let own = app.rows(table).await[0]["url"].clone();
            let seen = app.clone();
            let (core, _) = serving(move |_| {
                land_meanwhile(&seen, item, meanwhile);
            });
            let updates = Updates::new(Site::of(&app, Some(core)));
            let ended = fetched(&updates, item, first).await;
            assert!(is_superseded(&ended), "{what}");
            let left = meanwhile.map_or(own, |to| url(to).into());
            assert_eq!(app.rows(table).await[0]["url"], left, "{what}");
            if !matches!(item, Item::Script(_) | Item::Module(_)) {
                continue;
            }
            let held = held(&app, item);
            assert!(held.is_some(), "{what}");
            assert!(meanwhile.is_none() || held.as_deref() == meanwhile);
        }
    }
}

fn new_module(body: &str) -> New {
    let row = [("id".into(), 7.into()), ("url".into(), url(body).into())];
    New::Module {
        row: Map::from_iter(row),
        file: None,
    }
}

#[tokio::test]
async fn a_new_module_is_kept_once_it_was_read() {
    for (body, name, enabled) in [
        (PLAIN, "Its own", 1),
        (SCRIPTS, "Its own", 0),
        (ASKS, "Its own", 0),
        (NAMELESS, "name less", 1),
    ] {
        let (app, site, _) = seeded(|_, _| ());
        let updates = Updates::new(site);
        let added = updates.add(new_module(body)).await.unwrap();
        assert_eq!(added, After::Apply { force: false });
        let rows = app.rows(&MITM_MODULES).await;
        let mut rows = rows.as_array().unwrap().iter();
        let row = rows.find(|row| row["id"] == 7).unwrap();
        assert_eq!((&row["name"], &row["order"]), (&json!(name), &json!(1)));
        assert_eq!(
            (&row["url"], &row["enabled"]),
            (&json!(url(body)), &json!(enabled))
        );
        assert_eq!(held(&app, Item::Module(7)), Some(content(body)));
    }
    for body in [EMPTY, UNREADABLE, "refused"] {
        let (app, site, _) = seeded(|_, _| ());
        let updates = Updates::new(site);
        updates.add(new_module(body)).await.unwrap_err();
        assert_eq!(app.rows(&MITM_MODULES).await.as_array().unwrap().len(), 1);
        assert_eq!(held(&app, Item::Module(7)), None);
        assert_eq!(left_in(&app, "temp"), 0);
        updates.applied(&|item, _| panic!("{item:?}")).await;
    }
}

#[tokio::test]
async fn a_module_the_user_gives_as_a_file_is_judged_the_same() {
    let given = "temp/given";
    let added = |body: Vec<u8>| async move {
        let (app, site, _) = seeded(|_, _| ());
        fs::create_dir_all(app.home.path().join("temp")).unwrap();
        fs::write(app.home.path().join(given), body).unwrap();
        let row = [("id".into(), 7.into()), ("name".into(), "Given".into())];
        let module = New::Module {
            row: Map::from_iter(row),
            file: Some(given.into()),
        };
        let added = Updates::new(site).add(module).await;
        let rows = app.rows(&MITM_MODULES).await;
        let mut rows = rows.as_array().unwrap().iter();
        let row = rows.find(|row| row["id"] == 7).cloned();
        assert_eq!(left_in(&app, "temp"), 1, "the app's own");
        (added, row, held(&app, Item::Module(7)))
    };
    for (body, name, enabled) in [
        (PLAIN, "Its own", 1),
        (ASKS, "Its own", 0),
        (NAMELESS, "Given", 1),
    ] {
        let (done, row, text) = added(content(body).into()).await;
        assert_eq!(done.unwrap(), After::Apply { force: false });
        let row = row.unwrap();
        assert_eq!(
            (&row["name"], &row["enabled"], &row["url"]),
            (&json!(name), &json!(enabled), &Json::Null)
        );
        assert_eq!(text, Some(content(body)));
    }
    for body in [EMPTY, UNREADABLE] {
        let (done, row, text) = added(content(body).into()).await;
        done.unwrap_err();
        assert_eq!((row, text), (None, None), "{body}");
    }
    let (done, _, text) = added(b"\xef\xbb\xbf#!name=\xff\n".to_vec()).await;
    done.unwrap();
    assert_eq!(text.as_deref(), Some("#!name=\u{fffd}\n"));
}

#[tokio::test]
async fn a_restore_ends_the_download_of_a_new_module() {
    let (app, site, _) = seeded(|app, _| restoring(app));
    let added = Updates::new(site).add(new_module(PLAIN)).await;
    added.unwrap_err();
    assert_eq!(app.rows(&MITM_MODULES).await.as_array().unwrap().len(), 1);
    assert_eq!(held(&app, Item::Module(7)), None);
}

fn new_profile(id: i64, body: &str, label: &str) -> New {
    let mut row = profile(&url(body));
    row["id"] = id.into();
    row["label"] = label.into();
    let mut row = row.as_object().unwrap().clone();
    row.remove("extend_type");
    New::Subscription { row }
}

fn current(app: &App) -> Option<i64> {
    let shown = app.shown.borrow();
    shown.as_ref()?.0.current_profile()
}

/// Without a profile that is current.
async fn unselected(meanwhile: impl Fn(&App, &str) + Send + Sync + 'static) -> (Arc<App>, Site) {
    let (app, mut site, _) = seeded(meanwhile);
    app.rows(&PROFILES).await;
    site.settings = Json::Null;
    (app, site)
}

#[tokio::test]
async fn the_first_subscription_becomes_the_current_profile() {
    let (app, site) = unselected(|_, _| ()).await;
    let updates = Updates::new(site);
    let add = |id| {
        let row = new_profile(id, &format!("config{id}"), "");
        let updates = &updates;
        async move { updates.add(row).await }
    };
    assert_eq!(add(7).await.unwrap(), After::Switched);
    assert_eq!(current(&app), Some(7));
    assert_eq!(add(8).await.unwrap(), After::Nothing);
    assert_eq!(current(&app), Some(7));

    let rows = app.rows(&PROFILES).await;
    for (id, label) in [(7, "files.example"), (8, "files.example(1)")] {
        let mut rows = rows.as_array().unwrap().iter();
        let row = rows.find(|row| row["id"] == id).unwrap();
        assert_eq!(
            (&row["type"], &row["label"]),
            (&json!("url"), &json!(label))
        );
        assert!(row["last_update_date"].as_i64() > Some(1_700_000_000));
        assert_eq!(row["subscription_info"]["total"], 0);
        assert_eq!(
            held(&app, Item::Profile(id)),
            Some(content(&format!("config{id}")))
        );
    }
}

#[tokio::test]
async fn a_subscription_whose_row_fails_does_not_become_the_current_profile() {
    let (app, site) = unselected(|_, _| ()).await;
    let before = app.rows(&PROFILES).await;
    let updates = Updates::new(site);
    let row = new_profile(2, "config7", "Taken");
    updates.add(row).await.unwrap_err();
    assert_eq!(current(&app), None);
    assert_eq!(app.rows(&PROFILES).await, before);
    assert_eq!(held(&app, Item::Profile(2)), None);
}

#[tokio::test]
async fn a_subscription_that_fails_or_was_overtaken_leaves_nothing() {
    type Meanwhile = fn(&App);
    let cases: [(&str, &str, Meanwhile); 5] = [
        ("refused", "", |_| ()),
        (ENCRYPTED, "", |_| ()),
        (ENCRYPTED, "no key", |_| ()),
        ("config7", "", restoring),
        ("config7", "", |app| drop(app.state.close(|| Ok(())))),
    ];
    for (body, key, meanwhile) in cases {
        let (app, site) = unselected(move |app, _| meanwhile(app)).await;
        let updates = Updates::new(site);
        let mut row = new_profile(7, body, "Mine too");
        if let New::Subscription { row } = &mut row {
            row.insert("age_secret_key".into(), key.into());
        }
        let before = app.rows(&PROFILES).await;
        let error = updates.add(row).await.unwrap_err();
        if body == ENCRYPTED {
            let said = serde_json::to_value(&error.data).unwrap();
            match key {
                "" => assert_eq!(said["path"], "age_secret_key"),
                _ => assert_eq!(said["reason"], "age_key_invalid"),
            }
            assert_eq!(app.rows(&PROFILES).await, before);
        }
        assert_eq!(held(&app, Item::Profile(7)), None, "{body}");
        assert_eq!(left_in(&app, "temp"), 0);
        assert_eq!(current(&app), None);
        updates.applied(&|item, _| panic!("{item:?}")).await;
    }
}

#[tokio::test]
async fn everything_but_the_subscriptions_updates_at_once() {
    let expected = [
        "ASN", "GEOSITE", "MMDB", "icons1", PLAIN, "rules1", "rules2", "script1", "script2",
    ];
    for os in ["macos", "ios"] {
        let mut rows = everything();
        rows["scripts"].as_array_mut().unwrap().push(json!({
            "id": 3, "label": "mine", "url": null, "last_update_time": 1,
        }));
        let mut app = App::new(&rows);
        app.host.os = os.into();
        let app = Arc::new(app);
        let (core, asked) = serving(|_| ());
        let mut site = Site::of(&app, Some(core));
        site.tunnel_up = true;
        let updates = Updates::new(site);
        let reports = Reports::default();
        let report = |item, result| reports.lock().unwrap().push((item, result));
        updates.update_all(&report).await.unwrap();
        let mut asked = asked.lock().unwrap().clone();
        asked.sort();
        assert_eq!(asked, expected, "{os}");
        let reports = reports.lock().unwrap();
        assert_eq!(reports.len(), expected.len());
        assert!(reports.iter().all(|(_, result)| result.is_ok()));
    }
}

#[tokio::test]
async fn what_is_being_updated_is_left_out_of_what_updates_by_itself() {
    let (app, site, asked) = seeded(|_, _| ());
    let updates = Updates::new(site);
    let mark = Mark::start(&app.state, Item::Script(1)).await.unwrap();
    updates.update_all(&|_, _| ()).await.unwrap();
    updates.check(Due::All, &|_, _| ()).await.unwrap();
    assert!(!asked.lock().unwrap().contains(&"script1".to_owned()));
    drop(mark);
    updates.update_all(&|_, _| ()).await.unwrap();
    assert!(asked.lock().unwrap().contains(&"script1".to_owned()));
}

#[tokio::test]
async fn a_module_tried_once_more_has_its_files_fetched_too() {
    let (app, site, asked) = seeded(|_, _| ());
    let set = |to: &str| {
        let sql = format!("UPDATE mitm_modules SET url = '{}'", url(to));
        run(app.home.path(), &sql);
    };
    set("refused");
    let updates = Updates::new(site);
    updates.update(Item::Module(1)).await.unwrap_err();
    set(PLAIN);
    asked.lock().unwrap().clear();
    let refetches = |_, updated: Result<_, _>| assert_eq!(updated.unwrap(), After::Refetch(1));
    updates.applied(&refetches).await;
    assert_eq!(*asked.lock().unwrap(), [PLAIN]);
}

#[tokio::test]
async fn a_rule_set_is_updated_with_the_tunnel_up_or_not() {
    for tunnel_up in [false, true] {
        let mut app = App::new(&everything());
        app.host.os = "ios".into();
        let app = Arc::new(app);
        let (core, asked) = serving(|_| ());
        let mut site = Site::of(&app, Some(core));
        site.settings = json!({});
        site.tunnel_up = tunnel_up;
        let updates = Updates::new(site);
        updates.check(Due::All, &|_, _| ()).await.unwrap();
        let expected = ["script1", "script2", "rules1", "rules2", "icons1"];
        assert_eq!(*asked.lock().unwrap(), expected, "{tunnel_up}");
        updates.update(Item::RuleSet(1)).await.unwrap();
    }
}

#[tokio::test]
async fn without_a_core_an_update_fails() {
    let app = Arc::new(App::new(&everything()));
    let updates = Updates::new(Site::of(&app, None));
    for item in [Item::Profile(2), Item::RuleSet(1)] {
        let error = updates.update(item).await.unwrap_err();
        assert_eq!(error.data.kind(), "unavailable", "{item:?}");
    }
}

fn stage_text(app: &App, text: &str) -> String {
    let directory = app.home.path().join("temp");
    fs::create_dir_all(&directory).unwrap();
    fs::write(directory.join("given"), text).unwrap();
    "temp/given".into()
}

fn new_icons(id: i64, name: &str, body: Option<&str>, file: Option<String>) -> New {
    let url = body.map(url).unwrap_or_default();
    let row = json!({"id": id, "name": name, "url": url, "icons": []});
    New::IconSet {
        row: row.as_object().unwrap().clone(),
        file,
        fallback: "Fallback".into(),
    }
}

/// The name, the URL and the names of the icons of each.
async fn icon_sets(app: &App) -> Vec<(String, String, Vec<String>)> {
    let rows = app.rows(&ICON_SETS).await;
    let text = |value: &Json| value.as_str().unwrap().to_owned();
    let row = |row: &Json| {
        let icons = row["icons"].as_array().unwrap().iter();
        let icons = icons.map(|icon| text(&icon["name"])).collect();
        (text(&row["name"]), text(&row["url"]), icons)
    };
    rows.as_array().unwrap().iter().map(row).collect()
}

#[tokio::test]
async fn a_new_icon_set_is_named_by_the_user_then_by_itself() {
    let nameless = gallery(" ", &["a"]).to_string();
    let named = gallery(" Theirs ", &["a"]).to_string();
    for (given, text, name) in [
        ("Mine", &named, "Mine"),
        ("", &named, "Theirs"),
        ("", &nameless, "Fallback"),
    ] {
        let (app, site, asked) = seeded(|_, _| ());
        let file = stage_text(&app, text);
        let set = new_icons(7, given, None, Some(file));
        let added = Updates::new(site).add(set).await;
        assert_eq!(added.unwrap(), After::Nothing);
        let sets = icon_sets(&app).await;
        assert_eq!(sets[1], (name.into(), String::new(), vec!["a".into()]));
        assert!(app.rows(&ICON_SETS).await[1]["last_update_time"].is_i64());
        assert!(asked.lock().unwrap().is_empty());
    }
}

#[tokio::test]
async fn an_icon_set_added_again_is_updated() {
    for (given, body, name) in [("", "icons1", "Icons"), ("Mine", "icons1 ", "Mine")] {
        let (app, site, _) = seeded(|_, _| ());
        let set = new_icons(7, given, Some(body), None);
        Updates::new(site).add(set).await.unwrap();
        let updated = (name.into(), url("icons1"), vec!["icons1".into()]);
        assert_eq!(icon_sets(&app).await, [updated]);
    }
}

#[tokio::test]
async fn an_icon_set_keeps_what_changed_during_its_download() {
    let rename = json!({"id": 1, "set": {"name": "Renamed"}});
    let (app, site, _) = seeded(move |app, _| command(app, "icon_sets.update", rename.clone()));
    Updates::new(site).update(Item::IconSet(1)).await.unwrap();
    let renamed = ("Renamed".into(), url("icons1"), vec!["icons1".into()]);
    assert_eq!(icon_sets(&app).await, [renamed]);

    let (app, site, _) = seeded(|app, _| command(app, "icon_sets.delete", json!({"id": 1})));
    let updates = Updates::new(site);
    let again = new_icons(7, "", Some("icons1"), None);
    assert!(is_superseded(&updates.add(again).await));
    assert!(icon_sets(&app).await.is_empty());

    let (app, site, _) = seeded(|app, _| restoring(app));
    let ended = Updates::new(site).update(Item::IconSet(1)).await;
    assert!(is_superseded(&ended));
    let restored = ("Icons".into(), url("icons1"), vec![]);
    assert_eq!(icon_sets(&app).await, [restored]);
}

#[tokio::test]
async fn a_failure_is_told_until_the_next_download_or_the_deletion() {
    let rule_sets = ("rule_sets.update", "rule_sets.delete");
    let icon_sets = ("icon_sets.update", "icon_sets.delete");
    for (item, key, (update, delete), body) in [
        (Item::RuleSet(1), "rule_provider_1", rule_sets, "rules1"),
        (Item::IconSet(1), "icon_set_1", icon_sets, "icons1"),
    ] {
        let edit = |app: &App, body| {
            command(app, update, json!({"id": 1, "set": {"url": url(body)}}));
        };
        let failed = |app: &App| {
            let failures = topic(app, "update_failures");
            let failures = failures.as_array().unwrap().iter();
            Json::from_iter(failures.map(|failure| failure["item"].clone()))
        };
        let delete = move |app: &App| command(app, delete, json!({"id": 1}));

        let (app, site, _) = seeded(|_, _| ());
        let updates = Updates::new(site);
        edit(&app, "refused");
        updates.update(item).await.unwrap_err();
        assert_eq!(failed(&app), json!([key]));
        edit(&app, body);
        updates.update(item).await.unwrap();
        assert_eq!(failed(&app), json!([]), "{key} landed");
        edit(&app, "refused");
        updates.update(item).await.unwrap_err();
        delete(&app);
        app.rows(&PROFILES).await;
        assert_eq!(failed(&app), json!([]), "{key} deleted");

        let (app, site, _) = seeded(move |app, _| delete(app));
        edit(&app, "refused");
        Updates::new(site).update(item).await.unwrap_err();
        app.rows(&PROFILES).await;
        assert_eq!(failed(&app), json!([]), "{key} deleted meanwhile");
    }
}

#[tokio::test]
async fn a_moved_icon_set_takes_its_url_name_and_icons_at_once() {
    let (app, site, _) = seeded(|_, _| ());
    let updates = Updates::new(site);
    let before = icon_sets(&app).await;
    moved(&updates, Item::IconSet(1), "refused")
        .await
        .unwrap_err();
    let error = moved(&updates, Item::IconSet(1), "none").await.unwrap_err();
    assert!(
        matches!(&error.data, ErrorData::InvalidParams { path: Some(path) } if path == "icon_set"),
        "{error}"
    );
    assert_eq!(icon_sets(&app).await, before);
    let to = url("icons2");
    let change = Change {
        url: Some(&to),
        name: Some("Moved"),
        file: None,
        user_agent: None,
    };
    updates.change(Item::IconSet(1), change).await.unwrap();
    let after = ("Moved".into(), url("icons2"), vec!["icons2".into()]);
    assert_eq!(icon_sets(&app).await, [after]);
}

#[tokio::test]
async fn an_icon_set_needs_no_core() {
    let app = Arc::new(App::new(&everything()));
    let file = stage_text(&app, &content("icons1"));
    let updates = Updates::new(Site::of(&app, None));
    updates
        .add(new_icons(7, "", None, Some(file)))
        .await
        .unwrap();
    assert_eq!(icon_sets(&app).await.len(), 2);
}

fn new_rules(id: i64, label: &str, body: &str, file: Option<String>) -> New {
    let url = match body {
        "" => String::new(),
        body => url(body),
    };
    let row = json!({"id": id, "label": label, "url": url});
    New::RuleSet {
        row: row.as_object().unwrap().clone(),
        file,
    }
}

/// The label, the URL and the behavior of set `id`.
async fn rule_set(app: &App, id: i64) -> Option<(String, String, Json)> {
    let rows = app.rows(&CLASH_PROVIDERS).await;
    let mut rows = rows.as_array().unwrap().iter();
    let row = rows.find(|row| row["id"] == id)?;
    let text = |column: &str| row[column].as_str().unwrap().to_owned();
    Some((text("label"), text("url"), row["behavior"].clone()))
}

fn rules_in(app: &App, id: i64, url: &str) -> Option<String> {
    fs::read_to_string(resolve(app.home.path(), &rule_set_entry(id, url))).ok()
}

#[tokio::test]
async fn a_new_rule_set_is_kept_once_the_core_read_it() {
    let (app, site, asked) = seeded(|_, _| ());
    let updates = Updates::new(site);
    let added = updates.add(new_rules(7, "New", "rules7", None)).await;
    assert_eq!(added.unwrap(), After::Nothing);
    let new = ("New".into(), url("rules7"), json!("domain"));
    assert_eq!(rule_set(&app, 7).await, Some(new));
    assert_eq!(rules_in(&app, 7, &url("rules7")).as_deref(), Some("rules7"));

    let refused = new_rules(8, "Refused", "refused", None);
    updates.add(refused).await.unwrap_err();
    assert_eq!(rule_set(&app, 8).await, None);

    asked.lock().unwrap().clear();
    let file = stage_text(&app, "b.example");
    updates
        .add(new_rules(9, "Mine", "", Some(file)))
        .await
        .unwrap();
    let own = ("Mine".into(), String::new(), json!("domain"));
    assert_eq!(rule_set(&app, 9).await, Some(own));
    assert_eq!(rules_in(&app, 9, "").as_deref(), Some("b.example"));
    assert!(asked.lock().unwrap().is_empty());
}

#[tokio::test]
async fn a_rule_set_in_use_applies_where_the_config_names_it_anew() {
    let to = url("rules7");
    let moved = |name| Change {
        url: Some(&to),
        name,
        file: None,
        user_agent: None,
    };
    let (app, site, _) = seeded(|_, _| ());
    let updates = Updates::new(site);
    let file = stage_text(&app, "b.example");
    let of_file = |name| Change {
        url: None,
        name,
        file: Some(&file),
        user_agent: None,
    };
    let apply = After::Apply { force: false };
    for (change, after) in [
        (of_file(None), After::Reload("ads".into())),
        (moved(None), apply.clone()),
        (of_file(Some("more ads")), apply),
    ] {
        let done = updates.change(Item::RuleSet(1), change).await;
        assert_eq!(done.unwrap(), after);
    }
    let renamed = ("more ads".into(), url("rules7"), json!("domain"));
    assert_eq!(rule_set(&app, 1).await, Some(renamed));
    assert_eq!(rules_in(&app, 1, &to).as_deref(), Some("b.example"));
    assert_eq!(held(&app, Item::RuleSet(1)), None);
    assert_eq!(
        app.rows(&schema::RULES).await[0]["rule_provider"],
        "more ads"
    );

    let done = updates.change(Item::RuleSet(2), moved(None)).await;
    assert_eq!(done.unwrap(), After::Nothing);
}

#[tokio::test]
async fn a_rule_set_deleted_while_it_is_replaced_stays_deleted() {
    let (app, site, _) = seeded(|app, _| command(app, "rule_sets.delete", json!({"id": 1})));
    let updates = Updates::new(site);
    assert!(is_superseded(
        &moved(&updates, Item::RuleSet(1), "rules7").await
    ));
    assert_eq!(rule_set(&app, 1).await, None);
    assert_eq!(rules_in(&app, 1, &url("rules7")), None);
    let file = stage_text(&app, "b.example");
    let change = Change {
        file: Some(&file),
        ..Change::default()
    };
    assert!(is_superseded(
        &updates.change(Item::RuleSet(1), change).await
    ));
}

#[tokio::test]
async fn a_rule_set_given_while_the_tunnel_is_down_is_left_to_its_core() {
    for (os, tunnel_up, downloads) in [
        ("ios", false, false),
        ("ios", true, true),
        ("macos", false, true),
    ] {
        let mut app = App::new(&everything());
        app.host.os = os.into();
        let app = Arc::new(app);
        let (core, asked) = serving(|_| ());
        let mut site = Site::of(&app, Some(core));
        site.tunnel_up = tunnel_up;
        let updates = Updates::new(site);
        updates
            .add(new_rules(7, "New", "rules7", None))
            .await
            .unwrap();
        moved(&updates, Item::RuleSet(1), "rules8").await.unwrap();
        let expected: &[&str] = if downloads {
            &["rules7", "rules8"]
        } else {
            &[]
        };
        assert_eq!(*asked.lock().unwrap(), expected, "{os} {tunnel_up}");
        assert_eq!(rule_set(&app, 1).await.unwrap().1, url("rules8"));
        for (id, body) in [(7, "rules7"), (1, "rules8")] {
            let is_there = rules_in(&app, id, &url(body)).is_some();
            assert_eq!(is_there, downloads, "{os} {tunnel_up} {id}");
        }
    }
}

use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use age::encrypt_and_armor;
use age::secrecy::ExposeSecret;
use age::x25519::Identity;
use concord_config::read_document;
use concord_proto::ApiError;
use flate2::write::{GzEncoder, ZlibEncoder};
use flate2::Compression;
use serde_json::{json, Value as Json};
use tempfile::TempDir;

use super::net::{field, net_by, net_through, page, serve, serve_heads};
use super::updates::view;
use super::{at, commands::fill};
use crate::fetch::download::unlabeled;
use crate::fetch::Fetch;
use crate::files::rule_set_entry;
use crate::modules::user_agent;
use crate::net::Net;
use crate::queries;
use crate::recipe::{Core, HostFacts, Setup};
use crate::schema::{Table, CLASH_PROVIDERS, MITM_MODULES, PROFILES};
use crate::settings::store::{Own, SettingsStore};
use crate::settings::Settings;
use crate::state::{Shown, State};
use crate::topics::Topics;
use crate::updates::downloads::Mark;
use crate::updates::Item;
use crate::worker::Worker;

const CONFIG: &str = "proxies: []\n";
const URL: &str = "http://me%40mail:p:w@sub.example.org/a?b=c#d";

type Answers = dyn Fn(&str, &Json) -> Result<Json, ApiError> + Send + Sync;

/// A Core that takes every config unless told otherwise.
#[derive(Clone)]
pub(crate) struct FakeCore(Arc<Answers>);

impl FakeCore {
    pub fn answering(
        answers: impl Fn(&str, &Json) -> Result<Json, ApiError> + Send + Sync + 'static,
    ) -> Self {
        FakeCore(Arc::new(answers))
    }

    pub fn answer(&self, method: &str, params: &Json) -> Result<Json, ApiError> {
        (self.0)(method, params)
    }

    /// Answers no call.
    fn unasked() -> Self {
        Self::answering(|method, _| panic!("the Core is asked for {method}"))
    }
}

impl Core for FakeCore {
    async fn call(&self, method: &'static str, params: Json) -> Result<Json, ApiError> {
        self.answer(method, &params)
    }
}

/// Requests answered with `body` whatever the URL.
fn serving(body: impl Into<Vec<u8>>) -> Net {
    serving_while(body, || ())
}

/// Does `meanwhile` before it answers.
fn serving_while(body: impl Into<Vec<u8>>, meanwhile: impl Fn() + Send + Sync + 'static) -> Net {
    let headers = [
        ("Content-Disposition", "attachment; filename=\"Airport\""),
        ("Subscription-Userinfo", "upload=1; total=9"),
    ];
    let page = page(&headers, &body.into());
    net_through(serve(move |_, _| {
        meanwhile();
        Some(page.clone())
    }))
}

pub(crate) struct App {
    pub home: TempDir,
    pub state: Arc<Worker<State>>,
    pub topics: Arc<Topics>,
    pub shown: Shown,
    pub host: HostFacts,
}

pub(crate) fn profile(url: &str) -> Json {
    json!({
        "id": 1, "type": "url", "label": "", "url": url, "extend_type": "standard",
        "auto_update_duration_millis": 0, "auto_update": 0, "selected_map": {}, "unfold_set": [],
    })
}

impl App {
    pub fn new(rows: &Json) -> Self {
        Self::opened_after(rows, || {})
    }

    pub fn opened_after(rows: &Json, wait: impl FnOnce() + Send + 'static) -> Self {
        let home = tempfile::tempdir().unwrap();
        fill(home.path(), rows);
        let files = at(home.path());
        let topics = Arc::new(Topics::default());
        let shown = Shown::default();
        let (told, seen) = (topics.clone(), shown.clone());
        let store = SettingsStore::from(Own::File(home.path().join("settings.json")));
        let open = move || {
            wait();
            Ok(State::open_with(
                &files,
                told,
                store,
                Box::new(|_| ()),
                seen,
            )?)
        };
        App {
            host: HostFacts {
                home: home.path().into(),
                os: "macos".into(),
                developer_build: false,
                user_agent: "FlClash/v0".into(),
                hostname: String::new(),
                language: String::new(),
                system_version: String::new(),
                build: String::new(),
                writes: Default::default(),
            },
            state: Arc::new(Worker::start("state", open).unwrap()),
            topics,
            shown,
            home,
        }
    }

    fn subscribed(url: &str) -> Self {
        Self::new(&json!({"profiles": [profile(url)]}))
    }

    /// Has a custom profile whose rules name the first `used` of `sets`.
    fn ruled(sets: &[(&str, &str)], used: usize) -> Self {
        let mut custom = profile("");
        custom["type"] = "custom".into();
        let (mut rules, mut rows) = (vec![], vec![]);
        for (id, (label, url)) in (1i64..).zip(sets) {
            rows.push(json!({
                "id": id, "kind": "rule", "label": label, "url": url,
                "behavior": "classical", "format": "yaml",
            }));
            rules.push(json!({
                "id": id, "profile_id": 1, "rule_action": "RULE_SET", "rule_provider": label,
                "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
            }));
        }
        rules.truncate(used);
        Self::new(&json!({"profiles": [custom], "rules": rules, "clash_providers": rows}))
    }

    fn file(&self) -> PathBuf {
        self.home.path().join("profiles/1.yaml")
    }

    pub async fn move_profile(&self, url: &'static str) {
        let set = move |state: &mut State| {
            let sql = "UPDATE profiles SET url = ? WHERE id = 1";
            Ok(state.database.conn.execute(sql, [url])?)
        };
        self.state.change(set).await.unwrap();
    }

    fn fetch<'a>(&'a self, core: &'a FakeCore, net: &'a Net) -> Fetch<'a, FakeCore> {
        Fetch {
            core: Some(core),
            net,
            state: &self.state,
            host: &self.host,
        }
    }

    async fn subscription(&self, net: &Net) -> Result<(), ApiError> {
        let core = FakeCore::unasked();
        let fetch = self.fetch(&core, net);
        fetch.missing_subscription(1).await.map(drop)
    }

    async fn setup(&self) -> Setup {
        let settings = Settings::read(&json!({}));
        let read = |state: &mut State| Ok(Setup::read(&state.database.conn, settings, Some(1))?);
        self.state.run(read).await.unwrap()
    }

    pub async fn rows(&self, table: &'static Table) -> Json {
        let rows = self.state.run(move |state| {
            let rows = queries::all(table)(&state.database.conn, queries::Empty {})?;
            Ok(serde_json::to_value(rows).unwrap())
        });
        rows.await.unwrap()
    }

    fn left_behind(&self) -> usize {
        fs::read_dir(self.home.path().join("temp")).map_or(0, Iterator::count)
    }
}

fn zipped(body: &[u8]) -> [Vec<u8>; 2] {
    let mut gzip = GzEncoder::new(vec![], Compression::fast());
    let mut zlib = ZlibEncoder::new(vec![], Compression::fast());
    gzip.write_all(body).unwrap();
    zlib.write_all(body).unwrap();
    [gzip.finish().unwrap(), zlib.finish().unwrap()]
}

#[tokio::test]
async fn a_subscription_without_a_file_is_downloaded() {
    let [gzip, zlib] = zipped(CONFIG.as_bytes());
    for body in [CONFIG.into(), gzip, zlib] {
        let app = App::subscribed(URL);
        app.subscription(&serving(body)).await.unwrap();

        assert_eq!(fs::read_to_string(app.file()).unwrap(), CONFIG);
        assert_eq!(app.left_behind(), 0);
        let row = &app.rows(&PROFILES).await[0];
        assert_eq!(row["label"], "Airport");
        let info = json!({"upload": 1, "download": 0, "total": 9, "expire": 0});
        assert_eq!(row["subscription_info"], info);
        assert!(row["last_update_date"].as_i64().unwrap() > 1_700_000_000);

        let again = net_through(serve(|url, _| panic!("{url} again")));
        app.subscription(&again).await.unwrap();
    }
}

#[tokio::test]
async fn what_is_no_config_leaves_no_trace() {
    let app = App::subscribed(URL);
    let before = app.rows(&PROFILES).await;
    let encrypted = "-----BEGIN AGE ENCRYPTED FILE-----\n";
    let missing = serve(|_, _| Some(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".into()));
    for (net, reason) in [
        (net_through(missing), "404"),
        (net_through(serve(|_, _| None)), "connection closed"),
        (serving(encrypted), "no key"),
        (serving("<html>"), "cannot unmarshal"),
        (serving("proxies: ["), "line "),
    ] {
        let error = app.subscription(&net).await.unwrap_err();
        assert!(error.to_string().contains(reason), "{error}");
        let told = json!(error.data)["status"].take();
        assert_eq!(
            told,
            if reason == "404" {
                json!(404)
            } else {
                Json::Null
            }
        );
        assert!(!app.file().exists());
        assert_eq!(app.left_behind(), 0);
        assert_eq!(app.rows(&PROFILES).await, before);
    }
}

#[tokio::test]
async fn what_changed_during_a_download_wins() {
    let app = App::subscribed(URL);
    let file = app.file();
    let net = serving_while(CONFIG, move || {
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&file, "mine").unwrap();
    });
    let before = app.rows(&PROFILES).await;
    app.subscription(&net).await.unwrap();
    assert_eq!(fs::read_to_string(app.file()).unwrap(), "mine");
    assert_eq!(app.rows(&PROFILES).await, before);

    for sql in [
        "UPDATE profiles SET url = 'https://other.example'",
        "DELETE FROM profiles WHERE id = 1",
    ] {
        let app = App::subscribed(URL);
        let path = app.home.path().join("database.sqlite");
        let net = serving_while(CONFIG, move || {
            let conn = rusqlite::Connection::open(&path).unwrap();
            conn.execute_batch(sql).unwrap();
        });
        app.subscription(&net).await.unwrap();
        assert!(!app.file().exists(), "{sql}");
        assert_eq!(app.left_behind(), 0);
    }
}

#[tokio::test]
#[allow(deprecated)]
async fn an_encrypted_list_of_links_becomes_a_config() {
    let identity = Identity::generate();
    let link = "ss://YWVzLTEyOC1nY206cGFzcw==@host.example:8388#A";
    let body = encrypt_and_armor(&identity.to_public(), link.as_bytes()).unwrap();
    let mut row = profile(URL);
    row["age_secret_key"] = identity.to_string().expose_secret().into();
    let app = App::new(&json!({"profiles": [row]}));
    let net = serving(body);
    app.subscription(&net).await.unwrap();
    let config = fs::read(app.file()).unwrap();
    let proxies = read_document(&config).unwrap().root["proxies"].take();
    let expected = json!({"name": "A", "type": "ss", "server": "host.example", "password": "pass"});
    for (key, value) in expected.as_object().unwrap() {
        assert_eq!(proxies[0][key], *value, "{proxies}");
    }
}

#[tokio::test]
async fn rule_sets_without_a_file_are_downloaded() {
    let sets = [
        ("absent", "http://rules.example/a"),
        ("held", "http://rules.example/b"),
        ("local", ""),
        ("broken", "http://rules.example/d"),
        ("unused", "http://rules.example/e"),
    ];
    let mut app = App::ruled(&sets, 4);
    let held = app
        .home
        .path()
        .join(rule_set_entry(2, "http://rules.example/b"));
    fs::create_dir_all(held.parent().unwrap()).unwrap();
    let compiled = held.with_added_extension("mrs");
    fs::write(&held, "held").unwrap();
    fs::write(&compiled, "old").unwrap();
    let asked = Arc::new(Mutex::new(Vec::<String>::new()));
    let kept = asked.clone();
    let net = net_through(serve(move |url, _| {
        kept.lock().unwrap().push(url.into());
        url.ends_with('a').then(|| page(&[], b"rules"))
    }));
    let home = app.home.path().to_path_buf();
    let core = FakeCore::answering(move |method, params| {
        assert_eq!((method, &params["url"]), ("ruleSet.inspect", &Json::Null));
        let file = home.join("providers/rules");
        let file = file.join(params["name"].as_str().unwrap());
        assert_ne!(file, home.join(rule_set_entry(1, "http://rules.example/a")));
        assert_eq!(fs::read_to_string(file).unwrap(), "rules");
        Ok(json!({"behavior": "domain", "format": "mrs"}))
    });
    let setup = app.setup().await;

    app.host.os = "ios".into();
    let mut warnings = vec![];
    let fetch = app.fetch(&core, &net);
    fetch.rule_sets(&setup, true, &mut warnings).await;
    assert!(asked.lock().unwrap().is_empty() && warnings.is_empty());

    let fetch = app.fetch(&core, &net);
    fetch.rule_sets(&setup, false, &mut warnings).await;
    let mut asked = asked.lock().unwrap().clone();
    asked.sort();
    assert_eq!(asked, ["http://rules.example/a", "http://rules.example/d"]);
    assert_eq!(warnings.len(), 1);
    assert!(warnings[0].starts_with("rule set broken: "), "{warnings:?}");
    let rows = app.rows(&CLASH_PROVIDERS).await;
    let kinds = rows
        .as_array()
        .unwrap()
        .iter()
        .map(|row| (&row["behavior"], &row["format"]));
    let kinds: Vec<_> = kinds.collect();
    assert_eq!(kinds[0], (&json!("domain"), &json!("mrs")));
    assert!(kinds[1..]
        .iter()
        .all(|kind| *kind == (&json!("classical"), &json!("yaml"))));
    assert_eq!(fs::read_to_string(held).unwrap(), "held");
    assert!(!compiled.exists());
}

#[tokio::test]
async fn what_the_core_downloaded_itself_is_recorded_whatever_one_of_them_does() {
    let sets = ["a", "b", "c"].map(|name| (name, format!("http://rules.example/{name}")));
    let sets = sets.each_ref().map(|(label, url)| (*label, url.as_str()));
    let app = App::ruled(&sets, 3);
    for (id, (_, url)) in (1..3).zip(sets) {
        let file = app.home.path().join(rule_set_entry(id, url));
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, "rules").unwrap();
    }
    let broken = PathBuf::from(rule_set_entry(1, sets[0].1));
    let core = FakeCore::answering(move |method, params| {
        assert_eq!((method, &params["url"]), ("ruleSet.inspect", &Json::Null));
        match broken.file_name().unwrap() == params["name"].as_str().unwrap() {
            true => Err(ApiError::internal("no rules")),
            false => Ok(json!({"behavior": "domain", "format": "mrs"})),
        }
    });
    let (mut warnings, net) = (vec![], net_through(serve(|url, _| panic!("{url}"))));
    let fetch = app.fetch(&core, &net);
    fetch.record_rule_sets(&mut warnings).await.unwrap();
    assert_eq!(warnings.len(), 1, "{warnings:?}");
    let rows = app.rows(&CLASH_PROVIDERS).await;
    let kinds = [0, 1, 2].map(|row| rows[row]["behavior"].clone());
    assert_eq!(kinds, ["classical", "domain", "classical"]);
}

#[tokio::test]
async fn a_core_without_rules_downloads_the_rule_sets_of_its_next_config() {
    const URL: &str = "http://rules.example/a";
    let app = App::ruled(&[("absent", URL)], 1);
    let home = app.home.path().to_path_buf();
    let core = FakeCore::answering(move |method, params| {
        assert_eq!((method, &params["url"]), ("ruleSet.inspect", &json!(URL)));
        let file = home.join("providers/rules");
        fs::write(file.join(params["name"].as_str().unwrap()), "rules").unwrap();
        Ok(json!({"behavior": "domain", "format": "text"}))
    });
    let net = net_by(Err(ApiError::conflict("no_rules", "it runs no config")));
    let (setup, mut warnings) = (app.setup().await, vec![]);
    let fetch = app.fetch(&core, &net);
    fetch.rule_sets(&setup, false, &mut warnings).await;
    assert_eq!(warnings, [""; 0]);
    let file = app.home.path().join(rule_set_entry(1, URL));
    assert_eq!(fs::read_to_string(file).unwrap(), "rules");
}

#[tokio::test]
async fn a_start_waits_only_so_long_for_the_rule_sets() {
    let sets = [
        ("slow", "http://rules.example/slow"),
        ("fast", "http://rules.example/fast"),
    ];
    let mut app = App::ruled(&sets, 2);
    app.host.os = "ios".into();
    let core = FakeCore::answering(|_, _| Ok(json!({"behavior": "domain", "format": "text"})));
    let net = net_through(serve(|url, _| {
        if url.ends_with("slow") {
            thread::sleep(Duration::from_secs(8));
        }
        Some(page(&[], b"rules"))
    }));
    let (setup, mut warnings) = (app.setup().await, vec![]);
    let began = Instant::now();
    let fetch = app.fetch(&core, &net);
    fetch.rule_sets(&setup, false, &mut warnings).await;
    assert!(began.elapsed() < Duration::from_secs(7));
    assert_eq!(warnings.len(), 1, "{warnings:?}");
    let kept = [(1, sets[0].1), (2, sets[1].1)];
    let kept = kept.map(|(id, url)| app.home.path().join(rule_set_entry(id, url)).exists());
    assert_eq!(kept, [false, true]);
    let directory = app.home.path().join("providers/rules");
    assert_eq!(fs::read_dir(directory).unwrap().count(), 1);
}

#[tokio::test]
async fn a_rule_set_edited_during_its_download_leaves_no_file() {
    const URL: &str = "http://rules.example/a";
    for (sql, stays) in [
        ("SELECT 1", true),
        (
            "UPDATE clash_providers SET url = 'https://other.example'",
            false,
        ),
        ("DELETE FROM clash_providers", false),
    ] {
        let app = App::ruled(&[("absent", URL)], 1);
        let file = app.home.path().join(rule_set_entry(1, URL));
        let database = app.home.path().join("database.sqlite");
        let core = FakeCore::answering(move |_, _| {
            let conn = rusqlite::Connection::open(&database).unwrap();
            conn.execute_batch(sql).unwrap();
            Ok(json!({"behavior": "domain", "format": "mrs"}))
        });
        let (setup, mut warnings) = (app.setup().await, vec![]);
        let net = serving("rules");
        let fetch = app.fetch(&core, &net);
        fetch.rule_sets(&setup, false, &mut warnings).await;
        assert_eq!((file.exists(), warnings.len()), (stays, 0), "{sql}");
        let kept = fs::read_dir(file.parent().unwrap()).unwrap().count();
        assert_eq!(kept, usize::from(stays), "{sql}");
    }
}

#[test]
fn a_body_that_inflates_past_the_limit_is_refused() {
    const LIMIT: usize = 1000;
    let unlabeled = |body: &[u8]| unlabeled(body, LIMIT as u64);
    for (size, fits) in [(LIMIT, true), (LIMIT + 1, false)] {
        let body = vec![b'a'; size];
        for zipped in zipped(&body) {
            match unlabeled(&zipped) {
                Ok(found) => assert!(fits && found == Some(body.clone())),
                Err(error) => assert!(!fits && error.to_string().contains("larger than")),
            }
        }
    }
    for body in ["", CONFIG, "x\u{1}", "\u{1f}"] {
        assert_eq!(unlabeled(body.as_bytes()).unwrap(), None);
    }
    let broken = unlabeled(&[0x1f, 0x8b, 0]).unwrap();
    assert_eq!(broken, None);
}

#[test]
fn a_link_is_asked_for_as_the_app_its_file_is_of() {
    fn sent<'a>(given: Option<&'a str>, url: &str) -> Option<&'a str> {
        let agent = user_agent(given, Some(url));
        agent.and_then(|agent| agent.split(['/', ' ']).next())
    }
    for (file, app) in [
        ("a.sgmodule", "Surge"),
        ("A.SGMODULE", "Surge"),
        ("a.plugin", "Loon"),
        ("a.lpx", "Loon"),
        ("a.module", "Shadowrocket"),
        ("a.srmodule", "Shadowrocket"),
        ("a.stoverride", "Stash"),
        ("a.conf", "Quantumult%20X"),
        ("a.snippet", "Quantumult%20X"),
        ("a.js", "Quantumult%20X"),
    ] {
        let url = format!("http://m.example/{file}?of=.plugin");
        assert_eq!(sent(None, &url), Some(app), "{file}");
    }
    assert_eq!(sent(None, "http://m.example/list.txt"), None);
    let surge = "http://m.example/a.sgmodule";
    assert_eq!(sent(Some("loon"), surge), Some("Loon"));
    assert_eq!(sent(Some("Mine/1"), surge), Some("Mine"));
}

#[tokio::test]
async fn a_module_is_downloaded_as_its_row_says() {
    let sent = Arc::new(Mutex::new(Vec::new()));
    let kept = sent.clone();
    let body = page(&[], b"#!name=M\n[Rule]\n");
    let net = net_through(serve_heads(move |_, head| {
        let agent = field(head, "user-agent").split('/').next().unwrap();
        kept.lock().unwrap().push(agent.to_owned());
        Some(body.clone())
    }));
    let core = FakeCore::answering(|_, params| view(params["text"].as_str().unwrap()));
    let app = App::new(&json!({}));
    let fetch = app.fetch(&core, &net);
    let row = json!({"id": 1, "url": "http://m.example/a.sgmodule"});
    let row = row.as_object().unwrap().clone();
    let mark = || async { Mark::start(&app.state, Item::Module(1)).await.unwrap() };
    fetch.new_module(&mark().await, row, None).await.unwrap();
    let (fetch, mark) = (&fetch, &mark);
    let update = |to, agent| async move { fetch.module(&mark().await, 1, to, agent).await };
    update(None, None).await.unwrap();
    update(None, Some(" Mine/1 ")).await.unwrap();
    update(None, None).await.unwrap();
    assert!(update(None, Some("Mine\r\nX: y")).await.is_err());
    assert_eq!(app.rows(&MITM_MODULES).await[0]["user_agent"], "Mine/1");
    let moved = Some("http://m.example/b.lpx");
    update(moved, Some("")).await.unwrap();

    assert_eq!(
        *sent.lock().unwrap(),
        ["Surge iOS", "Surge iOS", "Mine", "Mine", "Loon"]
    );
    assert_eq!(app.rows(&MITM_MODULES).await[0]["user_agent"], Json::Null);
}

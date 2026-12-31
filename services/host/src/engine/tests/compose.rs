use std::fs;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_config::read_document;
use concord_proto::ApiError;
use serde_json::{json, Value as Json};

use super::control::config_in;
use crate::engine::compose::Making;
use crate::fetch::LARGEST;
use crate::files::{module_entry, resolve, script_entry, FINAL_CONFIG};
use crate::making::Kept;
use crate::run::Composed;
use crate::settings::edits::Edits;
use crate::settings::Settings;
use crate::state::State;
use crate::tests::deep;
use crate::tests::fetch::{profile, App, FakeCore};
use crate::tests::updates::Site;
use crate::updates::no_core;

fn config(node: &str) -> String {
    format!(
        "listeners: [{{name: L, type: socks, port: 7}}]\nproxies: [{{name: {node}, type: direct}}, {{name: B, type: direct}}]\n\
         proxy-groups: [{{name: Auto, type: select, proxies: [B]}}]\n\
         rules: ['DOMAIN,a.example,Auto', 'DOMAIN,b.example,Auto', 'MATCH,Auto']\n"
    )
}

fn app(profiles: &[i64], current: Json) -> Arc<App> {
    let rows = profiles.iter().map(|id| {
        let mut row = profile("http://sub.example.org/");
        row["id"] = (*id).into();
        row["selected_map"] = json!({"Auto": id.to_string()});
        row
    });
    let app = App::new(&json!({"profiles": rows.collect::<Vec<_>>()}));
    fs::create_dir_all(app.home.path().join("profiles")).unwrap();
    for id in profiles {
        let file = app.home.path().join(format!("profiles/{id}.yaml"));
        fs::write(file, config(&format!("Node{id}"))).unwrap();
    }
    let edits = Edits::default().set("/currentProfileId", current);
    drop(app.state.run(|state| state.edit(edits)));
    Arc::new(app)
}

fn unasked(method: &str, _: &Json) -> Result<Json, ApiError> {
    panic!("the Core is asked for {method}")
}

async fn compose(app: &Arc<App>, core: Option<FakeCore>) -> Composed {
    compose_as(app, core, "credential").await.0
}

/// Also what is logged.
async fn compose_as(
    app: &Arc<App>,
    core: Option<FakeCore>,
    credential: &str,
) -> (Composed, Vec<String>) {
    let (composed, logged) = try_compose(&Site::of(app, core), credential).await;
    (composed.unwrap(), logged)
}

async fn try_compose(site: &Site, credential: &str) -> (Result<Composed, ApiError>, Vec<String>) {
    let logged = Mutex::new(vec![]);
    let making = Making {
        direct: false,
        now: site,
        credential,
        log: &|line| lock(&logged).push(line.to_owned()),
        last: &Kept::default(),
    };
    let composed = making.composed(&Settings::read(&json!({})), false).await;
    (composed, logged.into_inner().unwrap())
}

fn sent(composed: &Composed) -> Json {
    let params: Json = serde_json::from_str(&composed.apply_params).unwrap();
    params["source"].clone()
}

fn text_of(app: &App, composed: &Composed) -> String {
    config_in(&composed.apply_params, app.home.path())
}

async fn edit(app: &App, path: &str, value: impl Into<Json>) {
    let edits = Edits::default().set(path, value);
    app.state.run(|state| state.edit(edits)).await.unwrap();
}

#[tokio::test]
async fn the_current_profile_goes_with_its_picks_and_the_settings() {
    let app = app(&[1, 2], json!(2));
    let core = || Some(FakeCore::answering(unasked));
    let first = compose(&app, core()).await;
    assert_eq!(first.profile, Some(2));
    let sent = &sent(&first)["whole"];
    let text = text_of(&app, &first);
    assert!(text.contains("Node2") && !text.contains("Node1"), "{text}");
    assert_eq!(sent["selection"], json!({"Auto": "2"}));
    assert_eq!(sent["host"]["hostCredential"], "credential");
    assert_eq!(sent["options"]["skipCertVerify"], false);
    let expected = json!({
        "groups": 1, "proxies": 2, "rules": 3, "mitm": false,
    });
    assert_eq!(json!(first.summary), expected);
    for kind in ["proxies", "rules"] {
        let kept = app.home.path().join("profiles/providers/2").join(kind);
        assert!(kept.is_dir());
    }

    let made = first.made.unwrap();
    assert_eq!(made.sha256.len(), 64);
    let pick = |state: &mut _| crate::engine::saves::pick(state, 2, "Auto", "Other");
    app.state.change(pick).await.unwrap();
    let picked = compose(&app, core()).await;
    assert_eq!(picked.made.unwrap(), made, "the Core is told of a pick");

    let other = compose_as(&app, core(), "other").await.0;
    assert_ne!(other.made.unwrap(), made);
    let mut last = made;
    for (path, value) in [
        ("/appSettingProps/checkCertificate", json!(false)),
        ("/patchClashConfig/mode", json!("global")),
        ("/tailscale/enable", json!(true)),
        ("/tailscale/inbound", json!({"tcp": [22], "udp": [53]})),
        ("/tailscale/inbound", json!({"tcp": [22], "udp": []})),
    ] {
        edit(&app, path, value).await;
        let edited = compose(&app, core()).await.made.unwrap();
        assert_ne!(edited, last, "{path}");
        last = edited;
    }
}

#[tokio::test]
async fn another_text_of_a_module_is_another_config() {
    let app = Arc::new(App::new(&json!({
        "profiles": [profile("http://sub.example.org/")],
        "mitm_modules": [{
            "id": 7, "name": "7", "enabled": 1, "accepted": 1, "scripts": 0, "asks_consent": 0,
            "last_update_time": 1, "arguments": {}, "resources": {},
        }],
    })));
    edit(&app, "/currentProfileId", 1).await;
    edit(&app, "/patchClashConfig/mitm/enable", true).await;
    let entries = ["profiles/1.yaml".to_owned(), module_entry(7)];
    let [_, module] = entries.map(|entry| {
        let file = resolve(app.home.path(), &entry);
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&file, "proxies: []\n").unwrap();
        file
    });
    let mut made = vec![];
    for text in ["one", "two", "two"] {
        fs::write(&module, text).unwrap();
        let core = FakeCore::answering(unasked);
        made.push(compose(&app, Some(core)).await.made.unwrap());
    }
    assert_ne!(made[0], made[1]);
    assert_eq!(made[1], made[2]);
}

#[tokio::test]
async fn the_tun_takes_the_fake_addresses_the_config_gives_out() {
    let app = app(&[1], json!(1));
    for (mode, enable, ipv6, bypassed) in [
        ("fake-ip", true, true, ["10.128.0.0/9", "fd00::/8"]),
        ("Fake-IP", true, false, ["10.128.0.0/9", "fc00::/7"]),
        ("redir-host", true, true, ["10.0.0.0/8", "fc00::/7"]),
        ("fake-ip", false, true, ["10.0.0.0/8", "fc00::/7"]),
    ] {
        let dns = json!({
            "enable": enable, "ipv6": ipv6, "enhanced-mode": mode,
            "fake-ip-range": "10.0.0.1/9", "fake-ip-range6": "fc00::1/8",
            "nameserver": ["192.0.2.1"],
        });
        let file = app.home.path().join("profiles/1.yaml");
        fs::write(file, format!("dns: {dns}\n")).unwrap();
        let composed = compose(&app, Some(FakeCore::answering(unasked))).await;
        let made = read_document(text_of(&app, &composed).as_bytes()).unwrap();
        let ranges = made.root["tun"]["route-exclude-address"]
            .as_array()
            .unwrap();
        let ranges = ranges.iter().map(|range| range.as_str().unwrap());
        let found: Vec<_> = ranges
            .filter(|range| {
                ["10.", "fc", "fd"]
                    .iter()
                    .any(|start| range.starts_with(start))
            })
            .collect();
        assert_eq!(found, bypassed, "{mode} {enable} {ipv6}");
    }
}

/// Its profile takes a rule set that has no file.
fn custom() -> Arc<App> {
    let mut row = profile("");
    row["type"] = "custom".into();
    let app = App::new(&json!({
        "profiles": [row],
        "rules": [{
            "id": 1, "profile_id": 1, "rule_action": "RULE_SET", "rule_provider": "ads",
            "rule_target": "DIRECT", "no_resolve": 0, "src": 0,
        }],
        "clash_providers": [{
            "id": 1, "kind": "rule", "label": "ads", "url": "http://rules.example.org/",
            "behavior": "classical", "format": "yaml",
        }],
    }));
    let edits = Edits::default().set("/currentProfileId", 1);
    drop(app.state.run(|state| state.edit(edits)));
    Arc::new(app)
}

fn without_rule_sets() -> FakeCore {
    FakeCore::answering(|method, params| match method {
        "web.get" => Err(ApiError::internal("no route")),
        _ => unasked(method, params),
    })
}

#[tokio::test]
async fn a_rule_set_that_cannot_be_downloaded_is_tried_for_each_config() {
    let app = custom();
    for _ in 0..2 {
        let (composed, logged) = compose_as(&app, Some(without_rule_sets()), "").await;
        assert!(composed.made.is_ok());
        let told = logged
            .iter()
            .filter(|line| line.starts_with("rule set ads: "));
        assert_eq!(told.count(), 1, "{logged:?}");
    }
}

#[tokio::test]
async fn a_file_in_the_way_of_a_config_is_told_and_of_a_directory_logged() {
    let app = custom();
    let profiles = app.home.path().join("profiles");
    fs::create_dir_all(&profiles).unwrap();
    fs::write(profiles.join("providers"), "").unwrap();
    let (composed, logged) = compose_as(&app, Some(without_rule_sets()), "").await;
    assert!(composed.made.is_ok(), "{:?}", composed.made);
    assert_eq!(logged.len(), 2, "{logged:?}");

    let _ = fs::remove_dir_all(profiles.join("sources"));
    fs::write(profiles.join("sources"), "").unwrap();
    let composed = compose(&app, Some(without_rule_sets())).await;
    let reason = composed.made.as_ref().unwrap_err();
    assert_eq!(sent(&composed)["fallback"]["reason"], reason.message);
}

#[tokio::test]
async fn a_missing_file_is_downloaded_first() {
    for fails in [false, true] {
        let app = app(&[1], json!(1));
        let file = app.home.path().join("profiles/1.yaml");
        fs::remove_file(&file).unwrap();
        let core = FakeCore::answering(move |method, _| {
            assert_eq!(method, "web.get");
            match fails {
                true => Err(ApiError::internal("no route")),
                false => Ok("proxies: []\n".into()),
            }
        });
        let composed = compose(&app, Some(core)).await;
        assert_eq!(file.exists(), !fails);
        assert_eq!(composed.download_failed.is_some(), fails);
        assert_eq!(composed.made.is_ok(), !fails);
    }
}

#[tokio::test]
async fn the_first_profile_takes_the_place_of_one_that_is_gone_or_unreadable() {
    let core = || Some(FakeCore::answering(unasked));
    let moved = app(&[4, 3], json!(9));
    assert_eq!(compose(&moved, core()).await.profile, Some(3));
    let settings = moved.state.run(|state| Ok(state.settings())).await;
    assert_eq!(settings.unwrap().current_profile(), Some(3));

    let unreadable = app(&[1, 2, 3], json!(3));
    let later = |state: &mut State| {
        let sql = "UPDATE profiles SET type = 'tomorrow' WHERE id IN (1, 3)";
        Ok(state.database.conn.execute_batch(sql)?)
    };
    unreadable.state.change(later).await.unwrap();
    let composed = compose(&unreadable, core()).await;
    assert_eq!(composed.profile, Some(2));
    assert!(text_of(&unreadable, &composed).contains("Node2"));
    assert_eq!(composed.left_out.ignored_inbounds, 1);

    for (rows, current) in [(vec![], json!(9)), (vec![1], Json::Null)] {
        let app = app(&rows, current);
        let none = compose(&app, core()).await;
        assert_eq!(none.profile, None);
        assert!(!text_of(&app, &none).contains("Node"));
        assert_eq!(sent(&none)["whole"]["selection"], json!({}));
    }
}

#[tokio::test]
async fn a_config_that_cannot_be_made_is_told_to_the_core() {
    let app = app(&[1], json!(1));
    let [source, made] = ["profiles/1.yaml", FINAL_CONFIG].map(|file| app.home.path().join(file));
    let core = || Some(FakeCore::answering(unasked));
    compose(&app, core()).await.made.unwrap();
    fs::write(
        &source,
        "proxy-groups: [{name: G, type: select, proxies: [gone]}]\n",
    )
    .unwrap();
    let refused = compose(&app, core()).await;
    let reason = refused.made.as_ref().unwrap_err();
    assert!(reason.message.contains("gone"), "{reason}");
    assert_eq!(sent(&refused)["fallback"]["reason"], reason.message);
    assert!(!made.exists(), "no Core may run the one before");

    fs::write(&source, "proxies: []\n").unwrap();
    fs::create_dir(&made).unwrap();
    let failed = compose(&app, core()).await;
    let reason = sent(&failed)["fallback"]["reason"].clone();
    let reason = reason.as_str().unwrap();
    assert!(reason.starts_with("build profile: "), "{reason}");
    assert_eq!(failed.made, Err(ApiError::rejected(reason, false)));
    let sent = &sent(&failed)["fallback"];
    assert_eq!(sent["host"]["hostCredential"], "credential");
    assert!(sent.get("tailscaleInbound").is_none());

    let none = Site::of(&app, None);
    assert!(try_compose(&none, "credential").await.0.is_err());
    for fails in [true, false] {
        fs::remove_file(&source).unwrap();
        let site = Site::of(&app, None);
        let core = site.core.clone();
        let goes = FakeCore::answering(move |_, _| {
            lock(&core).take();
            match fails {
                true => Err(no_core()),
                false => Ok(config("A").into()),
            }
        });
        *lock(&site.core) = Some(goes);
        let composed = try_compose(&site, "credential").await.0;
        assert!(composed.is_err(), "the config is not what failed");
        fs::write(&source, "").unwrap();
    }
}

fn scripted(app: &App, script: &str) {
    let file = resolve(app.home.path(), &script_entry(1));
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, script).unwrap();
}

async fn with_script() -> Arc<App> {
    let app = app(&[1], json!(1));
    let sql = "UPDATE profiles SET extend_type = 'script', script_id = 1;
        INSERT INTO scripts (id, label, last_update_time) VALUES (1, 'a', 1)";
    let add = |state: &mut State| Ok(state.database.conn.execute_batch(sql)?);
    app.state.change(add).await.unwrap();
    app
}

#[tokio::test]
async fn a_script_runs_once_for_a_config_whose_routes_follow_from_its_output() {
    for keeps_output in [true, false] {
        let app = with_script().await;
        edit(&app, "/networkProps/bypassPrivateRoute", true).await;
        let dns = json!({
            "enable": true, "enhanced-mode": "fake-ip", "fake-ip-range": "10.0.0.1/9",
            "nameserver": ["192.0.2.1"],
        });
        let script = format!(
            "function main(config) {{ console.log('ran'); config.dns = {dns}; return config; }}"
        );
        scripted(&app, &script);
        if !keeps_output {
            fs::write(app.home.path().join("cache"), "").unwrap();
        }
        let core = || Some(FakeCore::answering(unasked));
        for is_first in [true, false] {
            let (composed, logged) = compose_as(&app, core(), "").await;
            let text = text_of(&app, &composed);
            assert!(text.contains("10.128.0.0/9"), "{text}");
            let ran = logged.iter().filter(|line| line.ends_with("ran")).count();
            let runs = is_first || !keeps_output;
            assert_eq!(ran, usize::from(runs), "{logged:?}");
        }
    }
}

#[tokio::test]
async fn what_would_take_the_app_down_is_only_refused() {
    let app = with_script().await;
    let source = app.home.path().join("profiles/1.yaml");
    let nested = |open: &str, close: &str| {
        format!(
            "proxies: {}x{}\n",
            open.repeat(100_000),
            close.repeat(100_000)
        )
    };
    let laughs = (1..40).map(|level| {
        let last = format!("*a{}", level - 1);
        format!("a{level}: &a{level} [{}]\n", [last.as_str(); 10].join(", "))
    });
    let laughs = format!("a0: &a0 [x]\n{}", laughs.collect::<String>());
    let keeps = "function main(config) { return config; }";
    let deep_output =
        "function main() { let a = []; for (let i = 0; i < 1e5; i++) a = [a]; return {a}; }";
    for (what, text, script) in [
        ("nested lists", nested("[", "]"), keeps),
        ("nested maps", nested("{a: ", "}"), keeps),
        ("aliases that grow", laughs, keeps),
        ("aliases that nest", deep(20_000, 1), keeps),
        (
            "a script without end",
            config("A"),
            "function main() { for (;;) {} }",
        ),
        (
            "a script that fills the memory",
            config("A"),
            "function main() { const a = []; for (;;) a.push('x'.repeat(1 << 20) + a.length); }",
        ),
        (
            "a script without end of calls",
            config("A"),
            "function main(config) { return main(config); }",
        ),
        ("a deep output", config("A"), deep_output),
        ("no object", config("A"), "function main() { return 1; }"),
        (
            "what is thrown",
            config("A"),
            "function main() { throw null; }",
        ),
    ] {
        fs::write(&source, text).unwrap();
        scripted(&app, script);
        is_refused(&app, what).await;
    }
    scripted(&app, keeps);
    let file = fs::File::create(&source).unwrap();
    file.set_len(LARGEST + 1).unwrap();
    let why = is_refused(&app, "a large one").await;
    assert!(why.contains("larger than 128 MiB"), "{why}");
}

async fn is_refused(app: &Arc<App>, what: &str) -> String {
    let composed = compose(app, Some(FakeCore::answering(unasked))).await;
    let error = composed.made.as_ref().expect_err(what);
    assert_eq!(error.data.kind(), "rejected", "{what}: {error}");
    assert_eq!(sent(&composed)["fallback"]["reason"], error.message);
    assert!(!app.home.path().join(FINAL_CONFIG).exists(), "{what}");
    eprintln!("{what}: {error}");
    error.message.clone()
}

#[tokio::test]
async fn aliases_as_deep_as_are_taken_leave_the_app() {
    let app = with_script().await;
    let source = app.home.path().join("profiles/1.yaml");
    let copies = "function main(config) { return config; }";
    for (levels, script, refused) in [
        (1, "", None),
        (2, "", Some("too deep")),
        (1, copies, Some("the script: ")),
    ] {
        let node = format!("proxies: [{{name: A, type: direct, deep: *a{levels}}}]\n");
        fs::write(&source, deep(levels, 240) + &node).unwrap();
        scripted(&app, script);
        let composed = compose(&app, Some(FakeCore::answering(unasked))).await;
        let error = composed.made.err().map(|error| error.message);
        let as_told = match refused {
            Some(part) => error.as_ref().is_some_and(|error| error.contains(part)),
            None => error.is_none(),
        };
        assert!(as_told, "{levels} {script}: {error:?}");
    }
}

#[tokio::test]
async fn peers_are_not_led_to_where_the_config_has_the_core_listen() {
    let mut row = profile("http://sub.example.org/");
    row["trust_inbounds"] = 1.into();
    let app = Arc::new(App::new(&json!({"profiles": [row]})));
    fs::create_dir_all(app.home.path().join("profiles")).unwrap();
    let text = "listeners: [{name: L, type: socks, port: 9300}]\n\
                tunnels: ['tcp,127.0.0.1:9301,192.0.2.1:53']\nproxies: []\n";
    fs::write(app.home.path().join("profiles/1.yaml"), text).unwrap();
    for (path, value) in [
        ("/currentProfileId", json!(1)),
        ("/tailscale/enable", json!(true)),
        ("/mcp/enable", json!(true)),
        ("/mcp/allowTailscale", json!(true)),
        ("/patchClashConfig/socks-port", json!(9302)),
    ] {
        edit(&app, path, value).await;
    }
    for (port, tcp) in [
        (9191, json!([9191])),
        (9300, json!([])),
        (9301, json!([])),
        (9302, json!([])),
    ] {
        edit(&app, "/mcp/port", port).await;
        let composed = compose(&app, Some(FakeCore::answering(unasked))).await;
        assert!(text_of(&app, &composed).contains("9300"));
        let table = &sent(&composed)["whole"]["tailscaleInbound"];
        assert_eq!(table["tcp"], tcp, "{port}");
    }
}

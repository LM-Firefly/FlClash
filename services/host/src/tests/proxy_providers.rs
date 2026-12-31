use std::fs;
use std::sync::{Arc, Mutex};

use concord_config::{load_str, LoadOptions, Profile};
use serde_json::{json, Value as Json};

use super::commands::{custom, node, App};
use super::fetch::profile;
use super::{at, golden, open_state, samples};
use crate::making;
use crate::proxy_providers::{listed, written};
use crate::recipe::{texts, HostFacts, Setup};
use crate::restore::{self, Restore, Source};
use crate::settings::Settings;

/// The app reads the same samples.
#[test]
fn providers_are_listed_as_the_app_lists_them() {
    for case in golden("proxy_providers").as_array().unwrap() {
        let groups = case["groups"].as_array().unwrap();
        let uses = groups.iter().flat_map(|group| texts(&group["use"]));
        let configs: Vec<_> = texts(&case["configs"]).collect();
        let written = written(&case["entries"], groups);
        let found: Vec<_> = listed(&case["entries"], uses)
            .iter()
            .map(|provider| {
                json!({
                    "name": provider.name,
                    "source": provider.source,
                    "used": written.contains(provider),
                    "valid": configs.contains(&provider.source),
                })
            })
            .collect();
        assert_eq!(Json::from(found), case["listed"], "{}", case["name"]);
    }
}

fn as_core_reads(profile: &Profile) -> Vec<String> {
    let nodes = ["HK", "expired"].map(|name| {
        let node = json!({"name": name, "type": "ss"});
        node.as_object().unwrap().clone()
    });
    let providers = profile.proxy_providers.iter().map(|provider| {
        let taken = provider.select_proxies(nodes.to_vec()).unwrap();
        let names: Vec<_> = taken.iter().map(|node| &node["name"]).collect();
        format!("{} {names:?} {:?}", provider.name, provider.health_check)
    });
    let mut declared: Vec<_> = providers.collect();
    declared.sort();
    let groups = profile.groups.iter().map(|group| {
        let mut positions: Vec<_> = group.use_position.iter().collect();
        positions.sort();
        format!(
            "{} {:?} {:?} {positions:?} {} {}",
            group.name, group.proxies, group.use_providers, group.include_all_proxies, group.filter
        )
    });
    declared.extend(groups);
    declared
}

/// What the app sends for `custom_import.yaml`, as `custom_import_test.dart`
/// holds it to. The config made of it is to read as that file does.
#[test]
fn an_import_reaches_the_core_with_every_provider_and_proxy_of_the_file() -> crate::Result<()> {
    let mine = json!({
        "id": 1, "type": "custom", "label": "Mine", "url": "", "extend_type": "standard",
        "exit_targets": {}, "auto_update_duration_millis": 0, "auto_update": 0,
        "trust_inbounds": 0, "selected_map": {}, "unfold_set": [],
    });
    let mut app = App::holding(&json!({"profiles": [mine]}));
    let mut import = golden("custom_import");
    import["profile"] = 1.into();
    let mut ids = 100..;
    for table in ["groups", "rules", "subscriptions"] {
        for row in import[table].as_array_mut().unwrap() {
            row["id"] = ids.next().into();
        }
    }
    for (row, id) in import["proxies"]
        .as_array_mut()
        .unwrap()
        .iter_mut()
        .zip(200..)
    {
        row["id"] = id.into();
    }
    app.call("profiles.import", &import).unwrap();
    let settings = Settings::read(&json!({}));
    let setup = Setup::read(&app.state.database.conn, settings, Some(1))?;
    let host = HostFacts {
        home: app.home.path().into(),
        os: "linux".into(),
        developer_build: false,
        user_agent: "FlClash-Test".into(),
        hostname: "device".into(),
        language: "en-US".into(),
        system_version: String::new(),
        build: String::new(),
        writes: Default::default(),
    };
    let source = setup.source(&host, None)?;
    let recipe = setup.recipe(&host, true, source);
    let (_, made) = making::config(&host, &recipe, &Mutex::default(), |files, _| files.text());
    let read = |text: &str| load_str(text, &LoadOptions::default()).unwrap();
    let file = read(&fs::read_to_string(samples("custom_import.yaml")).unwrap());
    let read_file = as_core_reads(&file);
    assert_eq!(read_file.len(), 12, "{read_file:?}");
    assert!(
        read_file[0].starts_with(r#"Four [String("[Four] HK")]"#),
        "{read_file:?}"
    );
    let made = read(&String::from_utf8(made.unwrap()).unwrap());
    assert_eq!(as_core_reads(&made), read_file);
    let [made_dns, dns] = [&made.dns, &file.dns].map(|dns| format!("{dns:?}"));
    assert_eq!(made_dns.replace("%20", " "), dns);
    let [made_sniffer, sniffer] = [made.sniffer, file.sniffer].map(|mut sniffer| {
        sniffer.sniff.sort_by_key(|entry| entry.protocol as u8);
        sniffer
    });
    assert_eq!(made_sniffer, sniffer);
    assert_eq!(made.ntp, file.ntp);
    Ok(())
}

fn row(app: &App, table: &str, id: i64) -> Json {
    let rows = app.contents()[table].as_array().unwrap().clone();
    let found = rows.into_iter().find(|row| row["id"] == id);
    found.unwrap_or_else(|| panic!("no {table} {id}"))
}

fn entries(app: &App, profile: i64) -> Json {
    row(app, "profiles", profile)["overrides"]["proxy-providers"].clone()
}

fn used(app: &App, group: i64) -> Json {
    row(app, "proxy_groups", group)["use"].clone()
}

fn save(app: &mut App, from: Option<&str>, name: &str, source: &str, options: Json) {
    let params = json!({
        "profile": 2, "from": from, "name": name, "source": source, "options": options,
    });
    app.call("proxy_providers.save", &params).unwrap();
}

fn relabel(app: &mut App, id: i64, label: &str) {
    let params = json!({"id": id, "set": {"label": label}});
    app.call("profiles.update", &params).unwrap();
}

fn group_update(app: &mut App, id: i64, set: Json) {
    let params = json!({"id": id, "set": set});
    app.call("groups.update", &params).unwrap();
}

fn named(name: &str) -> Json {
    json!({"profile": 2, "name": name})
}

#[test]
fn a_renamed_provider_keeps_its_place_wherever_it_is_named() {
    let mut app = App::seeded();
    save(
        &mut app,
        Some("Airport"),
        "Air HK",
        "Airport",
        json!({"filter": "HK"}),
    );
    let kept = entries(&app, 2);
    let names: Vec<_> = kept.as_object().unwrap().keys().collect();
    assert_eq!(names, ["Air HK", "Local"]);
    assert_eq!(kept["Air HK"], json!({"source": "Airport", "filter": "HK"}));
    assert_eq!(used(&app, 21), json!(["Air HK", "Local"]));
    assert_eq!(
        row(&app, "proxy_groups", 21)["definition"]["use-position"],
        json!({"Air HK": 1})
    );
    assert_eq!(used(&app, 24), json!(["Airport", "Local"]));
}

#[test]
fn a_provider_is_refused_a_name_it_cannot_have() {
    let mut app = App::seeded();
    let cases = [
        (Some("Airport"), "  ", "invalid"),
        (Some("Airport"), "default", "name_reserved"),
        (Some("Airport"), " Local ", "name_taken"),
        (None, "Airport", "name_taken"),
        (None, "Auto", "name_of_group"),
    ];
    let before = app.contents();
    for (from, name, expected) in cases {
        let params = json!({
            "profile": 2, "from": from, "name": name, "source": "Local", "options": {},
        });
        let error = app.call("proxy_providers.save", &params).unwrap_err();
        let error = format!("{error:?}");
        assert!(
            expected == "invalid" || error.contains(expected),
            "{name}: {error}"
        );
    }
    assert_eq!(app.contents(), before);
}

#[test]
fn options_an_earlier_version_left_give_way_to_a_new_provider() {
    let mut app = App::seeded();
    let left = json!({"id": 2, "set": {"overrides/proxy-providers/Old": {"filter": "x"}}});
    app.call("profiles.update", &left).unwrap();
    let params = json!({
        "profile": 2, "from": null, "name": "Old", "source": "Local", "options": {},
    });
    app.call("proxy_providers.save", &params).unwrap();
    assert_eq!(entries(&app, 2)["Old"], json!({"source": "Local"}));
}

#[test]
fn a_provider_no_group_uses_any_more_stays_with_its_options() {
    let mut app = App::seeded();
    group_update(&mut app, 21, json!({"use": ["Airport"]}));
    group_update(&mut app, 23, json!({"use": []}));
    let local = &entries(&app, 2)["Local"];
    assert_eq!([&local["filter"], &local["source"]], ["JP", "Local"]);
    assert_eq!(entries(&app, 3), json!({}));
}

#[test]
fn a_deleted_provider_leaves_no_group_naming_it() {
    let mut app = App::seeded();
    app.call("proxy_providers.delete", &named("Local")).unwrap();
    assert_eq!(used(&app, 21), json!(["Airport"]));
    assert_eq!(used(&app, 23), json!([]));
    assert_eq!(entries(&app, 2).as_object().unwrap().len(), 1);
    assert_eq!(used(&app, 24), json!(["Airport", "Local"]));
}

#[test]
fn a_group_that_takes_all_keeps_what_the_deleted_groups_used() {
    let mut app = App::seeded();
    group_update(
        &mut app,
        22,
        json!({"proxies": [], "definition/include-all-providers": true}),
    );
    let going = json!({"profile": 2, "ids": [21, 23]});
    app.call("groups.delete", &going).unwrap();
    assert_eq!(entries(&app, 2).as_object().unwrap().len(), 2);
    assert_eq!(row(&app, "proxy_groups", 22)["id"], 22);
}

#[test]
fn a_provider_whose_profile_is_gone_provides_nothing_to_a_group_that_takes_all() {
    let mut app = App::seeded();
    save(&mut app, None, "Old", "Gone", json!({}));
    group_update(
        &mut app,
        22,
        json!({"proxies": ["Auto"], "definition/include-all-providers": true}),
    );
    let going = json!({"profile": 2, "ids": [21]});
    app.call("proxy_providers.delete", &named("Local")).unwrap();
    app.call("proxy_providers.delete", &named("Airport"))
        .unwrap();
    app.call("groups.delete", &going).unwrap();
    let groups = app.contents()["proxy_groups"].as_array().unwrap().clone();
    assert!(groups.iter().all(|group| group["id"] != 22));
}

#[test]
fn a_relabelled_profile_takes_its_providers_along() {
    let mut app = App::seeded();
    save(&mut app, None, "Air JP", "Airport", json!({}));
    relabel(&mut app, 1, "Air");
    let kept = entries(&app, 2);
    let names: Vec<_> = kept.as_object().unwrap().keys().collect();
    assert_eq!(names, ["Air", "Local", "Air JP"]);
    assert_eq!(kept["Air JP"]["source"], "Air");
    assert_eq!(used(&app, 21), json!(["Air", "Local"]));
    assert_eq!(
        row(&app, "proxy_groups", 21)["definition"]["use-position"],
        json!({"Air": 1})
    );
    assert_eq!(used(&app, 24), json!(["Air", "Local"]));
}

#[test]
fn a_relabelled_profile_keeps_a_name_another_provider_has() {
    let mut app = App::seeded();
    save(&mut app, None, "B", "Local", json!({}));
    relabel(&mut app, 1, "B");
    assert_eq!(entries(&app, 2)["Airport"]["source"], "B");
    assert_eq!(entries(&app, 2)["B"], json!({"source": "Local"}));
    assert_eq!(used(&app, 21), json!(["Airport", "Local"]));
    assert_eq!(used(&app, 24), json!(["B", "Local"]));
}

#[test]
fn a_provider_named_as_a_profile_it_takes_nothing_from_stays() {
    let mut app = App::seeded();
    save(&mut app, Some("Airport"), "Airport", "Local", json!({}));
    save(&mut app, None, "Own", "Airport", json!({}));
    relabel(&mut app, 1, "Air");
    assert_eq!(entries(&app, 2)["Airport"], json!({"source": "Local"}));
    assert_eq!(entries(&app, 2)["Own"], json!({"source": "Air"}));
    assert_eq!(used(&app, 21), json!(["Airport", "Local"]));
}

pub(super) fn host(app: &App) -> HostFacts {
    HostFacts {
        home: app.home.path().into(),
        os: "macos".into(),
        developer_build: true,
        user_agent: "FlClash-Test".into(),
        hostname: "device".into(),
        language: "en-US".into(),
        system_version: String::new(),
        build: String::new(),
        writes: Default::default(),
    }
}

/// The custom profile 2's `proxy-providers`, as its config declares them.
fn declared(app: &App) -> (Setup, Json) {
    let settings = Settings::read(&json!({}));
    let setup = Setup::read(&app.state.database.conn, settings, Some(2)).unwrap();
    let host = host(app);
    let source = setup.source(&host, None).unwrap();
    let path = setup.recipe(&host, false, source).compose(&[])["source"]["path"].clone();
    let text = fs::read(path.as_str().unwrap()).unwrap();
    let written = concord_config::read_document(&text).unwrap().root;
    let written = serde_json::to_value(written).unwrap();
    (setup, written["proxy-providers"].clone())
}

#[test]
fn a_config_declares_only_what_its_groups_take() {
    let mut app = App::seeded();
    save(&mut app, None, "Air JP", "Airport", json!({"filter": "JP"}));
    let (setup, providers) = declared(&app);
    let names: Vec<_> = providers.as_object().unwrap().keys().collect();
    assert_eq!(names, ["Airport", "Local"]);
    assert!(setup.takes_nodes_of(1));
    let users = app
        .ask("groups.users", &json!({"name": "Airport"}))
        .unwrap();
    assert_eq!(users, json!([2, 3]));

    group_update(
        &mut app,
        22,
        json!({"definition/include-all-providers": true}),
    );
    let (_, providers) = declared(&app);
    let names: Vec<_> = providers.as_object().unwrap().keys().collect();
    assert_eq!(names, ["Airport", "Air JP", "Local"]);
    assert_eq!(providers["Airport"]["filter"], "HK");
    assert_eq!(providers["Air JP"]["filter"], "JP");
    assert_eq!(providers["Airport"]["path"], providers["Air JP"]["path"]);
    assert_eq!(providers["Air JP"].get("source"), None);
}

#[test]
fn a_provider_whose_profile_is_gone_is_left_out() {
    let mut app = App::seeded();
    save(&mut app, Some("Airport"), "Airport", "Gone", json!({}));
    let (setup, providers) = declared(&app);
    let names: Vec<_> = providers.as_object().unwrap().keys().collect();
    assert_eq!(names, ["Local"]);
    assert!(!setup.takes_nodes_of(1));
}

#[test]
fn a_provider_the_core_would_refuse_goes_by_another_name_in_the_config_alone() {
    let mut rows = custom(1, 21, &json!({}));
    rows["custom_proxies"] = json!([node(11, "HK", 1)]);
    for (id, label) in [(2, "Pick"), (3, "default"), (4, "Local")] {
        let mut subscription = profile("https://a.example");
        subscription["id"] = id.into();
        subscription["label"] = label.into();
        rows["profiles"].as_array_mut().unwrap().push(subscription);
    }
    let group = &mut rows["proxy_groups"][0];
    group["use"] = json!(["Pick", "default", "Local"]);
    group["definition"] = json!({"use-position": {"Pick": 0}});
    let app = App::holding(&rows);
    let before = app.contents();
    let profile = app.loaded(1);
    let group = &profile.groups[0];
    assert_eq!(group.name, "Pick");
    assert_eq!(group.use_providers, ["Pick(1)", "default(1)", "Local"]);
    assert_eq!(group.use_position.get("Pick(1)"), Some(&0));
    let mut declared: Vec<_> = profile.proxy_providers.iter().map(|it| &it.name).collect();
    declared.sort();
    assert_eq!(declared, ["Local", "Pick(1)", "default(1)"]);
    assert_eq!(app.contents(), before);
}

#[test]
fn a_backup_brings_back_what_each_provider_takes() {
    let mut app = App::seeded();
    save(&mut app, None, "Air JP", "Airport", json!({"filter": "JP"}));
    let kept = entries(&app, 2);
    let home = tempfile::tempdir().unwrap();
    let staging = home.path().join("temp/staging");
    fs::create_dir_all(&staging).unwrap();
    let copy = staging.join("database.sqlite");
    let conn = &app.state.database.conn;
    conn.execute("VACUUM INTO ?", [copy.to_str().unwrap()])
        .unwrap();
    fs::write(staging.join("config.json"), r#"{"version": 1}"#).unwrap();
    let mut state = open_state(&at(home.path()), Arc::default()).unwrap();
    let backup = Restore {
        from: "temp/staging".into(),
        source: Source::Archive { all: true },
        settings: None,
    };
    restore::run(&mut state, backup).unwrap();
    let sql = "SELECT overrides FROM profiles WHERE id = 2";
    let restored: String = state
        .database
        .conn
        .query_row(sql, [], |row| row.get(0))
        .unwrap();
    let restored: Json = serde_json::from_str(&restored).unwrap();
    assert_eq!(restored["proxy-providers"], kept);
}

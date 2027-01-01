use std::fs;

use concord_config::{load_str, LoadOptions, Profile};
use serde_json::{json, Value as Json};

use super::commands::App;
use super::golden;
use crate::recipe::{HostFacts, Setup};
use crate::settings::Settings;

fn with(sql: &str) -> App {
    let app = App::seeded();
    app.state.database.conn.execute_batch(sql).unwrap();
    app
}

fn row(contents: &Json, table: &str, id: i64) -> Json {
    let rows = contents[table].as_array().into_iter().flatten();
    let mut found = rows.filter(|row| row["id"] == id);
    found.next().cloned().unwrap_or_default()
}

fn ids(contents: &Json, table: &str, profile: i64) -> Vec<i64> {
    let rows = contents[table].as_array().into_iter().flatten();
    let of_profile = rows.filter(|row| row["profile_id"] == profile);
    of_profile.map(|row| row["id"].as_i64().unwrap()).collect()
}

fn delete(app: &mut App, ids: &[i64]) -> Json {
    let groups = json!({"profile": 2, "ids": ids});
    app.call("groups.delete", &groups).unwrap();
    app.contents()
}

fn loaded(app: &App) -> Profile {
    let conn = &app.state.database.conn;
    let setup = Setup::read(conn, Settings::read(&json!({})), Some(2)).unwrap();
    let host = HostFacts {
        home: app.home.path().into(),
        os: "macos".into(),
        developer_build: false,
        user_agent: String::new(),
        hostname: String::new(),
        language: "en".into(),
        system_version: String::new(),
        build: String::new(),
        writes: Default::default(),
    };
    let source = setup.source(&host, None).unwrap();
    let recipe = setup.recipe(&host, false, source).compose(&[]);
    let text = fs::read_to_string(recipe["source"]["path"].as_str().unwrap()).unwrap();
    load_str(&text, &LoadOptions::default()).unwrap_or_else(|error| panic!("{error}\n{text}"))
}

#[test]
fn all_that_names_a_group_goes_with_it_and_the_rest_stays() {
    let mut app = App::seeded();
    let after = delete(&mut app, &[21]);
    let seed = golden("seed");
    let dns = json!(["https://dns.example/q", "tls://1.1.1.1#h3=true"]);

    assert_eq!(ids(&after, "proxy_groups", 2), [22, 23]);
    assert_eq!(ids(&after, "rules", 2), [32]);
    let mut proxy = row(&seed, "proxy_groups", 22);
    proxy["proxies"] = json!(["DIRECT"]);
    proxy["definition"] = json!({});
    assert_eq!(row(&after, "proxy_groups", 22), proxy);
    let dialers = json!([{"profile_id": 3, "proxy_id": 51, "target": "Auto"}]);
    assert_eq!(after["proxy_dialers"], dialers);

    let mut profile = row(&seed, "profiles", 2);
    profile["current_group_name"] = Json::Null;
    profile["exit_targets"] = json!({});
    profile["selected_map"] = json!({"Media": "Auto"});
    profile["unfold_set"] = json!(["Proxy"]);
    let overrides = profile["overrides"].as_object_mut().unwrap();
    overrides.remove("tailscale-dialer-proxy");
    overrides["ntp"]
        .as_object_mut()
        .unwrap()
        .remove("dialer-proxy");
    overrides["dns"]["nameserver"] = dns;
    overrides["dns"]["nameserver-policy"]["+.example.org"] = "1.1.1.1, 8.8.8.8".into();
    for name in ["Airport", "Local"] {
        overrides["proxy-providers"][name]["source"] = name.into();
    }
    assert_eq!(row(&after, "profiles", 2), profile);
    for table in ["custom_proxies", "clash_providers"] {
        assert_eq!(after[table], seed[table], "{table}");
    }
    assert_eq!(row(&after, "profiles", 3), row(&seed, "profiles", 3));
    loaded(&app);
}

#[test]
fn a_group_nothing_names_goes_alone() {
    let mut app = App::seeded();
    let after = delete(&mut app, &[23]);
    let seed = golden("seed");
    assert_eq!(ids(&after, "proxy_groups", 2), [21, 22]);
    assert_eq!(ids(&after, "rules", 2), ids(&seed, "rules", 2));
    assert_eq!(after["proxy_dialers"], seed["proxy_dialers"]);
}

#[test]
fn groups_left_with_no_member_go_layer_by_layer() {
    let mut app = with(
        r#"UPDATE proxy_groups SET proxies = '["Auto"]', definition = '{}' WHERE id = 22;
           UPDATE proxy_groups SET proxies = '["Proxy"]', "use" = NULL WHERE id = 23;
           UPDATE rules SET rule_target = 'Media' WHERE id = 33"#,
    );
    let after = delete(&mut app, &[21]);
    assert_eq!(ids(&after, "proxy_groups", 2), Vec::<i64>::new());
    assert_eq!(ids(&after, "rules", 2), [32]);
    assert_eq!(row(&after, "profiles", 2)["selected_map"], json!({}));
    loaded(&app);
}

#[test]
fn groups_deleted_together_leave_the_others() {
    let mut app = App::seeded();
    let after = delete(&mut app, &[21, 22]);
    assert_eq!(ids(&after, "proxy_groups", 2), [23]);
    loaded(&app);
}

#[test]
fn the_dialer_of_the_clock_goes() {
    let mut app = with(
        r#"UPDATE profiles SET overrides = '{"ntp": {"dialer-proxy": "Auto"},
               "ntp-override-keys": ["dialer-proxy"]}' WHERE id = 2"#,
    );
    let after = delete(&mut app, &[21]);
    assert_eq!(row(&after, "profiles", 2)["overrides"]["ntp"], json!({}));
}

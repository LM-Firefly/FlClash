use std::fs;

use concord_proto::types::{FindProcessMode, GeneralState, LogLevel, TunnelMode};
use serde_json::{json, Value as Json};

use super::sources::made_in;
use crate::engine::saves;
use crate::run::status::{Status, Way};
use crate::run::tests::core::general;
use crate::run::Write;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::tests::fetch::{profile, App};

fn app() -> App {
    let mut row = profile("");
    row["selected_map"] = json!({"Auto": "One", "Video": "Two"});
    App::new(&json!({"profiles": [row]}))
}

async fn pick(app: &App, group: &'static str, proxy: &'static str) -> String {
    let pick = move |state: &mut _| saves::pick(state, 1, group, proxy);
    app.state.change(pick).await.unwrap()
}

async fn undo(app: &App, profile: i64, picked: &'static str, before: &'static str) {
    let undo = move |state: &mut _| saves::undo_pick(state, profile, "Auto", picked, before);
    app.state.change(undo).await.unwrap();
}

async fn adopt(app: &App, changes: Vec<Write>) -> Option<u16> {
    adopt_in(app, Status::default(), changes).await
}

async fn adopt_in(app: &App, status: Status, changes: Vec<Write>) -> Option<u16> {
    let adopt = move |state: &mut _| saves::adopt(state, changes, &status, |_, _| false);
    app.state.change(adopt).await.unwrap()
}

async fn edit(app: &App, edits: Edits) {
    app.state.run(|state| state.edit(edits)).await.unwrap();
}

async fn picks(app: &App) -> Json {
    app.rows(&PROFILES).await[0]["selected_map"].clone()
}

async fn patch(app: &App) -> Json {
    let read = |state: &mut crate::state::State| Ok(state.settings().patch().json().clone());
    app.state.run(read).await.unwrap()
}

fn reported(state: GeneralState) -> Vec<Write> {
    vec![Write::General(Box::new(state))]
}

#[tokio::test]
async fn a_pick_answers_what_was_picked_before() {
    let app = app();
    assert_eq!(pick(&app, "Auto", "Three").await, "One");
    assert_eq!(pick(&app, "New", "Four").await, "");
    let expected = json!({"Auto": "Three", "Video": "Two", "New": "Four"});
    assert_eq!(picks(&app).await, expected);
    let gone = |state: &mut _| saves::pick(state, 2, "Auto", "Three");
    assert!(app.state.change(gone).await.is_err());
}

#[tokio::test]
async fn a_pick_takes_the_place_of_damaged_ones() {
    let mut row = profile("");
    row["selected_map"] = json!(["One"]);
    let app = App::new(&json!({"profiles": [row]}));
    undo(&app, 1, "One", "Two").await;
    assert_eq!(pick(&app, "Auto", "Three").await, "");
    assert_eq!(picks(&app).await, json!({"Auto": "Three"}));
}

#[tokio::test]
async fn only_the_pick_that_was_refused_is_undone() {
    let app = app();
    pick(&app, "Auto", "Three").await;
    undo(&app, 1, "Other", "One").await;
    assert_eq!(picks(&app).await["Auto"], "Three", "it was picked since");
    undo(&app, 2, "Three", "One").await;
    undo(&app, 1, "Three", "One").await;
    assert_eq!(picks(&app).await["Auto"], "One");
    undo(&app, 1, "One", "").await;
    assert_eq!(picks(&app).await, json!({"Video": "Two"}));
}

#[tokio::test]
async fn a_pick_whose_clearing_was_refused_is_back() {
    let app = app();
    assert_eq!(pick(&app, "Auto", "").await, "One");
    undo(&app, 1, "", "One").await;
    assert_eq!(picks(&app).await, json!({"Auto": "One", "Video": "Two"}));
}

#[tokio::test]
async fn what_the_core_changed_is_saved_at_once() {
    let app = app();
    let edits = Edits::default()
        .set("/currentProfileId", 1)
        .set("/appSettingProps/trafficStatistics", false);
    edit(&app, edits).await;
    let mut changes = reported(GeneralState {
        mode: TunnelMode::Global,
        log_level: LogLevel::Debug,
        allow_lan: true,
        mixed_port: 7999,
        find_process_mode: FindProcessMode::Off,
        ..general(1)
    });
    for profile in [2, 1] {
        changes.push(Write::Picks(made_in(profile, &[("Auto", "Three", 1)])));
    }
    assert_eq!(adopt(&app, changes).await, None);
    let patch = patch(&app).await;
    let expected = json!({
        "mode": "global", "log-level": "debug", "allow-lan": true, "mixed-port": 7999,
        "find-process-mode": "strict",
    });
    for (key, value) in expected.as_object().unwrap() {
        assert_eq!(patch[key], *value, "{key}");
    }
    assert_eq!(picks(&app).await["Auto"], "Three");
    let rows = app.rows(&PROFILES).await;
    assert_eq!(rows[0]["current_group_name"], "GLOBAL");
}

#[tokio::test]
async fn a_port_of_no_use_is_answered_and_not_saved() {
    let app = app();
    let state = GeneralState {
        mixed_port: 0,
        allow_lan: true,
        ..general(1)
    };
    assert_eq!(adopt(&app, reported(state)).await, Some(0));
    let patch = patch(&app).await;
    assert_eq!(patch["mixed-port"], 7890);
    assert_eq!(patch["allow-lan"], true);
}

#[tokio::test]
async fn what_is_not_the_users_own_setting_is_left() {
    let app = app();
    let overrides = "/patchClashConfig/general-override-keys";
    let edits = Edits::default()
        .set("/appSettingProps/trafficStatistics", true)
        .set("/patchClashConfig/find-process-mode", "strict")
        .set(overrides, json!(["ipv6"]));
    edit(&app, edits).await;
    let before = patch(&app).await;
    let state = GeneralState {
        find_process_mode: FindProcessMode::Always,
        ipv6: before["ipv6"] != true,
        tcp_concurrent: before["tcp-concurrent"] != true,
        ..general(1)
    };
    let expected = state.ipv6;
    adopt(&app, reported(state)).await;
    let patch = patch(&app).await;
    assert_eq!(patch["find-process-mode"], "strict");
    assert_eq!(patch["ipv6"], expected);
    assert_eq!(patch["tcp-concurrent"], before["tcp-concurrent"]);
}

#[tokio::test]
async fn a_pause_that_has_all_sent_direct_is_not_the_users_mode() {
    let direct = || {
        reported(GeneralState {
            mode: TunnelMode::Direct,
            ..general(1)
        })
    };
    let went = Way {
        direct: true,
        ..Way::default()
    };
    let on = Edits::default().set("/onDemand/enable", true);
    let (told, sent, may) = (
        Status {
            direct: true,
            ..Status::default()
        },
        Status {
            went,
            ..Status::default()
        },
        Status {
            stays_up: true,
            ..Status::default()
        },
    );
    let app = app();
    let mode = patch(&app).await["mode"].clone();
    assert_ne!(mode, "direct");
    for status in [told, sent] {
        adopt_in(&app, status, direct()).await;
        assert_eq!(
            patch(&app).await["mode"],
            mode,
            "on demand was just turned off"
        );
    }
    edit(&app, on).await;
    adopt_in(&app, may, direct()).await;
    assert_eq!(patch(&app).await["mode"], mode, "the pause is not told yet");
    adopt(&app, direct()).await;
    assert_eq!(patch(&app).await["mode"], "direct", "the user's own");
}

async fn collect(app: &App, profile: i64, picked: &[(&str, &str, u64)], own: &'static str) {
    collect_as(app, profile, picked, own, true).await;
}

async fn collect_as(
    app: &App,
    profile: i64,
    picked: &[(&str, &str, u64)],
    own: &'static str,
    waits: bool,
) {
    let header = app.home.path().join("accepted.json");
    fs::write(&header, json!(made_in(profile, picked)).to_string()).unwrap();
    let is_picking = move |_, group: &str| group == own;
    let collect = move |state: &mut _| saves::collect_saved(state, &header, is_picking, waits);
    app.state.change(collect).await.unwrap();
}

#[tokio::test]
async fn only_what_the_core_picked_since_is_taken() {
    let app = app();
    collect(&app, 1, &[("Auto", "Three", 4), ("Video", "", 5)], "").await;
    assert_eq!(picks(&app).await, json!({"Auto": "Three"}));
    // The node was renamed, and the group picked in, while no Core runs.
    pick(&app, "Auto", "Renamed").await;
    pick(&app, "Video", "Own").await;
    let picked = [("Auto", "Three", 4), ("Video", "", 5), ("New", "Six", 6)];
    collect(&app, 1, &picked, "").await;
    let expected = json!({"Auto": "Renamed", "Video": "Own", "New": "Six"});
    assert_eq!(picks(&app).await, expected);
    collect(&app, 2, &[("Auto", "Theirs", 9)], "").await;
    assert_eq!(picks(&app).await, expected);
    collect(&app, 1, &[("Auto", "Seven", 7)], "").await;
    assert_eq!(picks(&app).await["Auto"], "Seven");
}

#[tokio::test]
async fn a_group_the_app_is_picking_in_waits_for_it() {
    let picked = [
        ("New", "Six", 1),
        ("Auto", "Theirs", 2),
        ("Video", "Three", 3),
    ];
    let app = app();
    collect(&app, 1, &picked, "Auto").await;
    let expected = json!({"Auto": "One", "Video": "Two", "New": "Six"});
    assert_eq!(picks(&app).await, expected, "what is later waits too");
    pick(&app, "New", "Renamed").await;
    collect(&app, 1, &picked, "").await;
    let expected = json!({"Auto": "Theirs", "Video": "Three", "New": "Renamed"});
    assert_eq!(picks(&app).await, expected, "the app's was refused");

    let app = self::app();
    collect_as(&app, 1, &picked, "Auto", false).await;
    collect(&app, 1, &picked, "").await;
    let expected = json!({"Auto": "One", "Video": "Three", "New": "Six"});
    assert_eq!(picks(&app).await, expected, "no Core is there to have it");
}

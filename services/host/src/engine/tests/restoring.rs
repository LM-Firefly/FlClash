use std::fs;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::ApiError;
use serde_json::{json, Value as Json};
use tokio::time::sleep;

use super::control::{app_on, app_with, call_in, App};
use super::sources::{core_saved, made_in};
use crate::run::tests::core::{attach, general, until, Answer};
use crate::tests::commands::fill;
use crate::tests::fetch::profile;

/// Longer than an apply waits for the next one to be asked for.
const APPLIED: Duration = Duration::from_millis(2500);

fn profiles(proxy: &str) -> Json {
    let mut rows = [profile("http://sub.example.org/"), profile("")];
    rows[0]["selected_map"] = json!({"G": proxy});
    rows[1]["id"] = 2.into();
    json!({"profiles": rows})
}

/// The Core runs the first profile, with a pick of the old node.
async fn running() -> App {
    begun(app_with(&profiles("old"), true, || {}).await).await
}

async fn begun(app: App) -> App {
    app.write_profile(2, "proxies: [{name: Second, type: direct}]\n");
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app.applied().await;
    app
}

async fn restore(app: &App, config: &str, rows: &Json) -> Result<Json, ApiError> {
    let staging = app.base.app.home.path().join("temp/staging");
    let _ = fs::remove_dir_all(&staging);
    fs::create_dir_all(&staging).unwrap();
    fs::write(staging.join("config.json"), config).unwrap();
    fill(&staging, rows);
    let source = json!({"archive": {"all": true}});
    let restore = json!({"from": "temp/staging", "source": source});
    app.answer("state.restore", restore).await
}

async fn dashboard_picks(app: &App, seq: u64, proxy: &str) {
    let picks = made_in(1, &[("G", proxy, seq)]);
    let change = json!({"type": "selected", "group": "G", "proxy": proxy, "picks": picks});
    let event = json!({
        "type": "stateChanged", "seq": seq, "origin": "controller", "change": change,
    });
    app.core.event("events.watch", event);
    sleep(Duration::from_millis(200)).await;
}

#[tokio::test]
async fn a_restored_pick_reaches_the_core_and_is_not_undone_by_the_old_one() {
    let config = json!({"version": 1, "currentProfileId": 1}).to_string();
    for during_an_apply in [false, true] {
        let app = running().await;
        if during_an_apply {
            app.core.next("config.apply", Answer::Withheld);
            tokio::spawn(app.ask("run.apply", json!({"force": true})));
            app.seen_to("config.apply").await;
        }
        core_saved(&app.base, 1, &[("G", "old", 5)]);
        restore(&app, &config, &profiles("new")).await.unwrap();
        dashboard_picks(&app, 5, "old").await;
        assert_eq!(app.picks().await["G"], "new", "{during_an_apply}");
        if during_an_apply {
            let mut old = general(6);
            old.picks = Some(made_in(1, &[("G", "old", 5)]));
            app.core.next("config.general", Answer::Result(json!(old)));
            let applied = json!({"warnings": []});
            app.core.release("config.apply", Answer::Result(applied));
        }
        let seen = app.seen_to("config.apply").await;
        let sent = call_in(&seen, "config.apply");
        assert!(sent.contains(r#""selection":{"G":"new"}"#), "{sent}");
        assert!(sent.contains(r#""selectionSeq":5"#), "{sent}");
        app.applied().await;
        assert_eq!(app.picks().await["G"], "new", "{during_an_apply}");
        dashboard_picks(&app, 9, "later").await;
        assert_eq!(app.picks().await["G"], "later", "{during_an_apply}");
    }
}

#[tokio::test]
async fn only_what_the_extension_picks_after_a_restore_outlives_it() {
    let mut app = app_on("ios", &profiles("old"), false, || {}).await;
    let _reader = attach(&mut app.base.ports[1], &Arc::default()).await;
    let app = begun(app).await;
    let config = json!({"version": 1, "currentProfileId": 1}).to_string();
    core_saved(&app.base, 1, &[("G", "before", 1)]);
    app.core.next("config.apply", Answer::Withheld);
    restore(&app, &config, &profiles("new")).await.unwrap();
    core_saved(&app.base, 1, &[("G", "before", 1), ("Other", "since", 2)]);
    let seen = app.seen_to("config.apply").await;
    let sent = call_in(&seen, "config.apply");
    let selection = r#""selection":{"G":"new","Other":"since"}"#;
    assert!(sent.contains(selection), "{sent}");
    assert!(sent.contains(r#""selectionSeq":2"#), "{sent}");

    let given = [("G", "as it is given", 3), ("Other", "since", 2)];
    let answer = json!({"warnings": [], "replaced": made_in(1, &given)});
    app.core.release("config.apply", Answer::Result(answer));
    app.applied().await;
    assert_eq!(app.picks().await["G"], "as it is given");

    core_saved(&app.base, 1, &[("G", "before", 4)]);
    restore(&app, &config, &profiles("new")).await.unwrap();
    app.core.end();
    until(|| app.base.sources.relay.caller().is_none()).await;
    app.base.sources.collect_but(|_, _| false, true).await;
    assert_eq!(app.picks().await, json!({"G": "new"}));
}

#[tokio::test]
async fn nothing_is_restored_while_what_the_core_saved_cannot_be_read() {
    let app = running().await;
    let header = app.base.app.home.path().join("accepted.json");
    fs::create_dir(&header).unwrap();
    let config = json!({"version": 1, "currentProfileId": 2}).to_string();
    let refused = restore(&app, &config, &profiles("new")).await;
    assert!(refused.is_err(), "{refused:?}");
    assert_eq!(app.picks().await["G"], "old");
    assert_eq!(app.setting("/currentProfileId"), 1);
    fs::remove_dir(&header).unwrap();
    restore(&app, &config, &profiles("new")).await.unwrap();
    assert_eq!(app.picks().await["G"], "new");
}

#[tokio::test]
async fn what_the_core_reports_is_saved_after_a_restore_that_failed() {
    let app = running().await;
    assert!(restore(&app, "damaged", &profiles("new")).await.is_err());
    sleep(APPLIED).await;
    assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
    dashboard_picks(&app, 5, "later").await;
    assert_eq!(app.picks().await["G"], "later");
}

#[tokio::test]
async fn what_a_restore_could_not_do_is_told_and_the_rest_stays() {
    let app = running().await;
    let fails = "CREATE TRIGGER fails BEFORE UPDATE ON mitm_modules
        BEGIN SELECT RAISE(ABORT, 'full'); END";
    let set = app.base.app.state.run(|state| {
        let made = state.database.conn.execute_batch(fails);
        made.unwrap();
        Ok(())
    });
    set.await.unwrap();
    let module = json!({
        "id": 1, "name": "m", "enabled": 1, "accepted": null, "scripts": 0, "asks_consent": 0,
        "last_update_time": 1, "arguments": {}, "resources": {},
    });
    let patch = json!({"mode": "direct", "mixed-port": 70000});
    let config = json!({"version": 1, "currentProfileId": 1, "patchClashConfig": patch});
    let rows = json!({"mitm_modules": [module]});
    let restored = restore(&app, &config.to_string(), &rows).await.unwrap();
    assert_eq!(restored["port_reset"], 70000);
    assert!(
        restored["recheck_error"]["message"].is_string(),
        "{restored}"
    );
    let seen = app.seen_to("config.apply").await;
    assert!(call_in(&seen, "config.patch").contains(r#""mode":"direct""#));
}

#[tokio::test]
async fn a_restore_that_switches_the_profile_applies_once() {
    let app = running().await;
    let config = json!({"version": 1, "currentProfileId": 2}).to_string();
    restore(&app, &config, &profiles("new")).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    assert!(app.config_in(&seen).contains("Second"));
    sleep(APPLIED).await;
    assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
}

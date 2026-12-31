use std::fs;
use std::pin::pin;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use futures_util::poll;
use serde_json::{json, Value as Json};
use tokio::time::{advance, pause, resume, sleep};

use super::control::{app_with, call_in, App};
use super::sources::{rows, SERVED};
use crate::files::{module_entry, resolve};
use crate::run::tests::core::{led_to, Answer};
use crate::schema::PROFILES;
use crate::tests::fetch::profile;

const CONFIG: &str = "proxies: []\n";
const ONE: &str = r#"{"kind": "profile", "id": 1}"#;

/// Longer than a check takes to look at what there is.
const CHECKED: Duration = Duration::from_millis(400);

/// Runs the first profile, with nothing begun by itself.
async fn running(rows: &Json) -> App {
    let app = app_with(rows, true, || {}).await;
    app.core.serve(CONFIG);
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.apply", json!({})).await.unwrap();
    app.core.seen();
    app
}

fn one() -> Json {
    serde_json::from_str(ONE).unwrap()
}

#[tokio::test]
async fn what_the_config_uses_is_applied_once_updated() {
    let app = running(&rows()).await;
    app.core.serve(SERVED);
    app.call("resources.update", one()).await.unwrap();
    let seen = app.seen_to("config.apply").await;
    assert!(call_in(&seen, "web.get").contains("http://sub.example.org/"));

    let moved = json!({"item": one(), "url": "http://other.example.org/"});
    let refused = app.call("resources.move", moved).await.unwrap_err();
    assert_eq!(refused.data.kind(), "invalid_params");
    let unknown = json!({"kind": "geo", "id": "nothing"});
    let refused = app.call("resources.update", unknown).await.unwrap_err();
    assert_eq!(refused.data.kind(), "invalid_params");
}

#[tokio::test]
async fn a_download_goes_on_without_the_client() {
    let app = running(&rows()).await;
    app.core.next("web.get", Answer::Withheld);
    let mut asked = app.ask("resources.update", one());
    while app.core.count("web.get") == 0 {
        assert!(poll!(&mut asked).is_pending());
        sleep(Duration::from_millis(5)).await;
    }
    drop(asked);
    app.core.serve(SERVED);
    app.seen_to("config.apply").await;
    let rows = app.base.app.rows(&PROFILES).await;
    assert!(rows[0]["last_update_date"].is_i64(), "{rows:?}");
}

#[tokio::test]
async fn the_first_subscription_is_run_once_the_app_has_begun() {
    let mut row = profile("http://sub.example.org/");
    row["id"] = 7.into();
    row.as_object_mut().unwrap().remove("extend_type");
    let added = json!({"kind": "subscription", "row": row});
    for begins in [false, true] {
        let app = app_with(&json!({}), true, || {}).await;
        app.core.serve(SERVED);
        if begins {
            app.call("run.begin", json!({})).await.unwrap();
            app.seen_to("config.apply").await;
        }
        app.call("resources.add", led_to(app.web, &added))
            .await
            .unwrap();
        if begins {
            let seen = app.seen_to("config.apply").await;
            assert!(app.config_in(&seen).contains("Served"));
        } else {
            sleep(CHECKED).await;
            assert_eq!(call_in(&app.core.seen(), "config.apply"), "");
        }
    }
}

#[tokio::test]
async fn a_download_goes_by_the_rules_while_another_config_is_applied() {
    let app = running(&rows()).await;
    app.core.listens_at(app.web);
    app.base.app.move_profile("http://sub.example.org/").await;
    app.edit("/patchClashConfig/mixed-port", app.web.into())
        .await;
    app.call("run.start", json!({})).await.unwrap();
    app.core.next("config.apply", Answer::Withheld);
    let applying = app.ask("run.apply", json!({"force": true}));
    app.seen_to("config.apply").await;
    app.call("resources.update", one()).await.unwrap();
    let seen = app.core.seen();
    let asked = call_in(&seen, "web.get");
    assert!(asked.contains(r#""proxied":true"#), "{seen:?}");
    drop(applying);
}

#[tokio::test]
async fn what_a_link_names_is_read_into_a_file() {
    let app = running(&rows()).await;
    app.core.serve(SERVED);
    let link = led_to(app.web, &json!({"url": "http://sub.example.org/"}));
    let file = app.answer("resources.read", link.clone()).await.unwrap();
    let text = fs::read_to_string(file.as_str().unwrap()).unwrap();
    assert_eq!(text, SERVED);
    fs::remove_file(file.as_str().unwrap()).unwrap();

    app.core
        .next("web.get", Answer::Error(ApiError::internal("no")));
    app.answer("resources.read", link).await.unwrap_err();
    let left = app.base.app.home.path().join("temp");
    assert_eq!(fs::read_dir(left).unwrap().count(), 0);
}

#[tokio::test]
async fn an_imported_file_is_made_a_config_in_its_place() {
    let app = running(&rows()).await;
    let file = app.base.app.home.path().join("temp/imported");
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(&file, "trojan://p@one.example:443#One\n").unwrap();
    let imported = json!({"file": "temp/imported", "key": ""});
    app.call("resources.make_config", imported).await.unwrap();
    let text = fs::read_to_string(file).unwrap();
    assert!(
        text.starts_with("proxies:") && text.contains("one.example"),
        "{text}"
    );
}

#[tokio::test]
async fn only_a_file_in_temp_is_checked_or_made_a_config() {
    let app = running(&rows()).await;
    let home = app.base.app.home.path();
    let link = "trojan://p@one.example:443#One\n";
    fs::create_dir_all(home.join("temp")).unwrap();
    fs::write(home.join("mine"), link).unwrap();
    for name in ["mine", "temp/../mine"] {
        for command in ["resources.check_config", "resources.make_config"] {
            let named = json!({"file": name, "key": ""});
            let refused = app.call(command, named).await.unwrap_err();
            assert_eq!(refused.data.kind(), "invalid_params", "{command} {name}");
        }
    }
    assert_eq!(fs::read_to_string(home.join("mine")).unwrap(), link);
}

#[tokio::test]
async fn those_that_failed_are_named() {
    let app = running(&rows()).await;
    let updating = ApiError::conflict("updating", "it is under way");
    let failed = ApiError::internal("no");
    for (kind, error) in [("MMDB", &updating), ("ASN", &failed)] {
        let answer = Answer::Error(error.clone());
        app.core
            .next_of("geo.update", json!({"type": kind}), answer);
    }
    let mut failures = pin!(app.answer("resources.update_all", json!({})));
    while app.core.count("geo.update") < 3 {
        assert!(poll!(&mut failures).is_pending());
        sleep(Duration::from_millis(5)).await;
    }
    for (name, phase, error) in [("MMDB", "unchanged", ""), ("GEOSITE", "failed", "late")] {
        let ended = json!({
            "type": "resourceUpdate", "kind": "geo", "name": name, "phase": phase, "error": error,
        });
        app.core.event("events.watch", ended);
    }
    let data = serde_json::to_value(ErrorData::Internal).unwrap();
    let failure = |item, message| json!({"item": item, "message": message, "data": data});
    let expected = [
        failure("geo_resource_ASN", "no"),
        failure("geo_resource_GEOSITE", "late"),
    ];
    assert_eq!(failures.await.unwrap(), json!(expected));

    app.core.next("geo.update", Answer::Error(updating));
    let geo = json!({"kind": "geo", "id": "MMDB"});
    app.call("resources.update", geo).await.unwrap();

    app.core.next("web.get", Answer::Error(failed));
    let failures = app.answer("resources.update_profiles", json!({})).await;
    assert_eq!(failures.unwrap()[0]["item"], "profile_1");
}

#[tokio::test]
async fn one_that_a_later_update_replaced_has_not_failed() {
    let app = running(&rows()).await;
    app.core.next("web.get", Answer::Withheld);
    let mut replaced = pin!(app.answer("profiles.refresh", json!({})));
    while app.core.count("web.get") == 0 {
        assert!(poll!(&mut replaced).is_pending());
        sleep(Duration::from_millis(5)).await;
    }
    app.call("resources.update", one()).await.unwrap();
    app.core.serve(SERVED);
    let refreshed = replaced.await.unwrap();
    assert_eq!(refreshed, json!({"updated": [], "failed": []}));
}

#[tokio::test]
async fn one_that_got_no_connection_is_updated_once_a_config_applies() {
    let app = running(&rows()).await;
    app.core
        .next("web.get", Answer::Error(ApiError::internal("no")));
    let refused = app.call("resources.update", one()).await.unwrap_err();
    assert_eq!(refused.data.kind(), "rejected");
    app.call("run.begin", json!({})).await.unwrap();
    app.core.seen();
    app.call("run.apply", json!({"force": true})).await.unwrap();
    app.seen_to("web.get").await;
}

/// Always has its current profile to be updated.
async fn due() -> App {
    let mut rows = rows();
    rows["profiles"][0]["auto_update"] = 1.into();
    rows["profiles"][0]["auto_update_duration_millis"] = (-1_000_000).into();
    let app = app_with(&rows, true, || {}).await;
    app.core.serve(CONFIG);
    app.edit("/currentProfileId", json!(1)).await;
    sleep(CHECKED).await;
    app
}

async fn downloads_after(app: &App, minutes: u64) -> bool {
    sleep(CHECKED).await;
    app.core.seen();
    pause();
    advance(Duration::from_secs(minutes * 60)).await;
    resume();
    sleep(CHECKED).await;
    !call_in(&app.core.seen(), "web.get").is_empty()
}

#[tokio::test]
async fn an_update_does_not_soon_apply_what_the_app_did_not_end_well_by() {
    let app = due().await;
    let begin = json!({"after_crash": true});
    app.call("run.begin", begin).await.unwrap();
    assert!(!downloads_after(&app, 19).await);
    assert!(downloads_after(&app, 2).await);
}

#[tokio::test]
async fn what_is_due_is_updated_once_a_config_runs_and_every_20_minutes() {
    let app = due().await;
    assert_eq!(app.core.seen(), [""; 0]);
    app.call("run.begin", json!({})).await.unwrap();
    let seen = app.seen_to("web.get").await;
    let place = |method: &str| seen.iter().position(|call| call.starts_with(method));
    let applied = place("config.apply").expect("a config first");
    assert!(Some(applied) < place("web.get"), "{seen:?}");

    assert!(!downloads_after(&app, 19).await);
    assert!(downloads_after(&app, 1).await);
}

fn with_module(updated_at: i64) -> Json {
    let mut rows = rows();
    rows["mitm_modules"] = json!([{
        "id": 7, "name": "7", "enabled": 1, "accepted": 1, "scripts": 0, "asks_consent": 0,
        "last_update_time": updated_at, "arguments": {}, "resources": {},
        "url": "http://modules.example.org/7",
    }]);
    rows
}

/// An apply ends what the Core is fetching.
#[tokio::test]
async fn the_files_of_an_updated_module_are_fetched_once_it_is_applied() {
    let app = running(&with_module(i64::from(u32::MAX))).await;
    let file = resolve(app.base.app.home.path(), &module_entry(7));
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, "[Rule]\nDOMAIN,old.example,DIRECT\n").unwrap();
    app.edit("/patchClashConfig/mitm/enable", json!(true)).await;
    app.seen_to("config.apply").await;
    app.applied().await;

    app.core.serve("[Rule]\nDOMAIN,new.example,DIRECT\n");
    app.core.next("config.apply", Answer::Withheld);
    let module = json!({"kind": "module", "id": 7});
    app.call("resources.update", module).await.unwrap();
    app.seen_to("config.apply").await;
    sleep(CHECKED).await;
    assert_eq!(app.core.count("mitm.fetchModule"), 0);
    let applied = Answer::Result(json!({"warnings": []}));
    app.core.release("config.apply", applied);
    app.seen_to("mitm.fetchModule").await;
}

#[tokio::test]
async fn turning_mitm_on_fetches_the_modules_without_a_file() {
    let app = running(&with_module(1)).await;
    app.edit("/patchClashConfig/mitm/enable", json!(true)).await;
    let seen = app.seen_to("web.get").await;
    assert!(call_in(&seen, "web.get").contains("http://modules.example.org/7"));
}

#[tokio::test]
async fn what_a_page_asks_of_the_core_reaches_it_and_its_refusal_comes_back() {
    let app = running(&rows()).await;
    let asked = [
        (
            "resources.refetch",
            json!({"module": 7}),
            "mitm.fetchModule",
            json!({"name": "7"}),
        ),
        (
            "resources.refetch",
            json!({"module": 7, "url": "https://example.org/a.js"}),
            "mitm.fetchModule",
            json!({"name": "7", "url": "https://example.org/a.js"}),
        ),
        (
            "resources.side_load",
            json!({"name": "p", "type": "proxy", "data": "d"}),
            "provider.sideLoad",
            json!({"name": "p", "type": "proxy", "data": "d"}),
        ),
        (
            "resources.update_provider",
            json!({"name": "p", "type": "proxy"}),
            "provider.update",
            json!({"name": "p", "type": "proxy"}),
        ),
        (
            "tailnet.login",
            json!({"by": "authKey"}),
            "mesh.login",
            json!({"network": "tailscale", "by": "authKey"}),
        ),
        (
            "tailnet.logout",
            json!({}),
            "mesh.logout",
            json!({"network": "tailscale"}),
        ),
    ];
    for (command, params, method, passed_on) in asked {
        app.core.seen();
        app.call(command, params.clone()).await.unwrap();
        let seen = app.core.seen();
        let seen = call_in(&seen, method);
        assert!(seen.contains(&passed_on.to_string()), "{command}: {seen}");
        let no = ApiError::rejected("no", false);
        app.core.next(method, Answer::Error(no.clone()));
        assert_eq!(
            app.call(command, params).await.unwrap_err(),
            no,
            "{command}"
        );
    }
}

use serde_json::{json, Value};

use crate::ground::{keep_own_app, Outcome, Steps, Tell};

type Setting = Steps<&'static str, &'static str>;

fn tell(steps: &mut Setting, told: Value) {
    steps.told(serde_json::from_value::<Tell>(told).unwrap());
}

fn answer(steps: &mut Setting, ok: Value) {
    let step = steps.id();
    tell(steps, json!({"tell": "answer", "id": step, "ok": ok}));
}

fn asked(steps: &Setting) -> Value {
    serde_json::to_value(steps.asked()).unwrap()
}

fn ask(steps: &Setting) -> String {
    asked(steps)["ask"].as_str().unwrap_or_default().to_owned()
}

/// Allows all that is asked, and answers what is asked in order.
fn bring_up(steps: &mut Setting) -> Vec<String> {
    let mut seen = vec![];
    while steps.outcome().is_none() {
        seen.push(ask(steps));
        answer(steps, json!({"notifications": "GRANTED", "vpn": true}));
    }
    assert_eq!(steps.outcome(), Some(&Outcome::Up));
    seen
}

#[test]
fn the_user_is_asked_for_what_the_service_to_be_started_takes() {
    let mut steps = Setting::default();
    steps.set_up("options", true, false);
    let first = json!({"id": steps.id(), "ask": "permission"});
    assert_eq!(asked(&steps), first);
    assert_eq!(bring_up(&mut steps), ["permission", "consent", "establish"]);
    let establish = asked(&steps);
    assert_eq!(establish["options"], "options");
    assert_eq!(establish["paused"], false);

    steps.set_up("options", true, true);
    assert_eq!(bring_up(&mut steps), ["consent", "establish"], "it is up");

    steps.set_up("options", false, false);
    assert_eq!(bring_up(&mut steps), ["permission", "establish"], "another");

    assert!(steps.leave());
    assert_eq!(ask(&steps), "leave");
    assert!(!steps.leave());
    assert_eq!(steps.left(), None);
    let failed = json!({"code": "service", "message": "no"});
    let left = steps.id();
    tell(
        &mut steps,
        json!({"tell": "answer", "id": left, "failed": failed}),
    );
    assert!(matches!(steps.left(), Some(Err(_))));
    assert!(steps.leave(), "it may be up still");
    assert_ne!(steps.id(), left);
    answer(&mut steps, json!({}));
    assert_eq!(steps.left(), Some(Ok(())));
    steps.set_up("options", false, false);
    assert_eq!(bring_up(&mut steps), ["permission", "establish"]);
}

#[test]
fn what_the_user_does_not_grant_ends_the_run_as_they_started_it() {
    for (quiet, notifications, vpn, outcome) in [
        (false, "DENIED", true, None),
        (false, "ABANDONED", true, Some(Outcome::Quietly)),
        (false, "GRANTED", false, Some(Outcome::Denied)),
        (true, "GRANTED", false, Some(Outcome::Quietly)),
    ] {
        let mut steps = Setting::default();
        steps.set_quiet(quiet);
        steps.set_up("options", true, false);
        while steps.outcome().is_none() && ask(&steps) != "establish" {
            answer(
                &mut steps,
                json!({"notifications": notifications, "vpn": vpn}),
            );
        }
        assert_eq!(steps.outcome(), outcome.as_ref(), "{quiet} {notifications}");
    }
}

#[test]
fn a_start_of_the_users_asks_again_only_while_they_are_waited_for() {
    let mut steps = Setting::default();
    steps.set_quiet(true);
    steps.set_up("options", true, false);
    assert_eq!(ask(&steps), "consent");
    let quiet = steps.id();
    steps.set_quiet(true);
    assert_eq!(steps.id(), quiet);
    steps.set_quiet(false);
    assert_eq!(ask(&steps), "permission");
    assert_ne!(steps.id(), quiet);

    answer(&mut steps, json!({}));
    answer(&mut steps, json!({"vpn": true}));
    let establish = steps.id();
    steps.set_quiet(true);
    assert_eq!((ask(&steps).as_str(), steps.id()), ("establish", establish));
    answer(&mut steps, json!({}));
    steps.set_up("options", false, false);
    assert_eq!(ask(&steps), "permission", "one that came up is not quiet");
}

#[test]
fn an_end_holds_over_a_success_and_old_news_over_neither() {
    let mut steps = Setting::default();
    steps.set_up("options", false, false);
    let old = steps.id();
    answer(&mut steps, json!({}));
    tell(&mut steps, json!({"tell": "answer", "id": old, "ok": {}}));
    assert_eq!(ask(&steps), "establish", "that was another step");

    tell(&mut steps, json!({"tell": "lost", "id": old}));
    assert_eq!(steps.outcome(), None, "that was another step");
    let established = steps.id();
    tell(&mut steps, json!({"tell": "lost", "id": established}));
    answer(&mut steps, json!({}));
    assert_eq!(steps.outcome(), Some(&Outcome::Quietly));
    steps.broke("fault");
    assert_eq!(steps.outcome(), Some(&Outcome::Quietly));

    steps.set_up("options", false, false);
    assert_eq!(ask(&steps), "permission", "what ended is not up");
    bring_up(&mut steps);
    steps.broke("fault");
    assert_eq!(steps.outcome(), Some(&Outcome::Broke("fault")));
}

#[test]
fn what_could_not_be_taken_down_is_over_once_it_is_lost() {
    let mut steps = Setting::default();
    steps.set_up("options", true, false);
    bring_up(&mut steps);
    let established = steps.id();
    let lost = json!({"tell": "lost", "id": established});
    assert!(steps.leave());
    tell(&mut steps, lost.clone());
    assert_eq!(steps.outcome(), None, "it is being taken down");

    let failed = json!({"code": "service", "message": "no"});
    let step = steps.id();
    tell(
        &mut steps,
        json!({"tell": "answer", "id": step, "failed": failed}),
    );
    assert_eq!(steps.outcome(), None, "it is still up");
    tell(&mut steps, lost);
    assert_eq!(steps.outcome(), Some(&Outcome::Quietly));

    assert!(steps.leave(), "the app has its service to let go of");
    assert_eq!((ask(&steps).as_str(), steps.outcome()), ("leave", None));
    answer(&mut steps, json!({}));
    assert_eq!(steps.left(), Some(Ok(())));
}

/// Android's `ServiceGroundTest` reads the sample.
#[test]
fn each_step_is_named_as_android_does() {
    let sample = include_str!("../../../host/tests/wire/ground.json");
    let sample: Value = serde_json::from_str(sample).unwrap();
    let mut steps = Steps::<Value, ()>::default();
    steps.set_up(json!({}), true, false);
    for step in sample["steps"].as_array().unwrap() {
        if step["asked"]["ask"] == "leave" {
            assert_eq!(steps.outcome(), Some(&Outcome::Up));
            assert!(steps.leave());
        }
        assert_eq!(serde_json::to_value(steps.asked()).unwrap(), step["asked"]);
        steps.told(serde_json::from_value(step["told"].clone()).unwrap());
    }
    assert_eq!(steps.left().unwrap().unwrap_err().code, "service_stop");

    let mut steps = Setting::default();
    steps.set_up("options", true, false);
    bring_up(&mut steps);
    tell(&mut steps, sample["lost"].clone());
    assert_eq!(steps.outcome(), Some(&Outcome::Quietly));

    let mut steps = Setting::default();
    steps.set_up("options", true, false);
    tell(&mut steps, sample["abandoned"].clone());
    assert_eq!(steps.outcome(), Some(&Outcome::Quietly));
}

#[test]
fn this_app_is_selected_and_never_rejected() {
    for (selected, rejected) in [(vec!["other"], vec!["own"]), (vec!["own"], vec![])] {
        let (mut selected, mut rejected) = (selected, rejected);
        keep_own_app("own", &mut selected, &mut rejected);
        assert_eq!(selected.iter().filter(|name| **name == "own").count(), 1);
        assert!(!rejected.contains(&"own"));
    }
}

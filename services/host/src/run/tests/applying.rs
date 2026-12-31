use std::sync::atomic::Ordering;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::{ApiError, ErrorData};
use serde_json::{json, Value as Json};
use tokio::time::timeout;

use super::core::{general, Answer};
use super::events::picked;
use super::listening::{paused_in, wifi};
use super::{after, bench, full, made, picks, quiet, warning, Bench, Settings};
use crate::run::listening::Seen;
use crate::run::status::{Applied, CoreState, Takeover};

impl Bench {
    /// The numbers of the configs the Core was sent.
    fn applies(&self) -> usize {
        let seen = self.core.seen().into_iter();
        seen.filter(|call| call.starts_with("config.apply")).count()
    }

    fn runs(&self) -> Option<usize> {
        match self.status().applied {
            Applied::Profile { summary, .. } => summary.map(|summary| summary.rules),
            Applied::Nothing | Applied::Unknown | Applied::Fallback => None,
        }
    }
}

fn is_gone(result: Result<(), ApiError>) -> bool {
    let state = Some("session_ended".to_owned());
    result.is_err_and(|error| error.data == ErrorData::Conflict { state })
}

#[tokio::test(start_paused = true)]
async fn a_config_the_core_runs_is_not_sent_again() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.run.apply(false).await.unwrap();
    assert_eq!(bench.core.seen(), [r#"config.patch {"beside":2}"#]);
    assert_eq!((bench.runs(), bench.status().applies), (Some(2), 1));
    for (change, sent) in [
        (made("made", "other"), true),
        (made("made", "other"), false),
        (made("another", "other"), true),
        (made("another", "other"), false),
    ] {
        *lock(&bench.inputs.made) = Ok(change.clone());
        bench.run.apply(false).await.unwrap();
        assert_eq!(bench.applies() == 1, sent, "{change:?}");
    }
    *lock(&bench.inputs.made) = Ok(made("made", "other"));
    bench.run.apply(false).await.unwrap();
    bench.run.apply(true).await.unwrap();
    assert_eq!(bench.applies(), 2);
}

#[tokio::test(start_paused = true)]
async fn what_the_core_runs_is_known_after_a_refusal_and_not_after_another_failure() {
    let refused = ApiError::rejected("no", false);
    let emptied = ApiError::rejected("no", true);
    for (error, applied, sent_again) in [
        (refused, Some(Some(1)), 0),
        (emptied, None, 1),
        (ApiError::internal("no"), Some(None), 1),
    ] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        *lock(&bench.inputs.made) = Ok(made("another", ""));
        bench
            .core
            .next("config.apply", Answer::Error(error.clone()));
        assert_eq!(bench.run.apply(false).await, Err(error.clone()));
        match applied {
            Some(number) => assert_eq!(bench.runs(), number, "{error}"),
            None => assert_eq!(bench.status().applied, Applied::Fallback),
        }
        *lock(&bench.inputs.made) = Ok(made("made", ""));
        bench.core.seen();
        bench.run.apply(false).await.unwrap();
        assert_eq!(bench.applies(), sent_again, "{error}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_profile_that_makes_no_config_leaves_the_core_the_empty_one() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    *lock(&bench.inputs.made) = Err(ApiError::rejected("a script failed", false));
    let failed = bench.run.apply(false).await.unwrap_err();
    assert_eq!(failed.message, "a script failed");
    assert_eq!(bench.applies(), 1);
    assert_eq!(bench.status().applied, Applied::Fallback);
    lock(&bench.inputs.adopted).clear();
    assert!(bench.run.apply(false).await.is_err());
    assert_eq!(bench.applies(), 1, "it is tried again");
    quiet().await;
    assert!(lock(&bench.inputs.adopted).is_empty());
}

#[tokio::test(start_paused = true)]
async fn what_waited_for_a_core_that_is_gone_fails() {
    let mut bench = bench(Settings::default());
    assert!(is_gone(bench.run.apply(true).await), "there was none yet");
    bench.open().await;

    bench.inputs.held.send_replace(true);
    let composing = bench.run.apply(true);
    let waiting = bench.run.apply(false);
    quiet().await;
    bench.lose().await;
    let composing = timeout(Duration::from_secs(1), composing).await;
    assert!(is_gone(composing.unwrap()), "its config was still made");
    assert!(is_gone(waiting.await));
    bench.inputs.held.send_replace(false);

    for _ in 0..16 {
        let core = bench.attach().await;
        bench.core.next("config.apply", Answer::Withheld);
        let first = bench.run.open(core);
        quiet().await;
        assert_eq!(bench.applies(), 1, "whatever the last Core ran");
        assert!(bench.status().applying);
        bench.lose().await;
        assert!(is_gone(first.await), "the Core had not answered");
        assert!(!bench.status().applying);
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_gone_before_its_turn_is_not_shown() {
    let mut bench = bench(Settings::default());
    let core = bench.attach().await;
    bench.lose().await;
    bench.run.listening().set(true);
    bench.run.listening().closed();
    bench.run.listening().opened(core.clone());
    assert!(is_gone(bench.run.open(core).await));
    let status = bench.status();
    assert!(!status.running && status.core == CoreState::Disconnected);
}

#[tokio::test(start_paused = true)]
async fn applies_put_off_are_one_and_wait_as_long_as_the_last_took() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.run.apply_later(true);
    after(1500).await;
    bench.run.apply_later(false);
    after(1900).await;
    assert_eq!(bench.applies(), 0);
    after(200).await;
    assert_eq!(bench.applies(), 1, "still forced");

    bench.run.apply_later(true);
    bench.run.apply(false).await.unwrap();
    assert_eq!(bench.applies(), 1, "forced by the one it took in");
    after(20_000).await;
    assert_eq!(bench.core.seen(), [""; 0]);

    for (took, waits) in [(5_000, 5_000), (60_000, 10_000)] {
        bench.core.next("config.apply", Answer::Withheld);
        let apply = bench.run.apply(true);
        after(took).await;
        let answer = json!({"warnings": []});
        bench.core.release("config.apply", Answer::Result(answer));
        apply.await.unwrap();
        bench.run.apply(false).await.unwrap();
        bench.core.seen();
        bench.run.apply_later(true);
        after(waits - 100).await;
        assert_eq!(bench.applies(), 0, "{took}");
        after(200).await;
        assert_eq!(bench.applies(), 1, "{took}");
    }

    bench
        .core
        .next("config.apply", Answer::Error(ApiError::internal("no")));
    bench.run.apply_later(true);
    after(11_000).await;
    assert_eq!(bench.notices(), [("apply_failed".to_owned(), json!("no"))]);
}

#[tokio::test(start_paused = true)]
async fn a_stop_leaves_an_apply_that_was_put_off() {
    let mut bench = bench(Settings::default());
    bench.run.listening().set(true);
    bench.open().await;
    *lock(&bench.inputs.made) = Ok(made("another", ""));
    bench.run.apply_later(false);
    bench.run.listening().set(false);
    after(3000).await;
    assert_eq!(bench.applies(), 1);
    assert!(!bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn an_apply_and_a_start_end_each_on_its_own() {
    let refused = ApiError::rejected("no", false);
    let emptied = ApiError::rejected("no", true);
    let not_made = ApiError::rejected("a script failed", true);
    for (made, error) in [
        (Ok(made("made", "")), None),
        (Ok(made("made", "")), Some(refused)),
        (Ok(made("made", "")), Some(emptied)),
        (
            Err(ApiError::rejected("a script failed", false)),
            Some(not_made),
        ),
    ] {
        let mut bench = bench(Settings {
            made: made.clone().into(),
            ..Settings::default()
        });
        let taken = ApiError::internal("the port is taken");
        bench.core.next("engine.start", Answer::Error(taken));
        if let (Ok(_), Some(error)) = (&made, &error) {
            bench
                .core
                .next("config.apply", Answer::Error(error.clone()));
        }
        bench.run.listening().set(true);
        let core = bench.attach().await;
        let applied = bench.run.open(core).await;
        quiet().await;
        assert_eq!(applied.err(), error);
        let status = bench.status();
        assert!(!status.running);
        let fell_back = matches!(
            error.as_ref().map(|error| &error.data),
            Some(ErrorData::Rejected {
                fell_back: Some(true),
                ..
            })
        );
        assert_eq!(status.applied == Applied::Fallback, fell_back);
        assert_eq!(bench.runs(), error.is_none().then_some(1));
        let failed = ("start_failed".to_owned(), json!("the port is taken"));
        assert_eq!(bench.notices(), [failed]);
    }
}

#[tokio::test(start_paused = true)]
async fn an_apply_is_shown_until_it_ended() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    for (force, fails) in [(true, false), (false, false), (true, true)] {
        assert!(!bench.status().applying);
        if fails {
            let refused = ApiError::rejected("no", false);
            bench.core.next("config.apply", Answer::Error(refused));
        }
        bench.inputs.held.send_replace(true);
        let apply = bench.run.apply(force);
        quiet().await;
        assert!(bench.status().applying, "while its config is made");
        bench.inputs.held.send_replace(false);
        assert_eq!(apply.await.is_err(), fails);
        assert_eq!(bench.applies(), usize::from(force));
    }
    assert!(!bench.status().applying);
}

#[tokio::test(start_paused = true)]
async fn a_setting_changed_while_a_config_is_made_is_sent_after_it() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.inputs.held.send_replace(true);
    let apply = bench.run.apply(true);
    quiet().await;
    bench.run.edited();
    after(1000).await;
    assert_eq!(bench.core.seen(), [""; 0]);
    bench.inputs.held.send_replace(false);
    apply.await.unwrap();
    after(1000).await;
    let config = r#"config.apply {"config":2,"tun":false}"#;
    let patch = r#"config.patch {"tun":false}"#;
    assert_eq!(bench.core.seen(), [config, patch]);
}

#[tokio::test(start_paused = true)]
async fn a_core_of_another_version_is_given_no_file() {
    let version = concord_common::VERSION;
    for (hello, is_given) in [
        (json!({"server": {"version": version}}), true),
        (json!({"server": {"version": "0.0.1"}}), false),
        (json!({}), false),
    ] {
        let mut bench = bench(Settings::default());
        bench.core.always("core.hello", hello.clone());
        let core = bench.attach().await;
        let opened = bench.run.open(core).await;
        assert_eq!(opened.is_ok(), is_given, "{hello}");
        for force in [false, true] {
            let applied = bench.run.apply(force).await;
            let state = applied.err().map(|error| error.data);
            let expected = (!is_given).then(|| ApiError::conflict("core_outdated", "").data);
            assert_eq!(state, expected, "{hello}");
        }
        assert_eq!(bench.applies() > 0, is_given, "{hello}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_file_that_is_another_or_gone_is_made_again_once() {
    for error in [
        ApiError::conflict("profile_changed", "it is another"),
        ApiError::not_found("file", "final.yaml"),
    ] {
        for (refusals, is_taken) in [(1, true), (2, false)] {
            let mut bench = bench(Settings::default());
            bench.open().await;
            let made = bench.inputs.composed.load(Ordering::Relaxed);
            for _ in 0..refusals {
                bench
                    .core
                    .next("config.apply", Answer::Error(error.clone()));
            }
            let applied = bench.run.apply(true).await;
            assert_eq!(applied.err(), (!is_taken).then(|| error.clone()));
            assert_eq!(bench.applies(), 2, "{error}");
            let again = bench.inputs.composed.load(Ordering::Relaxed) - made;
            assert_eq!(again, 2, "{error}");
        }
    }
}

#[tokio::test(start_paused = true)]
async fn what_a_core_said_of_itself_ends_with_it() {
    let mut bench = bench(Settings {
        ignored_inbounds: 2.into(),
        ..Settings::default()
    });
    let warnings = json!({"warnings": [warning("test")]});
    let answer = Answer::Result(warnings);
    bench.core.next("core.lastWarnings", answer);
    bench.open().await;
    let fault = json!({"service": "tun", "reason": "permission_denied", "message": "no"});
    let state = json!({"state": "running", "faults": [fault]});
    bench.core.event("engine.state", state);
    quiet().await;
    let status = bench.status();
    assert_eq!(
        (status.left_out.ignored_inbounds, status.faults.len()),
        (2, 1)
    );
    assert_eq!(status.warnings, [warning("test")]);
    assert!(matches!(status.applied, Applied::Profile { .. }));
    bench.lose().await;
    quiet().await;
    let status = bench.status();
    assert_eq!(
        (status.warnings, status.applied),
        (vec![], Applied::Nothing)
    );
    assert_eq!(
        (status.left_out.ignored_inbounds, status.faults.len()),
        (0, 0)
    );
}

#[tokio::test(start_paused = true)]
async fn another_profile_is_run_at_once_and_a_failure_told() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.run.switched();
    bench.run.apply_later(false);
    quiet().await;
    assert_eq!(bench.applies(), 1);
    bench
        .core
        .next("config.apply", Answer::Error(ApiError::internal("no")));
    bench.run.switched();
    quiet().await;
    assert_eq!(bench.notices(), [("apply_failed".to_owned(), json!("no"))]);
}

#[tokio::test]
async fn the_user_is_told_why_a_profile_has_no_file() {
    let mut bench = bench(Settings {
        download_failed: Some(ApiError::unavailable("network", "no route")).into(),
        ..Settings::default()
    });
    bench.open().await;
    let told = ("download_failed".to_owned(), json!("no route"));
    assert_eq!(bench.notices(), [told]);
    let (published, _) = bench.topics.watch();
    let published: Json = serde_json::from_slice(&published).unwrap();
    let detail = &published["topics"]["notices"][0]["detail"];
    assert_eq!(detail["data"]["kind"], "unavailable", "{detail}");
}

#[tokio::test(start_paused = true)]
async fn settings_that_change_together_are_sent_once() {
    let mut bench = bench(Settings::default());
    bench.run.edited();
    after(1000).await;
    bench.open().await;
    after(1000).await;
    assert_eq!(bench.core.seen(), [""; 0], "the first config has them");
    bench.run.edited();
    after(400).await;
    bench.run.edited();
    after(400).await;
    assert_eq!(bench.core.seen(), [""; 0]);
    bench
        .core
        .next("config.patch", Answer::Error(ApiError::internal("no")));
    after(300).await;
    assert_eq!(bench.core.seen(), [r#"config.patch {"tun":false}"#]);
    assert_eq!(
        bench.notices(),
        [("settings_failed".to_owned(), json!("no"))]
    );
}

#[tokio::test(start_paused = true)]
async fn a_pick_the_core_refuses_is_put_back() {
    for closes_connections in [false, true] {
        let mut bench = bench(Settings {
            closes_connections,
            ..Settings::default()
        });
        bench.open().await;
        let pick = |bench: &Bench, proxy: &str| bench.run.pick(7, "G".into(), proxy.into());
        let picked = |bench: &Bench| bench.inputs.picked(7).unwrap();
        let select = |proxy| format!(r#"proxy.select {{"group":"G","proxy":"{proxy}"}}"#);
        pick(&bench, "HK").await.unwrap();
        let cut = match closes_connections {
            true => r#"connection.close {"all":true}"#,
            false => "network.reset",
        };
        assert_eq!(bench.core.seen(), [select("HK"), cut.to_owned()]);

        let same = json!({"changed": false, "seq": 1});
        bench.core.next("proxy.select", Answer::Result(same));
        pick(&bench, "HK").await.unwrap();
        assert_eq!(bench.core.seen(), [select("HK")]);

        let gone = ApiError::not_found("proxy", "JP");
        bench.core.next("proxy.select", Answer::Error(gone.clone()));
        assert_eq!(pick(&bench, "JP").await, Err(gone.clone()));
        assert_eq!(picked(&bench), "HK");

        bench.core.next("proxy.select", Answer::Withheld);
        let refused = pick(&bench, "JP");
        after(700).await;
        lock(&bench.inputs.picks).insert((7, "G".into()), "US".into());
        bench.core.release("proxy.select", Answer::Error(gone));
        assert!(refused.await.is_err());
        assert_eq!(picked(&bench), "US", "it was picked since");
    }
}

#[tokio::test(start_paused = true)]
async fn a_pick_stays_with_the_profile_it_was_made_in() {
    for refused in [false, true] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        let theirs = [
            ((7, "G".into()), "DE".into()),
            ((8, "G".into()), "HK".into()),
        ];
        lock(&bench.inputs.picks).extend(theirs);

        bench.inputs.held.send_replace(true);
        let applying = bench.run.apply(true);
        quiet().await;
        let pick = bench.run.pick(7, "G".into(), "HK".into());
        let gone = ApiError::not_found("proxy", "HK");
        if refused {
            bench.inputs.held.send_replace(false);
            bench.core.next("proxy.select", Answer::Withheld);
            applying.await.unwrap();
            after(700).await;
            bench.inputs.current_profile.store(8, Ordering::Relaxed);
            let switched = bench.run.apply(false);
            bench
                .core
                .release("proxy.select", Answer::Error(gone.clone()));
            assert_eq!(pick.await, Err(gone));
            switched.await.unwrap();
        } else {
            bench.inputs.current_profile.store(8, Ordering::Relaxed);
            let switched = bench.run.apply(false);
            bench.inputs.held.send_replace(false);
            applying.await.unwrap();
            switched.await.unwrap();
            assert_eq!(bench.applies(), 2, "it is another profile's, if the same");
            pick.await.unwrap();
            assert_eq!(bench.core.seen(), [""; 0], "the Core runs another's");
        }
        let expected = if refused { "DE" } else { "HK" };
        assert_eq!(bench.inputs.picked(7).unwrap(), expected);
        assert_eq!(bench.inputs.picked(8).unwrap(), "HK");
    }
}

#[tokio::test(start_paused = true)]
async fn picks_that_follow_one_another_are_one() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    lock(&bench.inputs.picks).insert((7, "G".into()), "DE".into());
    let pick = |group: &str, proxy: &str| bench.run.pick(7, group.into(), proxy.into());
    let (first, other) = (pick("G", "HK"), pick("H", "HK"));
    after(400).await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK", "it is seen at once");
    let last = pick("G", "JP");
    let gone = ApiError::not_found("proxy", "JP");
    after(300).await;
    let select = |group, proxy| format!(r#"proxy.select {{"group":"{group}","proxy":"{proxy}"}}"#);
    assert_eq!(
        bench.core.seen(),
        [select("H", "HK"), "network.reset".into()]
    );
    other.await.unwrap();
    bench.core.next("proxy.select", Answer::Error(gone.clone()));
    assert_eq!((first.await, last.await), (Err(gone.clone()), Err(gone)));
    assert_eq!(bench.core.seen(), [select("G", "JP")]);
    assert_eq!(bench.inputs.picked(7).unwrap(), "DE", "before them both");
}

#[tokio::test(start_paused = true)]
async fn a_pick_outlives_the_core_and_not_a_refusal() {
    let mut bench = bench(Settings::default());
    let pick = |bench: &Bench, proxy: &str| bench.run.pick(7, "G".into(), proxy.into());
    let kept = |bench: &Bench| bench.inputs.picked(7).unwrap();
    assert_eq!(pick(&bench, "DE").await, Ok(()));
    assert_eq!(kept(&bench), "DE", "there was no Core yet");

    bench.open().await;
    let picked = pick(&bench, "HK");
    quiet().await;
    bench.lose().await;
    assert_eq!(picked.await, Ok(()));
    assert_eq!(kept(&bench), "HK", "the Core was lost before it was sent");

    bench.open().await;
    bench.core.next("proxy.select", Answer::Withheld);
    let picked = pick(&bench, "JP");
    after(700).await;
    bench.lose().await;
    assert_eq!(picked.await, Ok(()));
    assert_eq!(kept(&bench), "JP", "the Core was lost before it answered");

    bench.open().await;
    let picked = pick(&bench, "US");
    quiet().await;
    let core = bench.attach().await;
    bench.run.open(core).await.unwrap();
    bench.core.seen();
    assert_eq!(picked.await, Ok(()));
    let select = r#"proxy.select {"group":"G","proxy":"US"}"#;
    assert_eq!(bench.core.seen()[0], select, "another Core runs");
    assert_eq!(kept(&bench), "US");

    bench.core.next("proxy.select", Answer::Withheld);
    let late = pick(&bench, "SG").await.unwrap_err();
    assert!(matches!(late.data, ErrorData::Timeout { .. }));
    assert_eq!(kept(&bench), "US", "the Core did not answer");
}

#[tokio::test(start_paused = true)]
async fn a_pick_is_saved_or_fails_while_a_config_is_still_being_made() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.inputs.held.send_replace(true);
    let applying = bench.run.apply(true);
    quiet().await;
    let kept = bench.run.pick(7, "G".into(), "HK".into());
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");

    bench.inputs.fails.store(true, Ordering::Relaxed);
    let lost = bench.run.pick(7, "G".into(), "JP".into());
    let lost = timeout(Duration::from_millis(1), lost).await;
    assert_eq!(lost.expect("it waited for the config"), Err(full()));

    bench.inputs.fails.store(false, Ordering::Relaxed);
    bench.inputs.held.send_replace(false);
    applying.await.unwrap();
    kept.await.unwrap();
    let select = r#"proxy.select {"group":"G","proxy":"HK"}"#;
    assert_eq!(bench.core.seen()[1..], [select, "network.reset"]);
    bench.happens(picked(2, "US")).await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "US", "both have ended");
}

#[tokio::test(start_paused = true)]
async fn what_the_core_still_has_does_not_undo_a_pick_on_its_way() {
    let had = |proxy: &str| {
        let mut state = general(1);
        state.picks = Some(picks(1, proxy));
        Answer::Result(json!(state))
    };
    for next in ["sent", "another Core", "another profile", "no Core"] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        bench.core.next("config.general", had("DE"));
        let pick = bench.run.pick(7, "G".into(), "HK".into());
        bench.run.apply(true).await.unwrap();
        quiet().await;
        assert!(lock(&bench.inputs.batches).len() > 1, "it was read");
        match next {
            "another Core" => {
                let core = bench.attach().await;
                // Asked for as it opens and once it has a config.
                bench.core.next("config.general", had("DE"));
                bench.core.next("config.general", had("DE"));
                lock(&bench.inputs.batches).clear();
                bench.run.open(core).await.unwrap();
                quiet().await;
                assert!(!lock(&bench.inputs.batches).is_empty(), "it was read");
            }
            "another profile" => {
                bench.inputs.current_profile.store(8, Ordering::Relaxed);
                bench.run.apply(false).await.unwrap();
            }
            "no Core" => {
                *lock(&bench.inputs.saved) = picks(1, "DE");
                bench.lose().await;
            }
            _ => {}
        }
        quiet().await;
        pick.await.unwrap();
        assert_eq!(bench.inputs.picked(7).unwrap(), "HK", "{next}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_refused_pick_leaves_the_one_made_after_it() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    lock(&bench.inputs.picks).insert((7, "G".into()), "DE".into());
    let gone = ApiError::not_found("proxy", "HK");
    bench.core.next("proxy.select", Answer::Withheld);
    let refused = bench.run.pick(7, "G".into(), "HK".into());
    after(700).await;
    let kept = bench.run.pick(7, "G".into(), "JP".into());
    let release = Answer::Error(gone.clone());
    bench.core.release("proxy.select", release);
    assert_eq!(refused.await, Err(gone));
    assert_eq!(bench.inputs.picked(7).unwrap(), "JP");
    kept.await.unwrap();
    assert_eq!(bench.inputs.picked(7).unwrap(), "JP");
}

#[tokio::test(start_paused = true)]
async fn the_core_is_heard_again_once_picks_sent_as_one_have_ended() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let picks = ["HK", "JP", "SG"].map(|proxy| bench.run.pick(7, "G".into(), proxy.into()));
    for pick in picks {
        pick.await.unwrap();
    }
    assert_eq!(bench.core.seen().len(), 2, "sent once");
    bench.happens(picked(2, "US")).await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "US");

    let gone = ApiError::not_found("proxy", "TW");
    bench.core.next("proxy.select", Answer::Error(gone));
    let refused = bench.run.pick(7, "G".into(), "TW".into());
    bench.happens(picked(3, "KR")).await;
    assert!(refused.await.is_err());
    quiet().await;
    assert_eq!(bench.inputs.picked(7).unwrap(), "KR", "what it has now");
}

#[tokio::test(start_paused = true)]
async fn a_core_that_cannot_be_set_up_is_given_nothing() {
    for method in ["engine.state", "core.init"] {
        let mut bench = bench(Settings::default());
        let core = bench.attach().await;
        let broken = ApiError::internal("no home");
        bench.core.next(method, Answer::Error(broken.clone()));
        assert_eq!(bench.run.open(core.clone()).await, Err(broken));
        let status = bench.status();
        assert_eq!(status.core, CoreState::Disconnected, "{method}");
        assert_eq!(status.stopped_by.unwrap().message.unwrap(), "no home");
        assert!(is_gone(bench.run.apply(true).await), "{method}");
        assert_eq!(bench.applies(), 0, "{method}");

        bench.run.open(core).await.unwrap();
        let status = bench.status();
        assert_eq!(
            (status.core, status.stopped_by),
            (CoreState::Connected, None)
        );
        quiet().await;
        bench.happens(picked(2, "US")).await;
        assert_eq!(bench.inputs.picked(7).unwrap(), "US", "{method}");
    }
}

#[tokio::test(start_paused = true)]
async fn only_another_uplink_strands_the_connections() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    for (uplink, changed) in [
        (Some("en0"), false),
        (Some("en0"), false),
        (None, false),
        (Some("en0"), true),
        (Some("en1"), true),
    ] {
        bench.run.uplink(uplink.map(str::to_owned));
        quiet().await;
        let told = format!(r#"network.update {{"interfaceChanged":{changed}}}"#);
        assert_eq!(bench.core.seen(), [told], "{uplink:?}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_was_set_up_is_not_set_up_again() {
    let mut bench = bench(Settings::default());
    let core = bench.attach().await;
    let running = json!({"sub": 1, "snapshot": {"state": "running"}});
    bench.core.next("engine.state", Answer::Result(running));
    bench.run.open(core).await.unwrap();
    assert_eq!(bench.core.seen().len(), 1);
    assert_eq!(bench.inputs.composed.load(Ordering::Relaxed), 1);
}

fn engine(state: &str) -> Answer {
    Answer::Result(json!({"sub": 1, "snapshot": {"state": state}}))
}

#[tokio::test(start_paused = true)]
async fn a_core_keeps_its_config_while_the_next_cannot_be_made() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.inputs.unmade.store(true, Ordering::Relaxed);
    for _ in 0..2 {
        assert!(bench.run.apply(false).await.is_err());
    }
    assert_eq!(bench.core.seen(), [""; 0]);
    assert!(matches!(bench.status().applied, Applied::Profile { .. }));
    bench.inputs.unmade.store(false, Ordering::Relaxed);
    bench.run.apply(false).await.unwrap();
    assert_eq!(
        bench.applies(),
        1,
        "the one that failed may have been another"
    );
}

#[tokio::test(start_paused = true)]
async fn a_tun_is_shown_as_the_core_has_it_while_the_next_config_cannot_be_made() {
    let mut bench = bench(Settings {
        wants_tun: true.into(),
        ..Settings::default()
    });
    bench.open().await;
    assert_eq!(bench.status().tun, Takeover::On);
    bench.inputs.wants_tun.store(false, Ordering::Relaxed);
    bench.inputs.unmade.store(true, Ordering::Relaxed);
    assert!(bench.run.apply(false).await.is_err());
    assert_eq!(bench.status().tun, Takeover::On);
    bench.inputs.unmade.store(false, Ordering::Relaxed);
    bench.run.apply(false).await.unwrap();
    assert_eq!(bench.status().tun, Takeover::Off);
}

#[tokio::test(start_paused = true)]
async fn a_core_given_nothing_says_whether_it_has_a_config() {
    for (state, applied) in [
        ("created", Applied::Nothing),
        ("initialized", Applied::Nothing),
        ("configured", Applied::Unknown),
        ("running", Applied::Unknown),
        ("failed", Applied::Unknown),
    ] {
        let mut bench = bench(Settings::default());
        bench.run.hold();
        let core = bench.attach().await;
        bench.core.next("engine.state", engine(state));
        bench.run.open(core).await.unwrap();
        assert_eq!((bench.status().applied, bench.applies()), (applied, 0));
    }
}

/// The system keeps this one running while the app comes and goes.
async fn kept_by_the_system() -> Bench {
    let mut bench = bench(Settings {
        starts_run: false,
        ..Settings::default()
    });
    let started_at = Some(7);
    bench
        .run
        .shown()
        .edit(|status| status.started_at = started_at);
    bench.open().await;
    bench
}

#[tokio::test(start_paused = true)]
async fn what_changed_while_the_app_was_away_reaches_the_core() {
    for (change, waits) in [
        ("nothing", 0),
        ("a pick", 0),
        ("a setting", 0),
        ("a setting", 1000),
        ("an apply", 0),
    ] {
        let mut bench = kept_by_the_system().await;
        bench.lose().await;
        match change {
            "a pick" => bench.run.pick(7, "G".into(), "HK".into()).await.unwrap(),
            "a setting" => bench.run.edited(),
            "an apply" => assert!(is_gone(bench.run.apply(false).await)),
            _ => {}
        }
        after(waits).await;
        let core = bench.attach().await;
        bench.core.next("engine.state", engine("running"));
        bench.run.open(core).await.unwrap();
        let sent = usize::from(change != "nothing");
        assert_eq!(bench.applies(), sent, "{change} {waits}");
    }
}

#[tokio::test(start_paused = true)]
async fn what_was_restored_reaches_the_core_whole() {
    let had = |proxy: &str| {
        let mut state = general(1);
        state.picks = Some(picks(1, proxy));
        Answer::Result(json!(state))
    };
    for refused in [true, false] {
        let mut bench = kept_by_the_system().await;
        bench.run.restoring();
        lock(&bench.inputs.picks).insert((7, "G".into()), "HK".into());
        lock(&bench.inputs.collected).insert(7, 1);
        bench.run.restored(true);
        bench.core.next("config.general", had("DE"));
        if refused {
            *lock(&bench.inputs.made) = Ok(made("another", ""));
            let error = ApiError::rejected("no", false);
            bench.core.next("config.apply", Answer::Error(error));
            assert!(bench.run.apply(true).await.is_err());
            quiet().await;
            assert_eq!(
                bench.inputs.picked(7).unwrap(),
                "HK",
                "the Core has the old"
            );
            bench.core.seen();
            *lock(&bench.inputs.made) = Ok(made("made", ""));
            bench.run.apply(false).await.unwrap();
        } else {
            let core = bench.attach().await;
            bench.core.next("engine.state", engine("running"));
            bench.run.open(core).await.unwrap();
        }
        assert_eq!(bench.applies(), 1, "{refused}");
        quiet().await;
        assert_eq!(bench.inputs.picked(7).unwrap(), "HK", "{refused}");
        bench.happens(picked(2, "US")).await;
        assert_eq!(bench.inputs.picked(7).unwrap(), "US", "{refused}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_held_back_is_given_a_config_once_asked() {
    for asked in ["start", "apply", "apply_later", "switched", "compose"] {
        for during in [false, true] {
            if during && asked == "compose" {
                continue;
            }
            let mut bench = bench(Settings::default());
            bench.run.hold();
            let core = bench.attach().await;
            if during {
                bench.core.next("engine.state", Answer::Withheld);
            }
            let mut opened = None;
            if during {
                opened = Some(bench.run.open(core.clone()));
                quiet().await;
            }
            let applied = match asked {
                "start" => {
                    drop(bench.run.listen());
                    None
                }
                "apply" => Some(bench.run.apply(false)),
                "apply_later" => {
                    bench.run.apply_later(false);
                    None
                }
                "compose" => {
                    bench
                        .run
                        .carry(Some(7), made("carried", ""), String::new(), String::new());
                    None
                }
                _ => {
                    bench.run.release();
                    bench.run.switched();
                    None
                }
            };
            quiet().await;
            if during {
                bench.core.release("engine.state", engine("created"));
            }
            let opened = opened.unwrap_or_else(|| bench.run.open(core));
            opened.await.unwrap();
            after(10_000).await;
            if let Some(applied) = applied.filter(|_| during) {
                applied.await.unwrap();
            }
            let seen = bench.core.seen();
            let count = |method: &str| seen.iter().filter(|call| call.starts_with(method)).count();
            assert!(count("config.apply") > 0, "{asked} {during}: {seen:?}");
            let starts = usize::from(asked == "start");
            assert_eq!(count("engine.start"), starts, "{asked} {during}: {seen:?}");
        }
    }
}

#[tokio::test(start_paused = true)]
async fn nothing_is_sent_once_the_run_has_ended() {
    for is_later in [false, true] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        bench.inputs.held.send_replace(true);
        let applying = match is_later {
            true => {
                bench.run.apply_later(true);
                None
            }
            false => Some(bench.run.apply(true)),
        };
        quiet().await;
        let ended = timeout(Duration::from_secs(1), bench.run.end()).await;
        ended.expect("it waited for the config");
        bench.inputs.held.send_replace(false);
        after(60_000).await;
        assert_eq!(bench.core.seen(), [""; 0], "{is_later}");
        if let Some(applying) = applying {
            assert!(applying.await.is_err());
        }
    }
}

#[tokio::test(start_paused = true)]
async fn downloads_of_a_run_wait_for_the_next_cores_config() {
    for runs in [false, true] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        if runs {
            drop(bench.run.listen());
            quiet().await;
        }
        let core = bench.attach().await;
        bench.core.next("engine.state", Answer::Withheld);
        let opened = bench.run.open(core);
        quiet().await;
        assert_eq!(bench.status().takes_requests(), runs);
        bench.core.release("engine.state", engine("created"));
        opened.await.unwrap();
        assert_eq!(bench.status().takes_requests(), runs);
    }
}

const CLOSE: &str = r#"connection.close {"all":true}"#;
const PATCH: &str = r#"config.patch {"tun":false}"#;

/// As the engine has it, whose settings are edited with each turn.
async fn turned(bench: &mut Bench, ssid: &str) -> Vec<String> {
    bench.run.listening().network(wifi(ssid));
    after(1000).await;
    bench.run.edited();
    after(1000).await;
    bench.core.seen()
}

async fn stays_up(ssid: &str) -> Bench {
    let mut bench = bench(Settings::default());
    bench.run.listening().stays_up(true);
    bench.run.listening().on_demand(paused_in("home"));
    bench.run.listening().network(wifi(ssid));
    bench.run.listening().set(true);
    bench.open().await;
    after(1000).await;
    bench.core.seen();
    bench
}

#[tokio::test(start_paused = true)]
async fn a_pause_and_its_end_close_what_is_open_where_the_vpn_stays_up() {
    let mut bench = stays_up("cafe").await;
    assert_eq!(turned(&mut bench, "cafe").await, [PATCH], "nothing turned");
    assert_eq!(turned(&mut bench, "home").await, [PATCH, CLOSE]);
    assert_eq!(turned(&mut bench, "home").await, [PATCH]);
    assert_eq!(turned(&mut bench, "cafe").await, [PATCH, CLOSE]);

    let mut bench = stays_up("home").await;
    let at_start = turned(&mut bench, "home").await;
    assert_eq!(at_start, [PATCH], "it was never sent another way");
    assert_eq!(turned(&mut bench, "cafe").await, [PATCH, CLOSE]);
}

#[tokio::test(start_paused = true)]
async fn nothing_is_closed_for_a_pause_the_core_refuses() {
    let mut bench = stays_up("cafe").await;
    let refusal = Answer::Error(ApiError::rejected("no", false));
    bench.core.next("config.patch", refusal);
    assert_eq!(turned(&mut bench, "home").await, [PATCH]);
    assert_eq!(turned(&mut bench, "home").await, [PATCH, CLOSE]);
}

#[tokio::test(start_paused = true)]
async fn an_extension_closes_what_is_open_by_itself() {
    let mut bench = bench(Settings {
        starts_run: false,
        listens: false,
        ..Settings::default()
    });
    bench.open().await;
    bench.core.seen();
    for paused in [true, false] {
        bench.run.listening().observed(Seen {
            since: Some(1),
            paused,
            network: wifi("home"),
            resumed: false,
            tunnel_up: true,
            stays_up: true,
            held: None,
        });
        assert_eq!(bench.status().direct, paused);
        bench.run.edited();
        after(1000).await;
        assert_eq!(bench.core.seen(), [PATCH]);
    }
}

#[tokio::test(start_paused = true)]
async fn what_was_picked_in_the_config_a_new_one_replaced_is_saved() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let replaced = json!({"warnings": [], "replaced": picks(5, "HK")});
    bench.core.next("config.apply", Answer::Result(replaced));
    bench.run.apply(true).await.unwrap();
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
    let older = json!({"warnings": [], "replaced": picks(4, "US")});
    bench.core.next("config.apply", Answer::Result(older));
    bench.run.apply(true).await.unwrap();
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
}

#[tokio::test(start_paused = true)]
async fn what_the_last_core_saved_is_taken_before_a_new_one_replaces_it() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.lose().await;
    quiet().await;
    let picking = bench.run.pick(7, "G".into(), "HK".into());
    let mut both = picks(5, "US");
    both.selection.insert("H".into(), "JP".into());
    both.changed.insert("H".into(), 6);
    both.seq = 6;
    *lock(&bench.inputs.saved) = both;
    let core = bench.attach().await;
    bench.run.open(core).await.unwrap();
    let last = lock(&bench.inputs.picks).get(&(7, "H".into())).cloned();
    assert_eq!(last.unwrap(), "JP");
    picking.await.unwrap();
    assert_eq!(bench.inputs.picked(7).unwrap(), "HK");
}

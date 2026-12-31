use concord_proto::types::{MeshState, MeshStatus};
use serde_json::{json, Value as Json};

use crate::engine::tailnet::{self, Change, Exit, Outcome, Question, Running};
use crate::run::status::Applied;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::state::State;
use crate::tests::fetch::{profile, App};

/// An app whose saved settings are those the Core runs.
struct Bench {
    app: App,
    running: Running,
}

fn status(state: &str, own: &str) -> Option<MeshStatus> {
    let peer = |id: &str, online: bool| {
        json!({
            "id": id, "name": id, "dnsName": "", "addrs": ["100.64.0.2"], "os": "",
            "online": online, "exitOption": id != "plain", "lastSeen": 0, "keyExpiry": 0,
            "routes": [], "rx": 0, "tx": 0,
        })
    };
    let status = json!({
        "network": "tailscale", "state": state, "login": {"state": "idle"}, "name": "net",
        "own": peer(own, true), "exitNode": "",
        "peers": [peer("router", true), peer("plain", true), peer("away", false)],
    });
    Some(serde_json::from_value(status).unwrap())
}

async fn bench(settings: Json) -> Bench {
    let mut row = profile("");
    row["overrides"] = json!({"tailscale-dialer-proxy": "X", "kept": 1});
    let mut bench = Bench {
        app: App::new(&json!({"profiles": [row]})),
        running: Running {
            applied: None,
            via: Some("X".into()),
            status: status("running", "a"),
            idle: false,
            run: (1, 1, None),
            default_hostname: "desk".into(),
            dialers: ["X".into(), "Y".into()].into(),
        },
    };
    bench.edit("/currentProfileId", json!(1)).await;
    bench.save(settings).await;
    bench.running.applied = Some(bench.saved().await);
    bench
}

async fn joined() -> Bench {
    bench(json!({"enable": true, "hostname": "desk"})).await
}

impl Bench {
    async fn edit(&self, path: &'static str, value: Json) {
        let edit = move |state: &mut State| state.edit(Edits::default().set(path, value));
        self.app.state.run(edit).await.unwrap();
    }

    async fn save(&self, settings: Json) {
        for (key, value) in settings.as_object().unwrap().clone() {
            let path = format!("/tailscale/{key}");
            let edit = move |state: &mut State| state.edit(Edits::default().set(&path, value));
            self.app.state.run(edit).await.unwrap();
        }
    }

    async fn saved(&self) -> Json {
        let read = |state: &mut State| Ok(state.settings().tailscale().json().clone());
        self.app.state.run(read).await.unwrap()
    }

    async fn overrides(&self) -> Json {
        self.app.rows(&PROFILES).await[0]["overrides"].clone()
    }

    async fn change(&self, seen: &Json, what: Json, agreed: Option<&Question>) -> Outcome {
        let mut change = what;
        change["seen"] = seen.clone();
        change["agreed"] = json!(agreed);
        let change: Change = serde_json::from_value(change).unwrap();
        let running = self.running.clone();
        let change = move |state: &mut State| tailnet::change(state, &change, &running);
        self.app.state.change(change).await.unwrap()
    }

    async fn set(&self, settings: Json, agreed: Option<&Question>) -> Outcome {
        let seen = self.saved().await;
        self.change(&seen, json!({"set": settings}), agreed).await
    }

    async fn asked(&self, settings: Json, agreed: Option<&Question>) -> Question {
        let before = self.saved().await;
        let question = asks(self.set(settings, agreed).await);
        assert_eq!(self.saved().await, before, "nothing is written yet");
        question
    }

    async fn exit(&self, seen: &Json, own: &str, peer: Option<&str>) -> Option<String> {
        let peer = peer.map(|id| json!({"id": id, "addr": "100.64.0.2"}));
        let exit = json!({"seen": seen, "node": ["net", own], "peer": peer});
        let exit: Exit = serde_json::from_value(exit).unwrap();
        let running = self.running.clone();
        let set = move |state: &mut State| tailnet::set_exit(state, &exit, &running);
        self.app.state.change(set).await.unwrap()
    }
}

fn asks(outcome: Outcome) -> Question {
    match outcome {
        Outcome::Ask(question) => question,
        outcome => panic!("{outcome:?}"),
    }
}

fn is_written(outcome: &Outcome) -> bool {
    matches!(outcome, Outcome::Written(effects) if effects.apply)
}

#[tokio::test]
async fn what_the_node_does_not_feel_is_written_at_once() {
    let off = || json!({"enable": false});
    for (applied, saved, set) in [
        (
            json!({}),
            json!({}),
            json!({"inbound": {"tcp": [22], "udp": []}}),
        ),
        (json!({}), json!({}), json!({"hostname": ""})),
        (
            json!({"hostname": ""}),
            json!({"hostname": ""}),
            json!({"hostname": "desk"}),
        ),
        (
            json!({"acceptRoutes": true}),
            json!({}),
            json!({"acceptRoutes": true}),
        ),
        (off(), off(), json!({"enable": true, "authKey": "k"})),
        (off(), off(), json!({"acceptRoutes": true})),
    ] {
        let mut bench = joined().await;
        for (key, value) in applied.as_object().unwrap() {
            bench.running.applied.as_mut().unwrap()[key] = value.clone();
        }
        bench.save(saved).await;
        assert!(is_written(&bench.set(set.clone(), None).await), "{set}");
        let saved = bench.saved().await;
        for (key, value) in set.as_object().unwrap() {
            assert_eq!(saved[key], *value);
        }
    }

    let mut bench = joined().await;
    bench.running.idle = true;
    assert!(is_written(&bench.set(json!({"enable": false}), None).await));
    bench.running.applied = None;
    assert!(is_written(&bench.set(json!({"enable": true}), None).await));
}

#[tokio::test]
async fn what_may_cut_the_network_is_asked_about_first() {
    let mut bench = joined().await;
    let running = Some(MeshState::Running);
    for (set, disabling, identity) in [
        (json!({"enable": false}), true, false),
        (json!({"acceptRoutes": true}), false, false),
        (json!({"exitNode": "100.64.0.2"}), false, false),
        (json!({"hostname": "other"}), false, false),
        (json!({"authKey": "other"}), false, true),
        (json!({"controlUrl": "https://other.example"}), false, true),
    ] {
        let question = bench.asked(set, None).await;
        let found = (question.phase, question.disabling, question.new_identity);
        assert_eq!(found, (running, disabling, identity));
    }

    bench.running.default_hostname.clear();
    bench.running.applied.as_mut().unwrap()["hostname"] = "".into();
    bench.asked(json!({"hostname": ""}), None).await;

    bench
        .save(json!({"enable": false, "ephemeral": true}))
        .await;
    let question = bench.asked(json!({"enable": true}), None).await;
    assert!(question.new_identity, "the Core still runs the last one");

    bench.save(json!({"enable": true})).await;
    bench.running.applied = None;
    let question = bench.asked(json!({"acceptRoutes": true}), None).await;
    assert_eq!(question.phase, None, "nothing tells what the Core runs");
}

#[tokio::test]
async fn what_was_agreed_to_holds_while_its_ground_does() {
    let routes = || json!({"acceptRoutes": true});
    let mut bench = joined().await;
    let agreed = bench.asked(routes(), None).await;
    bench.running.status = None;
    let agreed = bench.asked(routes(), Some(&agreed)).await;
    assert_eq!(agreed.phase, None);
    bench.running.status = status("running", "b");
    let other = bench.set(routes(), Some(&agreed)).await;
    assert_eq!(other, Outcome::Left, "it is another node");
    bench.running.status = None;
    bench.running.via = Some("Y".into());
    assert!(is_written(&bench.set(routes(), Some(&agreed)).await));

    let mut bench = joined().await;
    let status = bench.running.status.take();
    let agreed = bench.asked(routes(), None).await;
    bench.running.status = status;
    let known = bench.asked(routes(), Some(&agreed)).await;
    assert_eq!(known.phase, Some(MeshState::Running));

    for what in ["restarted", "registration", "applied"] {
        let mut bench = joined().await;
        let seen = bench.saved().await;
        let agreed = bench.asked(routes(), None).await;
        match what {
            "restarted" => bench.running.run = (2, 1, None),
            "registration" => bench.save(json!({"authKey": "other"})).await,
            _ => bench.running.applied.as_mut().unwrap()["ephemeral"] = true.into(),
        }
        let set = json!({"set": routes()});
        let outcome = bench.change(&seen, set, Some(&agreed)).await;
        assert_eq!(outcome, Outcome::Left, "{what}");
        assert_eq!(bench.saved().await["acceptRoutes"], false);
    }

    let on = || json!({"enable": true});
    let bench = joined().await;
    bench
        .save(json!({"enable": false, "authKey": "first"}))
        .await;
    let seen = bench.saved().await;
    let agreed = bench.asked(on(), None).await;
    bench.save(json!({"authKey": "other"})).await;
    let outcome = bench
        .change(&seen, json!({"set": on()}), Some(&agreed))
        .await;
    assert_eq!(outcome, Outcome::Left, "it would sign in with another key");
    assert_eq!(bench.saved().await["enable"], false);
}

#[tokio::test]
async fn a_change_is_of_what_the_user_saw() {
    let bench = bench(json!({"enable": false})).await;
    let seen = bench.saved().await;
    let change = |set: Json| bench.change(&seen, json!({"set": set}), None);
    assert_eq!(change(json!({"hostname": ""})).await, Outcome::Left);
    for seen in [json!("x"), json!([]), Json::Null] {
        let change = json!({"seen": seen, "set": {"hostname": "new"}});
        assert!(serde_json::from_value::<Change>(change).is_err());
    }
    let nested = json!({"inbound/tcp": [22]});
    assert_eq!(change(nested).await, Outcome::Left);
    assert!(is_written(&change(json!({"hostname": "new"})).await));
    assert_eq!(change(json!({"hostname": "stale"})).await, Outcome::Left);
    assert!(is_written(&change(json!({"acceptRoutes": true})).await));
    assert!(is_written(&change(json!({"authKey": "k"})).await));
    assert!(is_written(&change(json!({"ephemeral": true})).await));
    let exit = json!({"exitNode": "100.64.0.2"});
    assert_eq!(
        change(exit).await,
        Outcome::Left,
        "it is of another network"
    );
    let saved = bench.saved().await;
    assert_eq!(
        (
            &saved["hostname"],
            &saved["acceptRoutes"],
            &saved["exitNode"]
        ),
        (&json!("new"), &json!(true), &json!(""))
    );

    for (was, is) in [(true, true), (true, false), (false, true)] {
        let bench = joined().await;
        bench.save(json!({"enable": was})).await;
        let seen = bench.saved().await;
        bench.save(json!({"enable": is, "authKey": "other"})).await;
        let routes = json!({"set": {"acceptRoutes": true}});
        let outcome = bench.change(&seen, routes, None).await;
        assert_eq!(outcome, Outcome::Left, "it is of another registration");
    }
}

#[tokio::test]
async fn a_dialer_is_changed_in_the_latest_row() {
    let dialer = |seen: Option<&str>, name: Option<&str>| json!({"dialer": {"profile": 1, "seen": seen, "name": name}});
    let mut bench = joined().await;
    let seen = bench.saved().await;
    let same = bench
        .change(&seen, dialer(Some("X"), Some("X")), None)
        .await;
    assert!(is_written(&same));
    let to_y = || dialer(Some("X"), Some("Y"));
    let agreed = asks(bench.change(&seen, to_y(), None).await);
    let dialers = std::mem::replace(&mut bench.running.dialers, ["X".into()].into());
    let outcome = bench.change(&seen, to_y(), Some(&agreed)).await;
    assert_eq!(outcome, Outcome::Left, "the profile has it no more");
    bench.running.dialers = dialers;
    let via = bench.running.via.replace("Y".into());
    let outcome = bench.change(&seen, to_y(), Some(&agreed)).await;
    assert_eq!(outcome, Outcome::Left, "it dials another way");
    bench.running.via = via;
    assert!(is_written(
        &bench.change(&seen, to_y(), Some(&agreed)).await
    ));
    let expected = json!({"tailscale-dialer-proxy": "Y", "kept": 1});
    assert_eq!(bench.overrides().await, expected);
    assert_eq!(bench.change(&seen, to_y(), None).await, Outcome::Left);

    bench.save(json!({"enable": false})).await;
    let outcome = bench.change(&seen, dialer(Some("Y"), None), None).await;
    assert_eq!(outcome, Outcome::Left, "the tailnet was turned off since");
    let seen = bench.saved().await;
    let cleared = bench.change(&seen, dialer(Some("Y"), None), None).await;
    let Outcome::Written(effects) = cleared else {
        panic!("{cleared:?}")
    };
    assert!(!effects.apply, "the config has no tailnet");
    assert_eq!(bench.overrides().await, json!({"kept": 1}));

    bench.edit("/currentProfileId", Json::Null).await;
    let outcome = bench.change(&seen, dialer(None, Some("X")), None).await;
    assert_eq!(outcome, Outcome::Left, "it is not the current profile");
}

#[tokio::test]
async fn an_exit_is_set_only_as_the_user_saw_it() {
    let mut bench = joined().await;
    bench.running.applied.as_mut().unwrap()["inbound"] = Json::Null;
    let seen = bench.saved().await;
    for (own, peer) in [
        ("a", Some("gone")),
        ("a", Some("plain")),
        ("a", Some("away")),
        ("b", Some("router")),
    ] {
        assert_eq!(bench.exit(&seen, own, peer).await, None, "{peer:?}");
    }
    let set = bench.exit(&seen, "a", Some("router")).await;
    assert_eq!(set.as_deref(), Some(""));
    assert_eq!(bench.saved().await["exitNode"], "100.64.0.2");
    assert_eq!(bench.exit(&seen, "a", None).await, None, "an old menu");
    let seen = bench.saved().await;
    let cleared = bench.exit(&seen, "a", None).await;
    assert_eq!(cleared.as_deref(), Some("100.64.0.2"));

    for what in [
        "not applied",
        "off",
        "unknown",
        "no status",
        "starting",
        "moved",
    ] {
        let mut bench = joined().await;
        match what {
            "not applied" => bench.save(json!({"acceptRoutes": true})).await,
            "off" => {
                bench.save(json!({"enable": false})).await;
                bench.running.applied = Some(bench.saved().await);
            }
            "unknown" => bench.running.applied = None,
            "no status" => bench.running.status = None,
            "moved" => {
                let peers = &mut bench.running.status.as_mut().unwrap().peers;
                peers[0].addrs = vec!["100.64.0.9".into()];
            }
            _ => bench.running.status = status("starting", "a"),
        }
        let seen = bench.saved().await;
        let set = bench.exit(&seen, "a", Some("router")).await;
        assert_eq!(set, None, "{what}");
    }
}

#[tokio::test]
async fn an_exit_the_core_refused_is_put_back() {
    let (set, before) = ("100.64.0.2", "100.64.0.9");
    for (now, applied, left) in [
        (set, Applied::Fallback, before),
        (set, Applied::Unknown, set),
        ("100.64.0.3", Applied::Fallback, "100.64.0.3"),
    ] {
        let bench = bench(json!({"enable": true, "exitNode": now})).await;
        let undo = move |state: &mut State| tailnet::undo_exit(state, set, before, &applied);
        bench.app.state.change(undo).await.unwrap();
        assert_eq!(bench.saved().await["exitNode"], left);
    }
}

#[test]
fn the_default_hostname_is_the_first_name_with_a_letter_as_tailscale_writes_it() {
    let long = format!("{} b", "a".repeat(62));
    let cases: [(&[&str], &str); 10] = [
        (&["John's Mi_11.Pro", "M2011K2C"], "johns-mi-11-pro"),
        (&["(Pixel 8) "], "pixel-8"),
        (&["我的 Xiaomi 11"], "xiaomi-11"),
        (&[&long], &long[..62]),
        (&[&"b".repeat(80)], &"b".repeat(63)),
        (&["我的手机", "M2011K2C"], "m2011k2c"),
        (&["小米11", "M2011K2C"], "m2011k2c"),
        (&["", "Pixel 8"], "pixel-8"),
        (&["手机", ""], ""),
        (&[], ""),
    ];
    for (names, hostname) in cases {
        let names: Vec<_> = names.iter().map(|name| (*name).to_owned()).collect();
        assert_eq!(tailnet::default_hostname(&names), hostname, "{names:?}");
    }
}

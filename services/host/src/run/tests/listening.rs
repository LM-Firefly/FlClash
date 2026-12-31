use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use serde_json::json;

use super::core::Answer;
use super::{after, bench, quiet, Bench, Settings};
use crate::on_demand::{Action, Kind, Named, Network, OnDemand};
use crate::run::listening::Seen;
use crate::run::status::{Status, Takeover};

pub(super) fn wifi(ssid: &str) -> Option<Network> {
    Some(Network {
        kind: Kind::Wifi,
        ssid: Some(ssid.into()),
    })
}

pub(super) fn paused_in(ssid: &str) -> OnDemand {
    let ssid = ssid.into();
    let action = Action::Pause;
    OnDemand {
        enable: true,
        networks: vec![Named { ssid, action }],
        ..OnDemand::default()
    }
}

impl Bench {
    fn listens(&self) -> Vec<String> {
        let mut seen = self.core.seen();
        seen.retain(|call| call.starts_with("engine."));
        seen
    }
}

#[tokio::test(start_paused = true)]
async fn a_start_and_a_stop_do_not_wait_for_an_apply() {
    let mut bench = bench(Settings::default());
    bench.run.listening().set(true);
    bench.core.next("config.apply", Answer::Withheld);
    let core = bench.attach().await;
    let first = bench.run.open(core);
    quiet().await;
    let config = r#"config.apply {"config":1,"tun":false}"#;
    let init = r#"core.init {"home":"here"}"#;
    assert_eq!(bench.core.seen(), [init, config, "engine.start"]);
    bench.run.listening().set(false);
    quiet().await;
    assert_eq!(bench.core.seen(), ["engine.stop", "traffic.reset"]);
    bench
        .core
        .release("config.apply", Answer::Result(json!({"warnings": []})));
    first.await.unwrap();
    quiet().await;
    assert_eq!((bench.listens(), bench.status().running), (vec![], false));
}

#[tokio::test(start_paused = true)]
async fn it_rests_once_a_stop_is_answered() {
    let mut bench = bench(Settings::default());
    assert!(bench.run.listening().is_idle(), "there is no Core");
    bench.run.listening().set(true);
    bench.open().await;
    quiet().await;
    assert!(!bench.run.listening().is_idle());
    bench.core.next("engine.stop", Answer::Withheld);
    bench.run.listening().set(false);
    assert!(!bench.run.listening().is_idle());
    quiet().await;
    assert!(!bench.run.listening().is_idle(), "it is not answered");
    let stopped = Answer::Result(json!({}));
    bench.core.release("engine.stop", stopped);
    quiet().await;
    assert!(bench.run.listening().is_idle());
}

#[tokio::test(start_paused = true)]
async fn a_start_is_not_done_while_the_user_is_asked_for_the_tun() {
    let mut bench = bench(Settings::default());
    bench.run.listening().set(true);
    bench.open().await;
    quiet().await;
    assert!(bench.run.is_settled());
    let asks = |status: &mut Status| status.tun = Takeover::Pending;
    bench.run.shown().edit(asks);
    assert!(!bench.run.is_settled());
    bench.run.listening().set(false);
    quiet().await;
    assert!(bench.run.is_settled(), "a stop does not wait for the user");
}

#[tokio::test(start_paused = true)]
async fn a_developers_build_does_not_listen() {
    let mut bench = bench(Settings {
        listens: false,
        ..Settings::default()
    });
    bench.run.listening().set(true);
    bench.open().await;
    bench.run.listening().set(false);
    quiet().await;
    assert_eq!(bench.listens(), [""; 0]);
}

#[tokio::test(start_paused = true)]
async fn nothing_listens_on_an_excluded_network() {
    let mut bench = bench(Settings::default());
    let listening = |bench: &Bench, ssid: &str| bench.run.listening().network(wifi(ssid));
    bench.run.listening().on_demand(paused_in("home"));
    listening(&bench, "home");
    bench.run.listening().set(true);
    bench.open().await;
    let status = bench.status();
    assert!(status.running && status.suspended);
    after(1000).await;
    assert_eq!(bench.listens(), [""; 0]);

    listening(&bench, "cafe");
    after(500).await;
    assert_eq!(bench.listens(), [""; 0], "it may pass on to another");
    after(200).await;
    assert_eq!(bench.listens(), ["engine.start"]);
    assert!(!bench.status().suspended);

    listening(&bench, "home");
    after(300).await;
    listening(&bench, "cafe");
    after(1000).await;
    assert_eq!(bench.listens(), [""; 0], "it was only passing");

    bench.run.listening().on_demand(paused_in("cafe"));
    after(1000).await;
    assert_eq!(bench.core.seen(), ["engine.stop"], "the traffic is kept");
    assert!(bench.status().running);
    bench.run.listening().set(false);
    bench.run.listening().set(true);
    after(1000).await;
    assert_eq!(bench.listens(), [""; 0], "it is still excluded");
    bench.run.listening().set(false);
    after(1000).await;
    assert_eq!(bench.core.seen(), ["traffic.reset"]);

    for ssid in ["home", "cafe"] {
        listening(&bench, ssid);
        after(1000).await;
        assert_eq!(bench.core.seen(), [""; 0], "nothing is to listen");
    }
}

#[tokio::test(start_paused = true)]
async fn a_start_the_core_refuses_ends_the_run() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    let refusal = || Answer::Error(ApiError::rejected("the port is taken", false));
    bench.core.next("engine.start", refusal());
    bench.run.listening().set(true);
    assert!(bench.status().running && bench.status().started_at.is_some());
    quiet().await;
    let status = bench.status();
    assert!(!status.running && status.started_at.is_none());
    let notices = [("start_failed".to_owned(), json!("the port is taken"))];
    assert_eq!(bench.notices(), notices);

    bench.core.next("engine.start", Answer::Withheld);
    bench.run.listening().set(true);
    quiet().await;
    bench.run.listening().set(false);
    bench.run.listening().set(true);
    bench.core.release("engine.start", refusal());
    quiet().await;
    assert!(bench.status().running, "it was asked for again since");
    assert_eq!(bench.listens(), ["engine.start"; 3]);
    assert_eq!(bench.notices(), notices);
}

#[tokio::test(start_paused = true)]
async fn a_core_that_is_gone_ends_no_start_with_the_next() {
    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.core.next("engine.start", Answer::Withheld);
    bench.run.listening().set(true);
    quiet().await;
    bench.run.listening().lost();
    quiet().await;
    assert!(bench.status().running && !bench.status().ready);
    assert_eq!(bench.notices(), []);
}

fn unanswered() -> Answer {
    let late = ErrorData::Timeout { after: None };
    Answer::Error(ApiError::new(late, "no answer"))
}

#[tokio::test(start_paused = true)]
async fn a_start_without_an_answer_is_stopped_again() {
    let refused = || Answer::Error(ApiError::internal("no"));
    for stop in [Answer::Result(json!({})), unanswered(), refused()] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        bench.core.next("engine.start", Answer::Withheld);
        bench.core.next("engine.stop", stop);
        bench.run.listening().set(true);
        after(181_000).await;
        let status = bench.status();
        assert!(!status.running && status.started_at.is_none());
        assert_eq!(bench.listens(), ["engine.start", "engine.stop"]);
        let failed = "the Core did not answer";
        let notices = [("start_failed".to_owned(), json!(failed))];
        assert_eq!(bench.notices(), notices);

        bench.run.listening().set(true);
        quiet().await;
        assert_eq!(bench.listens(), ["engine.start"]);
        assert!(bench.status().running);
        assert_eq!(bench.notices(), notices);
    }
}

#[tokio::test(start_paused = true)]
async fn what_was_asked_during_a_start_without_an_answer_holds() {
    for again in [true, false] {
        let mut bench = bench(Settings::default());
        bench.open().await;
        bench.core.next("engine.start", Answer::Withheld);
        bench.run.listening().set(true);
        quiet().await;
        bench.run.listening().set(false);
        if again {
            bench.run.listening().set(true);
        }
        bench.core.release("engine.start", unanswered());
        quiet().await;
        let then = if again { "engine.start" } else { "engine.stop" };
        assert_eq!(bench.listens(), ["engine.start", then]);
        assert_eq!(bench.status().running, again);
        assert_eq!(bench.notices(), []);
    }

    let mut bench = bench(Settings::default());
    bench.open().await;
    bench.core.next("engine.start", unanswered());
    bench.core.next("engine.stop", Answer::Withheld);
    bench.run.listening().set(true);
    after(1000).await;
    bench.run.listening().set(true);
    bench.core.release("engine.stop", Answer::Result(json!({})));
    quiet().await;
    let calls = ["engine.start", "engine.stop", "engine.start"];
    assert_eq!(bench.listens(), calls);
    assert!(bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn a_network_is_no_excuse_for_a_core_that_does_not_answer() {
    let mut bench = bench(Settings::default());
    let network = |bench: &Bench, ssid: &str| bench.run.listening().network(wifi(ssid));
    bench.run.listening().on_demand(paused_in("home"));
    bench.run.listening().set(true);
    bench.open().await;
    bench.core.next("engine.stop", unanswered());
    network(&bench, "home");
    after(1000).await;
    network(&bench, "cafe");
    after(1000).await;
    assert_eq!(bench.listens(), ["engine.stop", "engine.start"]);
    assert!(bench.status().running);
    assert_eq!(bench.notices(), []);

    network(&bench, "home");
    after(1000).await;
    bench.core.next("engine.start", unanswered());
    network(&bench, "cafe");
    after(1000).await;
    let calls = ["engine.stop", "engine.start", "engine.stop"];
    assert_eq!(bench.listens(), calls);
    assert!(!bench.status().running);
    let failed = ("start_failed".to_owned(), json!("no answer"));
    assert_eq!(bench.notices(), [failed]);
}

#[tokio::test(start_paused = true)]
async fn a_start_refused_on_the_way_back_ends_the_run() {
    let mut bench = bench(Settings::default());
    let network = |bench: &Bench, ssid: &str| bench.run.listening().network(wifi(ssid));
    bench.run.listening().on_demand(paused_in("home"));
    bench.run.listening().set(true);
    bench.open().await;
    network(&bench, "home");
    after(1000).await;
    let taken = ApiError::rejected("the port is taken", false);
    bench.core.next("engine.start", Answer::Error(taken));
    network(&bench, "cafe");
    after(5000).await;
    let calls = ["engine.stop", "engine.start", "traffic.reset"];
    assert_eq!(bench.core.seen(), calls);
    let status = bench.status();
    assert!(!status.running && status.started_at.is_none());
    let failed = ("start_failed".to_owned(), json!("the port is taken"));
    assert_eq!(bench.notices(), [failed]);

    bench.run.listening().set(true);
    after(1000).await;
    assert_eq!(bench.listens(), ["engine.start"]);
    assert!(bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn a_stop_nobody_asked_for_is_sent_again_once_the_user_asks() {
    let mut bench = bench(Settings::default());
    bench.run.listening().on_demand(paused_in("home"));
    bench.run.listening().set(true);
    bench.open().await;
    bench.core.next("engine.stop", unanswered());
    bench.run.listening().network(wifi("home"));
    after(5000).await;
    assert_eq!(bench.listens(), ["engine.stop"]);
    bench.run.listening().set(false);
    after(5000).await;
    assert_eq!(bench.core.seen(), ["engine.stop", "traffic.reset"]);
    assert_eq!(bench.notices(), []);
}

#[tokio::test(start_paused = true)]
async fn a_core_that_refuses_to_stop_still_runs() {
    for answers in [true, false] {
        let mut bench = bench(Settings::default());
        bench.run.listening().set(true);
        bench.open().await;
        let since = bench.status().started_at;
        let (error, told) = match answers {
            true => (Answer::Error(ApiError::internal("no")), "no"),
            false => (unanswered(), "no answer"),
        };
        bench.core.next("engine.stop", error);
        bench.core.next("engine.stop", unanswered());
        bench.run.listening().set(false);
        after(5000).await;
        let sent = if answers { 1 } else { 2 };
        assert_eq!(bench.core.count("engine.stop"), sent);
        let status = bench.status();
        assert_eq!(status.running, answers);
        assert_eq!(status.started_at, since.filter(|_| answers));
        assert_eq!(bench.notices(), [("stop_failed".to_owned(), json!(told))]);
        let reset = bench.core.count("traffic.reset") == 1;
        assert_eq!(reset, !answers, "one that still runs still counts");
        if !answers {
            bench.run.listening().set(false);
            after(5000).await;
            assert_eq!(bench.core.count("engine.stop"), 3, "it may listen yet");
        }
    }
}

#[tokio::test(start_paused = true)]
async fn the_next_core_listens_if_the_last_was_to() {
    for (stopped, excluded) in [(false, false), (true, false), (false, true)] {
        let mut bench = bench(Settings::default());
        bench.run.listening().on_demand(paused_in("home"));
        bench.run.listening().set(true);
        bench.open().await;
        bench.lose().await;
        bench.run.listening().closed();
        let status = bench.status();
        assert!(!status.running && status.started_at.is_none());
        if stopped {
            bench.run.listening().set(false);
        }
        if excluded {
            bench.run.listening().network(wifi("home"));
        }
        let core = bench.attach().await;
        bench.run.open(core).await.unwrap();
        after(1000).await;
        let expected = match stopped || excluded {
            true => vec![],
            false => vec!["engine.start"],
        };
        assert_eq!(bench.listens(), expected);
        assert_eq!(bench.status().running, !stopped);
    }
}

#[tokio::test(start_paused = true)]
async fn a_run_is_ready_without_its_core_until_the_user_stops_it() {
    let mut bench = bench(Settings::default());
    bench.run.listening().set(true);
    bench.open().await;
    bench.lose().await;
    quiet().await;
    assert!(bench.status().ready, "the VPN is kept for the next Core");
    bench.run.listening().set(false);
    quiet().await;
    assert!(!bench.status().ready);
}

#[tokio::test(start_paused = true)]
async fn what_was_asked_as_the_core_went_is_left_to_the_next() {
    for (starting, then_stopped) in [(true, false), (true, true), (false, false)] {
        let mut bench = bench(Settings::default());
        bench.run.listening().set(!starting);
        bench.open().await;
        let method = if starting {
            "engine.start"
        } else {
            "engine.stop"
        };
        bench.core.next(method, Answer::Withheld);
        bench.run.listening().set(starting);
        quiet().await;
        assert_eq!(bench.listens(), [method]);
        bench.lose().await;
        bench.run.listening().closed();
        quiet().await;
        assert!(!bench.status().running);
        assert_eq!(bench.notices(), [], "the lost Core is told by itself");
        if then_stopped {
            bench.run.listening().set(false);
        }

        let core = bench.attach().await;
        bench.run.open(core).await.unwrap();
        quiet().await;
        let listens = starting && !then_stopped;
        let expected = if listens {
            vec!["engine.start"]
        } else {
            vec![]
        };
        assert_eq!(bench.listens(), expected);
        assert_eq!(bench.status().running, listens);
    }
}

#[tokio::test(start_paused = true)]
async fn a_core_that_could_not_be_opened_listens_once_it_is() {
    let mut bench = bench(Settings::default());
    bench.run.listening().set(true);
    let core = bench.attach().await;
    let failure = Answer::Error(ApiError::internal("no"));
    bench.core.next("engine.state", failure);
    assert!(bench.run.open(core.clone()).await.is_err());
    assert!(bench.run.apply(true).await.is_err());
    quiet().await;
    assert_eq!(bench.listens(), [""; 0]);
    bench.run.open(core).await.unwrap();
    quiet().await;
    let since = bench.status().started_at;
    std::thread::sleep(Duration::from_millis(5));
    bench.run.apply(true).await.unwrap();
    quiet().await;
    assert_eq!(bench.listens(), ["engine.start"]);
    assert_eq!(bench.status().started_at, since);
}

/// One that runs where it would be paused.
async fn resumed() -> Bench {
    let mut bench = bench(Settings::default());
    bench.run.listening().on_demand(paused_in("home"));
    bench.run.listening().network(wifi("home"));
    bench.run.listening().set(true);
    bench.open().await;
    quiet().await;
    assert_eq!(bench.listens(), [""; 0]);
    bench.run.listening().resume(true).unwrap();
    quiet().await;
    assert_eq!(bench.listens(), ["engine.start"], "it is not waited for");
    let status = bench.status();
    assert!(status.resumed && !status.suspended && status.network == wifi("home"));
    bench
}

#[tokio::test(start_paused = true)]
async fn a_run_is_resumed_until_the_network_is_left() {
    let bench = resumed().await;
    let listening = bench.run.listening();
    listening.network(None);
    assert!(bench.status().resumed && bench.status().network.is_none());
    listening.network(wifi("home"));
    after(1000).await;
    assert_eq!(bench.listens(), [""; 0]);
    assert!(bench.status().resumed);

    let nameless = Network {
        kind: Kind::Wifi,
        ssid: None,
    };
    for other in [wifi("cafe"), Some(nameless)] {
        let bench = resumed().await;
        bench.run.listening().network(other);
        assert!(!bench.status().resumed);
        bench.run.listening().network(wifi("home"));
        after(1000).await;
        assert_eq!(bench.listens(), ["engine.stop"]);
        assert!(bench.status().suspended);
    }
}

#[tokio::test(start_paused = true)]
async fn what_the_user_asks_for_takes_a_resume_back() {
    let bench = resumed().await;
    bench.run.listening().resume(false).unwrap();
    quiet().await;
    assert_eq!(bench.listens(), ["engine.stop"], "it is not waited for");
    assert!(bench.status().suspended && !bench.status().resumed);

    let bench = resumed().await;
    bench.run.listening().set(true);
    assert!(bench.status().resumed, "it runs already");
    bench.run.listening().set(false);
    bench.run.listening().set(true);
    after(1000).await;
    assert_eq!(bench.listens(), ["engine.stop"]);
    assert!(bench.status().suspended && !bench.status().resumed);
}

#[tokio::test(start_paused = true)]
async fn only_an_edit_of_this_network_takes_a_resume_back() {
    let bench = resumed().await;
    let mut rules = paused_in("home");
    rules.cellular = Action::Pause;
    bench.run.listening().on_demand(rules.clone());
    assert!(bench.status().resumed);
    for off in [paused_in("cafe"), OnDemand::default()] {
        bench.run.listening().on_demand(off);
        assert!(!bench.status().resumed && !bench.status().suspended);
        bench.run.listening().on_demand(rules.clone());
        assert!(bench.status().suspended);
        bench.run.listening().resume(true).unwrap();
        assert!(bench.status().resumed);
    }
}

#[tokio::test(start_paused = true)]
async fn a_run_the_system_holds_down_is_never_shown_as_going_on() {
    let bench = bench(Settings {
        starts_run: false,
        listens: false,
        ..Settings::default()
    });
    let before = bench.topics.rev();
    bench.run.listening().observed(Seen {
        since: None,
        paused: false,
        network: None,
        resumed: false,
        tunnel_up: false,
        stays_up: false,
        held: Some(true),
    });
    let status = bench.status();
    assert!(status.running && status.suspended);
    assert_eq!(bench.topics.rev(), before + 1, "it is shown once");
}

#[tokio::test(start_paused = true)]
async fn a_run_is_not_resumed_where_leaving_cannot_be_told() {
    let bench = bench(Settings::default());
    let rules = OnDemand {
        enable: true,
        wifi: Action::Pause,
        ..OnDemand::default()
    };
    bench.run.listening().on_demand(rules);
    let nameless = Network {
        kind: Kind::Wifi,
        ssid: None,
    };
    bench.run.listening().network(Some(nameless));
    bench.run.listening().set(true);
    assert!(bench.status().suspended);
    assert!(bench.run.listening().resume(true).is_err());
    assert!(!bench.status().resumed && bench.status().suspended);
}

#[tokio::test(start_paused = true)]
async fn a_vpn_that_stays_up_sends_everything_direct() {
    let bench = resumed().await;
    bench.run.listening().stays_up(true);
    after(1000).await;
    assert!(!bench.status().direct);
    bench.run.listening().resume(false).unwrap();
    quiet().await;
    assert!(bench.status().direct && bench.status().suspended);
    bench.run.listening().network(wifi("cafe"));
    after(300).await;
    assert!(bench.status().direct, "it may pass on to another");
    after(400).await;
    assert!(!bench.status().direct);
    assert_eq!(bench.listens(), [""; 0], "it goes on");

    bench.run.listening().network(wifi("home"));
    after(1000).await;
    bench.run.listening().stays_up(false);
    after(1000).await;
    assert_eq!(bench.listens(), ["engine.stop"]);
    assert!(!bench.status().direct && bench.status().running);
}

#[tokio::test(start_paused = true)]
async fn a_run_that_ends_by_itself_is_not_resumed_any_more() {
    let bench = resumed().await;
    bench.run.listening().set(false);
    bench.run.listening().set(true);
    let refusal = ApiError::rejected("the port is taken", false);
    bench.core.next("engine.start", Answer::Error(refusal));
    after(1000).await;
    bench.run.listening().resume(true).unwrap();
    quiet().await;
    let status = bench.status();
    assert!(!status.running && !status.resumed);
}

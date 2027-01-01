mod quality;

use std::collections::BTreeSet;
use std::mem;
use std::slice::from_ref;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{RouteStamp, ServiceItem};
use futures_util::future::{pending, BoxFuture, FutureExt};
use query::exits::Exit;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tokio::sync::mpsc::UnboundedSender;
use tokio::sync::oneshot;
use tokio::task::JoinSet;
use tokio::time::{advance, sleep, Instant};

use super::quality::{Failure, Why};
use super::route::Heard;
use super::routed::{Event, Found, Kept, Route, Routed, Target, Told};
use super::{Asks, Checked, Checks, Probes, REFRESH, RESUMED, WATCH};
use crate::ip_qualities::{IpQuality, IpType, Report, Source};
use crate::run::tests::quiet;
use crate::topics::Topics;

/// The session, then what the Core counts and whether it listens.
type At = (Option<u64>, u64, u64, bool);

const BEGUN: At = (Some(1), 1, 1, true);

#[derive(Default)]
struct Core {
    at: Option<At>,
    heard: Option<UnboundedSender<Heard>>,
    opened: usize,
    asked: Vec<Asked>,
    /// Each with whether what is stored was to be passed over.
    qualities: Vec<(String, bool, oneshot::Sender<Checked>)>,
}

struct Asked {
    target: Target,
    route: Route,
    reuse: Option<String>,
    reply: oneshot::Sender<Told>,
}

fn said((session, epoch, version, running): At) -> Heard {
    let stamp = RouteStamp {
        epoch,
        version,
        running,
    };
    Heard::Said(session, stamp)
}

impl Asks for Arc<Mutex<Core>> {
    fn quality(&self, ip: String, skips_stored: bool) -> BoxFuture<'static, Checked> {
        let (reply, checked) = oneshot::channel();
        lock(self).qualities.push((ip, skips_stored, reply));
        checked
            .map(|checked| checked.unwrap_or(Err(vec![])))
            .boxed()
    }

    fn route(&self, heard: UnboundedSender<Heard>) -> BoxFuture<'static, ()> {
        let core = self.clone();
        let following = async move {
            {
                let mut core = lock(&core);
                core.opened += 1;
                if let Some(at) = core.at {
                    let _ = heard.send(said(at));
                }
                core.heard = Some(heard);
            }
            pending().await
        };
        following.boxed()
    }

    fn routed(&self, target: Target, route: Route, kept: Option<Kept>) -> BoxFuture<'static, Told> {
        let (reply, told) = oneshot::channel();
        lock(self).asked.push(Asked {
            target,
            route,
            reuse: kept.map(|kept| kept.route),
            reply,
        });
        told.map(Result::unwrap_or_default).boxed()
    }
}

struct App {
    probes: Probes,
    topics: Arc<Topics>,
    core: Arc<Mutex<Core>>,
    _work: JoinSet<()>,
}

fn service(name: &str) -> Target {
    Target::Service(name.to_owned())
}

fn outbound(node: &str) -> Target {
    Target::Outbound(node.to_owned())
}

fn named(targets: &[Target]) -> Json {
    let (mut services, mut outbounds) = (vec![], vec![]);
    for target in targets {
        match target {
            Target::Service(name) => services.push(name),
            Target::Outbound(node) => outbounds.push(node),
        }
    }
    json!({"services": services, "outbounds": outbounds})
}

fn check(status: &str, under: (u64, u64)) -> Told {
    let item = json!({"name": "s", "status": status, "checkedAt": 0, "epoch": 0, "version": 0});
    let item: ServiceItem = serde_json::from_value(item).unwrap();
    Told {
        found: Some(Found::Check(item)),
        under: Some(under),
        timed_out: status == "timeout",
        ..Told::default()
    }
}

fn exit(ip: &str, under: (u64, u64)) -> Told {
    let exit = Exit {
        ip: ip.to_owned(),
        country_code: "US".to_owned(),
    };
    Told {
        found: Some(Found::Exit(exit)),
        under: Some(under),
        route: Some(format!("to {ip}")),
        ..Told::default()
    }
}

async fn pass(milliseconds: u64) {
    sleep(Duration::from_millis(milliseconds)).await;
}

impl App {
    fn at(at: Option<At>) -> Self {
        let (topics, core) = (Arc::<Topics>::default(), Arc::<Mutex<Core>>::default());
        lock(&core).at = at;
        let (probes, messages) = Probes::new();
        let mut work = JoinSet::new();
        work.spawn(Checks::new(core.clone(), topics.clone()).run(messages));
        App {
            probes,
            topics,
            core,
            _work: work,
        }
    }

    /// With each answered under the route there is, and no pause left.
    async fn answered(targets: &[Target]) -> Self {
        let app = App::at(Some(BEGUN));
        app.watch(targets);
        pass(301).await;
        for asked in app.asked().await {
            let told = match &asked.target {
                Target::Service(_) => check("available", (1, 1)),
                Target::Outbound(_) => exit("1.1.1.1", (1, 1)),
            };
            asked.reply.send(told).ok().unwrap();
        }
        pass(5000).await;
        assert!(app.is_quiet().await);
        app
    }

    /// With the first answer a failure that is on show.
    async fn failed(target: &Target) -> Self {
        let app = App::at(Some(BEGUN));
        app.watch(from_ref(target));
        pass(301).await;
        app.fails(true).await;
        assert_eq!(app.state(target), "failed");
        app
    }

    fn call(&self, client: u64, name: &str, params: &Json) {
        let params = RawValue::from_string(params.to_string()).unwrap();
        self.probes.call(client, name, Some(&params)).unwrap();
    }

    fn watches(&self, client: u64, is_shown: bool, targets: &[Target]) {
        let mut params = named(targets);
        params["shown"] = is_shown.into();
        self.call(client, WATCH, &params);
    }

    fn watch(&self, targets: &[Target]) {
        self.watches(1, true, targets);
    }

    fn refresh(&self, targets: &[Target]) {
        self.call(1, REFRESH, &named(targets));
    }

    fn tell(&self, heard: Heard) {
        let core = lock(&self.core);
        core.heard.as_ref().unwrap().send(heard).ok().unwrap();
    }

    fn turn(&self, at: At) {
        lock(&self.core).at = Some(at);
        self.tell(said(at));
    }

    fn is_followed(&self) -> bool {
        let core = lock(&self.core);
        core.heard.as_ref().is_some_and(|heard| !heard.is_closed())
    }

    async fn asked(&self) -> Vec<Asked> {
        quiet().await;
        mem::take(&mut lock(&self.core).asked)
    }

    async fn is_quiet(&self) -> bool {
        self.asked().await.is_empty()
    }

    async fn one(&self) -> Asked {
        let mut asked = self.asked().await;
        assert_eq!(asked.len(), 1);
        asked.remove(0)
    }

    async fn answers(&self, told: Told) {
        self.one().await.reply.send(told).ok().unwrap();
        quiet().await;
    }

    async fn fails(&self, timed_out: bool) {
        let told = Told {
            timed_out,
            ..Told::default()
        };
        self.answers(told).await;
    }

    fn entry(&self, target: &Target) -> Json {
        let shown: Json = serde_json::from_slice(&self.topics.watch().0).unwrap();
        let shown = &shown["topics"]["probes"];
        match target {
            Target::Service(name) => shown["services"][name].clone(),
            Target::Outbound(node) => shown["outbounds"][node].clone(),
        }
    }

    /// Empty where nothing is shown.
    fn state(&self, target: &Target) -> String {
        let state = self.entry(target)["state"].take();
        state.as_str().unwrap_or_default().to_owned()
    }

    fn has_value(&self, target: &Target) -> bool {
        !self.entry(target)["found"].is_null()
    }
}

#[tokio::test(start_paused = true)]
async fn a_target_has_one_request_out_whoever_watches_it() {
    let (app, s) = (App::at(Some(BEGUN)), service("s"));
    app.watch(from_ref(&s));
    app.watches(2, true, from_ref(&s));
    pass(301).await;
    let asked = app.one().await;
    app.refresh(from_ref(&s));
    app.probes.left(2);
    assert!(app.is_quiet().await);
    assert_eq!(app.state(&s), "asking");
    asked.reply.send(check("available", (1, 1))).ok().unwrap();
    quiet().await;
    assert_eq!(app.state(&s), "found");
    pass(600_000).await;
    assert!(app.is_quiet().await, "it stands while the route does");
}

#[tokio::test(start_paused = true)]
async fn only_a_refresh_asks_for_what_nobody_watches() {
    let (s, other) = (service("s"), service("other"));
    let app = App::answered(from_ref(&s)).await;
    assert_eq!(app.entry(&other), Json::Null);
    app.refresh(from_ref(&other));
    let asked = app.one().await;
    assert_eq!(asked.target, other);
    asked.reply.send(Told::default()).ok().unwrap();
    quiet().await;
    assert_eq!(app.state(&other), "failed", "without a second try");
    pass(600_000).await;
    assert!(app.is_quiet().await);
}

#[tokio::test(start_paused = true)]
async fn a_refresh_leaves_the_last_answer_on_show() {
    let exit_now = outbound("");
    let app = App::answered(from_ref(&exit_now)).await;
    app.refresh(from_ref(&exit_now));
    let asked = app.one().await;
    assert_eq!(asked.reuse, None, "the user wants it asked in full");
    assert_eq!(app.state(&exit_now), "asking");
    assert!(app.has_value(&exit_now));
}

#[tokio::test(start_paused = true)]
async fn a_move_drops_every_answer_and_a_new_version_lets_the_core_judge() {
    let exit_now = outbound("");
    for (what, at) in [
        ("epoch", Some((Some(1), 2, 1, true))),
        ("listeners", Some((Some(1), 1, 1, false))),
        (
            "another Core with the same counters",
            Some((Some(2), 1, 1, true)),
        ),
        ("network", None),
        ("version", Some((Some(1), 1, 2, true))),
    ] {
        let app = App::answered(from_ref(&exit_now)).await;
        match at {
            Some(at) => app.turn(at),
            None => app.probes.network_changed(),
        }
        quiet().await;
        assert_eq!(app.state(&exit_now), "asking", "{what}");
        assert!(!app.has_value(&exit_now), "{what}");
        pass(300).await;
        let reuse = app.one().await.reuse;
        let kept = (what == "version").then_some("to 1.1.1.1");
        assert_eq!(reuse.as_deref(), kept, "{what}");
    }
}

#[tokio::test(start_paused = true)]
async fn an_answer_from_before_the_core_was_away_never_comes_back() {
    let s = service("s");
    let app = App::answered(from_ref(&s)).await;
    app.tell(Heard::Unknown);
    app.turn(BEGUN);
    quiet().await;
    assert_eq!(app.state(&s), "asking");
    pass(300).await;
    app.one().await;
}

#[tokio::test(start_paused = true)]
async fn what_nobody_watches_is_dropped_by_a_move() {
    let (s, other) = (service("s"), service("other"));
    for at in [(Some(1), 2, 1, true), (Some(1), 1, 2, true)] {
        let app = App::answered(&[s.clone(), other.clone()]).await;
        app.watch(from_ref(&other));
        quiet().await;
        assert_eq!(app.state(&s), "found", "a page opened again has it");
        app.turn(at);
        pass(400).await;
        assert_eq!(app.entry(&s), Json::Null);
        assert_eq!(app.one().await.target, other);
    }
}

#[tokio::test(start_paused = true)]
async fn a_burst_is_asked_once_from_its_first_change() {
    let s = service("s");
    let app = App::answered(from_ref(&s)).await;
    app.turn((Some(1), 2, 1, true));
    pass(200).await;
    app.turn((Some(1), 3, 1, false));
    pass(98).await;
    assert!(app.is_quiet().await);
    pass(1).await;
    let asked = app.one().await;
    assert!(!asked.route.is_proxied, "it is asked as the burst left it");
    pass(1000).await;
    assert!(app.is_quiet().await);
}

#[tokio::test(start_paused = true)]
async fn a_route_that_keeps_moving_is_asked_every_five_seconds() {
    let exit_now = outbound("");
    let app = App::answered(from_ref(&exit_now)).await;
    app.turn((Some(1), 1, 2, true));
    pass(301).await;
    app.answers(exit("1.1.1.1", (1, 2))).await;
    for version in 3..7 {
        app.turn((Some(1), 1, version, true));
        pass(1000).await;
        assert!(app.is_quiet().await, "{version}");
    }
    pass(1000).await;
    app.answers(exit("1.1.1.1", (1, 6))).await;
    app.turn((Some(1), 2, 6, true));
    pass(301).await;
    app.one().await;
}

#[tokio::test(start_paused = true)]
async fn a_pause_that_ends_between_two_looks_still_wakes() {
    let core = Arc::<Mutex<Core>>::default();
    let s = service("s");
    let watched = BTreeSet::from([s]);
    let mut routed = Routed::default();
    routed.follow(&core, true, &watched);
    routed.take(Event::Heard(said(BEGUN)));
    advance(Duration::from_millis(300)).await;
    routed.follow(&core, true, &watched);
    let asked = lock(&core).asked.remove(0);
    asked.reply.send(check("available", (1, 1))).ok().unwrap();
    let told = routed.next().await;
    routed.take(told);
    routed.take(Event::Heard(said((Some(1), 1, 2, true))));
    advance(Duration::from_millis(300)).await;
    routed.follow(&core, true, &watched);
    assert!(lock(&core).asked.is_empty());
    advance(Duration::from_secs(5)).await;
    assert!(routed.due().is_some_and(|at| at <= Instant::now()));
    routed.follow(&core, true, &watched);
    assert_eq!(lock(&core).asked.len(), 1);
}

#[tokio::test(start_paused = true)]
async fn only_no_answer_and_two_of_the_statuses_are_failures() {
    let s = service("s");
    for (status, state) in [
        ("available", "found"),
        ("unavailable", "found"),
        ("region_restricted", "found"),
        ("timeout", "failed"),
        ("failed", "failed"),
        ("", "failed"),
    ] {
        let app = App::at(Some(BEGUN));
        app.watch(from_ref(&s));
        pass(301).await;
        app.fails(true).await;
        app.refresh(from_ref(&s));
        match status {
            "" => app.fails(false).await,
            status => app.answers(check(status, (1, 1))).await,
        }
        assert_eq!(app.state(&s), state, "{status}");
        assert_eq!(app.has_value(&s), !status.is_empty(), "{status}");
    }
}

#[tokio::test(start_paused = true)]
async fn an_early_failure_shows_once_a_second_agrees() {
    for target in [service("s"), outbound("")] {
        for agrees in [true, false] {
            let app = App::at(Some(BEGUN));
            app.watch(from_ref(&target));
            pass(301).await;
            app.fails(false).await;
            assert_eq!(app.state(&target), "asking");
            pass(990).await;
            assert!(app.is_quiet().await);
            pass(10).await;
            match agrees {
                true => app.fails(false).await,
                false => app.answers(exit("1.1.1.1", (1, 1))).await,
            }
            let state = if agrees { "failed" } else { "found" };
            assert_eq!(app.state(&target), state);
        }
    }
}

#[tokio::test(start_paused = true)]
async fn a_failure_the_route_moved_under_confirms_nothing() {
    let s = service("s");
    let app = App::at(Some(BEGUN));
    app.watch(from_ref(&s));
    pass(301).await;
    app.fails(false).await;
    pass(500).await;
    app.turn((Some(1), 2, 1, true));
    pass(301).await;
    app.fails(false).await;
    assert_eq!(app.state(&s), "asking", "it is the first of this route");
    pass(1000).await;
    app.fails(false).await;
    assert_eq!(app.state(&s), "failed");
}

#[tokio::test(start_paused = true)]
async fn a_failed_service_is_checked_again_while_it_can_be_seen() {
    let s = service("s");
    let app = App::failed(&s).await;
    for minutes in [1, 2, 5, 5] {
        pass(minutes * 60_000 - 100).await;
        assert!(app.is_quiet().await, "{minutes}");
        pass(100).await;
        let asked = app.one().await;
        assert_eq!(app.state(&s), "failed", "it stays on show meanwhile");
        asked.reply.send(Told::default()).ok().unwrap();
        quiet().await;
    }
    app.watches(1, false, from_ref(&s));
    pass(600_000).await;
    assert!(app.is_quiet().await);

    let app = App::failed(&outbound("")).await;
    pass(600_000).await;
    assert!(app.is_quiet().await, "an exit waits for a reason");
}

#[tokio::test(start_paused = true)]
async fn an_answer_too_old_twice_is_a_failure_and_a_newer_one_reads_the_route() {
    let s = service("s");
    let app = App::at(Some((Some(1), 2, 2, true)));
    app.watch(from_ref(&s));
    pass(301).await;
    app.answers(check("available", (1, 2))).await;
    assert_eq!(app.state(&s), "asking");
    pass(300).await;
    app.answers(check("available", (1, 2))).await;
    assert_eq!(app.state(&s), "failed");
    assert!(!app.has_value(&s));
    assert_eq!(lock(&app.core).opened, 1);

    for under in [(2, 1), (1, 2)] {
        let app = App::at(Some(BEGUN));
        app.watch(from_ref(&s));
        pass(301).await;
        app.answers(check("available", under)).await;
        assert_eq!(lock(&app.core).opened, 2, "{under:?}");
        assert_eq!(app.state(&s), "asking");
    }
}

#[tokio::test(start_paused = true)]
async fn a_node_the_user_switched_to_is_asked_at_once() {
    let exit_now = outbound("");
    let app = App::answered(from_ref(&exit_now)).await;
    app.probes.picked();
    assert!(
        app.is_quiet().await,
        "an answer waits for the route to move"
    );
    app.refresh(from_ref(&exit_now));
    let out = app.one().await;
    app.probes.picked();
    app.answers(exit("2.2.2.2", (1, 1))).await;
    assert!(out.reply.is_closed(), "it is asked in place of the one out");
    assert_eq!(app.entry(&exit_now)["found"]["ip"], "2.2.2.2");

    app.refresh(from_ref(&exit_now));
    app.fails(true).await;
    app.probes.picked();
    app.fails(false).await;
    app.probes.picked();
    app.answers(exit("3.3.3.3", (1, 1))).await;
    assert_eq!(app.state(&exit_now), "found");

    app.turn((Some(1), 2, 1, true));
    pass(301).await;
    app.answers(exit("3.3.3.3", (1, 1))).await;
    app.probes.picked();
    app.answers(exit("3.3.3.3", (1, 1))).await;
    assert_eq!(
        app.state(&exit_now),
        "failed",
        "too old twice, all the same"
    );
}

#[tokio::test(start_paused = true)]
async fn coming_to_the_front_asks_again_for_what_failed() {
    let exit_now = outbound("");
    let app = App::failed(&exit_now).await;
    pass(5000).await;
    app.call(1, RESUMED, &json!({}));
    app.answers(exit("1.1.1.1", (1, 1))).await;
    pass(5000).await;
    app.call(1, RESUMED, &json!({}));
    assert!(app.is_quiet().await, "a route tells of its moves");

    app.turn((None, 0, 0, false));
    pass(301).await;
    app.answers(exit("1.1.1.1", (0, 0))).await;
    pass(5000).await;
    app.call(1, RESUMED, &json!({}));
    app.one().await;
    assert!(app.has_value(&exit_now), "without a Core nothing tells");
}

#[tokio::test(start_paused = true)]
async fn nothing_is_asked_or_followed_while_no_client_can_be_seen() {
    let s = service("s");
    let app = App::answered(from_ref(&s)).await;
    assert!(app.is_followed());
    app.watches(1, false, from_ref(&s));
    app.probes.network_changed();
    pass(10_000).await;
    assert!(app.is_quiet().await);
    assert!(!app.is_followed());
    app.watch(from_ref(&s));
    app.one().await;
    assert!(app.is_followed());
    app.probes.left(1);
    quiet().await;
    assert!(!app.is_followed());
}

#[tokio::test(start_paused = true)]
async fn nothing_is_asked_before_the_route_is_known() {
    let (s, other) = (service("s"), service("other"));
    let app = App::at(None);
    app.watch(from_ref(&s));
    app.refresh(from_ref(&other));
    pass(10_000).await;
    assert!(app.is_quiet().await);
    app.turn(BEGUN);
    assert_eq!(app.one().await.target, other, "a refresh does not settle");
    pass(300).await;
    let asked = app.one().await;
    app.tell(Heard::Unknown);
    quiet().await;
    asked.reply.send(check("available", (1, 1))).ok().unwrap();
    quiet().await;
    assert_eq!(app.state(&s), "asking");
}

#[tokio::test(start_paused = true)]
async fn a_target_left_before_it_was_asked_is_not_left_loading() {
    let (s, other) = (service("s"), service("other"));
    let app = App::answered(&[s.clone(), other.clone()]).await;
    app.turn((Some(1), 2, 1, true));
    quiet().await;
    assert_eq!(app.state(&s), "asking");
    app.watch(from_ref(&other));
    pass(301).await;
    assert_eq!(app.one().await.target, other);
    assert_eq!(app.entry(&s), Json::Null);
}

#[tokio::test(start_paused = true)]
async fn the_current_exit_answers_for_the_node_it_left_by() {
    let (exit_now, node) = (outbound(""), outbound("n"));
    let app = App::answered(&[exit_now.clone(), node.clone()]).await;
    app.refresh(&[exit_now.clone(), node.clone()]);
    let [of_exit, of_node] = app.asked().await.try_into().ok().unwrap();
    assert_eq!(of_exit.target, exit_now);
    let told = Told {
        node: Some("n".to_owned()),
        ..exit("4.4.4.4", (1, 1))
    };
    of_exit.reply.send(told).ok().unwrap();
    quiet().await;
    assert!(of_node.reply.is_closed());
    for target in [&exit_now, &node] {
        assert_eq!(app.state(target), "found");
        assert_eq!(app.entry(target)["found"]["ip"], "4.4.4.4");
    }
}

#[tokio::test(start_paused = true)]
async fn without_a_core_only_the_current_exit_is_asked() {
    let (exit_now, node, s) = (outbound(""), outbound("n"), service("s"));
    let app = App::at(Some((None, 0, 0, false)));
    app.watch(&[exit_now.clone(), node.clone(), s.clone()]);
    pass(301).await;
    app.answers(exit("1.1.1.1", (0, 0))).await;
    assert_eq!(app.state(&exit_now), "found");
    pass(10_000).await;
    assert!(app.is_quiet().await);
    assert_eq!([app.entry(&node), app.entry(&s)], [Json::Null, Json::Null]);
}

/// What the interface sends and reads, which it checks against the same file.
#[tokio::test(start_paused = true)]
async fn the_interface_and_the_host_name_the_same_fields() {
    let sample: Json =
        serde_json::from_str(include_str!("../../../../tests/wire/probes.json")).unwrap();
    let targets: super::Targets = serde_json::from_value(sample["watch"].clone()).unwrap();
    assert!(targets.shown);
    assert_eq!(targets.services, BTreeSet::from(["claude".to_owned()]));
    assert_eq!(
        targets.outbounds,
        BTreeSet::from([String::new(), "n".to_owned()])
    );
    assert_eq!(targets.qualities.len(), 2);

    let app = App::at(Some(BEGUN));
    app.watch(&[service("claude"), outbound(""), outbound("n")]);
    pass(301).await;
    for asked in app.asked().await {
        let told = match &asked.target {
            Target::Service(_) => {
                let item = sample["topic"]["services"]["claude"]["found"].clone();
                let found = Some(Found::Check(serde_json::from_value(item).unwrap()));
                Told {
                    found,
                    under: Some((1, 1)),
                    ..Told::default()
                }
            }
            Target::Outbound(node) if node.is_empty() => exit("1.1.1.1", (1, 1)),
            Target::Outbound(_) => Told {
                timed_out: true,
                ..Told::default()
            },
        };
        asked.reply.send(told).ok().unwrap();
    }
    quiet().await;
    for (kind, target) in [
        ("services", "claude"),
        ("outbounds", ""),
        ("outbounds", "n"),
    ] {
        let shown = app.entry(&match kind {
            "services" => service(target),
            _ => outbound(target),
        });
        assert_eq!(shown, sample["topic"][kind][target], "{kind} {target}");
    }
    let sources = [
        Source::IdentMe,
        Source::IpApiCom,
        Source::IpQuery,
        Source::IpLocate,
        Source::ProxyCheck,
        Source::IpApiIs,
    ];
    let whys = [
        Why::NoType,
        Why::Timeout,
        Why::RateLimited,
        Why::Failed,
        Why::IpMismatch,
        Why::Failed,
    ];
    let failures = sources.iter().zip(whys);
    let failures = failures.map(|(source, status)| Failure {
        source: *source,
        status,
    });
    let qualities = &sample["topic"]["qualities"];
    let failures = json!(failures.collect::<Vec<_>>());
    assert_eq!(qualities["2.2.2.2"]["failures"], failures);
    let quality = IpQuality {
        ip: "1.1.1.1".to_owned(),
        kind: IpType::Hosting,
        reports: vec![Report {
            source: Source::IpQuery,
            vpn: Some(true),
            proxy: Some(false),
            tor: None,
            abuser: None,
        }],
        organization: Some("Example".to_owned()),
        asn: Some(64500),
    };
    assert_eq!(qualities["1.1.1.1"]["quality"], json!(quality));
}

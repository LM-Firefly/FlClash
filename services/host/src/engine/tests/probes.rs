use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use query::exits::asked;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tokio::time::timeout;

use super::control::{app_on, call_in, App};
use super::sources::rows;
use crate::run::status::{CoreState, Requests};
use crate::run::tests::core::{until, Answer};

const SERVICES: &str = "probe.services";
const EXIT: &str = "probe.outboundIp";
const ROUTE: &str = "route.watch";

fn stamp(version: u64, running: bool) -> Json {
    json!({"epoch": 1, "version": version, "running": running})
}

fn exit(version: u64, route: &str) -> Answer {
    Answer::Result(json!({
        "url": asked(String::new(), None).urls[0],
        "body": "ip=198.51.100.7\nloc=US\n",
        "delay": 1,
        "chains": ["n"],
        "epoch": 1,
        "version": version,
        "route": route,
    }))
}

impl App {
    fn watches(&self, targets: Json) {
        let mut params = targets;
        params["shown"] = true.into();
        let params = RawValue::from_string(params.to_string()).unwrap();
        let told = self.engine.probes.call(1, "probe.watch", Some(&params));
        told.unwrap();
    }

    fn probe(&self, kind: &str, target: &str) -> Json {
        let (published, _) = self.engine.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"]["probes"][kind][target].clone()
    }

    async fn shows(&self, kind: &str, target: &str, state: &str) {
        until(|| self.probe(kind, target)["state"] == state).await;
    }
}

async fn connected(developer_build: bool) -> App {
    let app = app_on("macos", &rows(), developer_build, || {}).await;
    app.engine.core.connect();
    until(|| app.status().core == CoreState::Connected).await;
    app
}

/// Whose Core tells of its route once it is asked to.
async fn watched(developer_build: bool) -> App {
    let app = connected(developer_build).await;
    for method in [SERVICES, EXIT] {
        app.core.next(method, Answer::Withheld);
        app.core.next(method, Answer::Withheld);
    }
    app.core.next(ROUTE, Answer::Withheld);
    app
}

fn proxy_in(seen: &[String], method: &str) -> Json {
    let call = call_in(seen, method);
    let params: Json = serde_json::from_str(&call[method.len()..]).unwrap();
    params["proxy"].clone()
}

#[tokio::test]
async fn what_goes_through_no_proxy_is_asked_direct_as_the_core_listens() {
    let app = watched(false).await;
    app.watches(json!({"services": ["claude"], "outbounds": [""]}));
    app.seen_to(ROUTE).await;
    app.core.open(ROUTE, stamp(1, false));
    for (running, proxy) in [(false, "DIRECT"), (true, "")] {
        if running {
            app.core.event(ROUTE, stamp(1, true));
        }
        let mut seen = app.seen_to(SERVICES).await;
        if call_in(&seen, EXIT).is_empty() {
            seen.extend(app.seen_to(EXIT).await);
        }
        assert_eq!(proxy_in(&seen, SERVICES), proxy, "{running}");
        assert_eq!(proxy_in(&seen, EXIT), proxy, "{running}");
    }
}

#[tokio::test]
async fn a_developers_core_that_never_listens_is_asked_as_the_run_has_it() {
    let app = watched(true).await;
    app.watches(json!({"outbounds": ["", "node"]}));
    app.seen_to(ROUTE).await;
    assert_eq!(app.status().requests, Requests::Direct);
    app.core.open(ROUTE, stamp(1, true));
    let mut proxies = vec![];
    while proxies.len() < 2 {
        let seen = app.seen_to(EXIT).await;
        let calls = seen.iter().filter(|call| call.starts_with(EXIT));
        proxies.extend(calls.map(|call| proxy_in(std::slice::from_ref(call), EXIT)));
    }
    proxies.sort_by_key(Json::to_string);
    assert_eq!(
        proxies,
        ["DIRECT", "node"],
        "a node that was named is asked"
    );
}

#[tokio::test]
async fn the_core_judges_whether_an_exit_still_stands() {
    let app = connected(false).await;
    app.core.next(ROUTE, Answer::Withheld);
    app.core.next(EXIT, exit(1, "by n"));
    app.core.next(
        EXIT,
        Answer::Result(json!({
            "url": "", "body": "", "delay": 0, "chains": [],
            "epoch": 1, "version": 2, "reused": true,
        })),
    );
    app.watches(json!({"outbounds": [""]}));
    app.seen_to(ROUTE).await;
    app.core.open(ROUTE, stamp(1, true));
    let first = app.seen_to(EXIT).await;
    assert!(!call_in(&first, EXIT).contains("reuse"));
    app.shows("outbounds", "", "found").await;
    app.core.event(ROUTE, stamp(2, true));
    let again = app.seen_to(EXIT).await;
    assert!(
        call_in(&again, EXIT).contains(r#""reuse":"by n""#),
        "{again:?}"
    );
    app.shows("outbounds", "", "found").await;
    assert_eq!(app.probe("outbounds", "")["found"]["ip"], "198.51.100.7");
}

#[tokio::test]
async fn a_route_that_cannot_be_followed_is_asked_for_again() {
    let app = connected(false).await;
    let error = ApiError::internal("not now");
    app.core.next(ROUTE, Answer::Error(error));
    app.core.next(ROUTE, Answer::Withheld);
    app.core.next(ROUTE, Answer::Withheld);
    app.watches(json!({"outbounds": [""]}));
    until(|| app.core.count(ROUTE) == 2).await;
    app.core.seen();
    app.core.open(ROUTE, stamp(1, true));
    app.seen_to(EXIT).await;
    app.core.resync(ROUTE);
    app.seen_to(ROUTE).await;
}

#[tokio::test]
async fn what_timed_out_shows_at_once() {
    let app = watched(false).await;
    app.watches(json!({"services": ["claude"], "outbounds": [""]}));
    app.seen_to(ROUTE).await;
    app.core.open(ROUTE, stamp(1, true));
    until(|| app.core.count(SERVICES) == 1 && app.core.count(EXIT) == 1).await;
    let late = json!({
        "name": "claude", "status": "timeout", "checkedAt": 1, "epoch": 1, "version": 1,
    });
    app.core
        .release(SERVICES, Answer::Result(json!({"items": [late]})));
    app.core.release(
        EXIT,
        Answer::Result(json!({
            "url": "", "body": "", "delay": 0, "chains": [],
            "error": "timeout", "epoch": 1, "version": 1,
        })),
    );
    app.shows("services", "claude", "failed").await;
    app.shows("outbounds", "", "failed").await;
    assert_eq!((app.core.count(SERVICES), app.core.count(EXIT)), (1, 1));
}

#[tokio::test]
async fn no_quality_is_asked_for_directly_while_the_core_is_away() {
    let app = app_on("macos", &rows(), false, || {}).await;
    app.lose_core_of_a_run().await;
    app.watches(json!({"qualities": ["1.1.1.1"]}));
    let failed = app.shows("qualities", "1.1.1.1", "failed");
    let failed = timeout(Duration::from_secs(1), failed).await;
    failed.expect("nothing was sent that would take longer");
    let failures = app.probe("qualities", "1.1.1.1")["failures"].take();
    let failures = failures.as_array().unwrap();
    assert!(!failures.is_empty());
    assert!(failures.iter().all(|failure| failure["status"] == "failed"));
    let logged = lock(&app.base.logged).join("\n");
    let (_, credential) = app.base.sources.settings.borrow().clone().unwrap();
    assert!(
        !credential.is_empty() && !logged.contains(&credential),
        "{logged}"
    );
}

#[tokio::test]
async fn the_exit_is_not_looked_up_directly_while_a_core_connects() {
    let app = app_on("macos", &rows(), false, || {}).await;
    app.lose_core_of_a_run().await;
    let named = json!({"node": "HK"});
    let error = app.answer("asked.exit_ip", named.clone()).await;
    assert_eq!(json!(error.unwrap_err().data)["kind"], "unavailable");

    let status = app.engine.sources.status.get().unwrap();
    status.edit(|status| status.core = CoreState::Connecting);
    for given in [json!({}), named] {
        let error = app.answer("asked.exit_ip", given).await;
        assert_eq!(json!(error.unwrap_err().data)["kind"], "unavailable");
    }
}

use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_proto::ApiError;
use futures_util::future::{ready, BoxFuture, FutureExt};
use serde_json::{json, Value as Json};
use tokio::time::{sleep, Duration};

use super::control::{app_of, App};
use super::sources::rows;
use crate::desktop::trust::{Ca, Leaf, Trust, TrustCheck, TrustStore};
use crate::engine::control::{Done, Starts};
use crate::engine::served::Served;
use crate::engine::sources::Sources;
use crate::run::applying::Run;
use crate::run::status::CoreState;
use crate::run::tests::core::{until, Answer};

const TRUSTED: &str = "/patchClashConfig/mitm/trusted-fingerprint";

/// Holds the CAs by their fingerprints.
#[derive(Default)]
struct Keeper(Mutex<Kept>);

#[derive(Default)]
struct Kept {
    held: Vec<String>,
    changes: usize,
    /// The user refuses each change.
    refuses: bool,
    /// Neither a look nor a check can tell.
    is_broken: bool,
    /// Browsers cannot be asked, as on Linux without `certutil`.
    is_blind: bool,
}

fn broken() -> ApiError {
    ApiError::internal("cannot tell")
}

impl Keeper {
    fn change(&self, change: impl FnOnce(&mut Vec<String>)) -> Result<(), ApiError> {
        let mut kept = lock(&self.0);
        kept.changes += 1;
        if kept.refuses {
            return Err(ApiError::rejected_because("trust_failed", "refused"));
        }
        change(&mut kept.held);
        Ok(())
    }
}

impl TrustStore for Keeper {
    fn check<'a>(&'a self, ca: &'a Ca, _: Leaf) -> BoxFuture<'a, Result<TrustCheck, ApiError>> {
        let kept = lock(&self.0);
        let trust = match kept.held.contains(&ca.fingerprint) {
            true => Trust::Ready,
            false => Trust::NotInstalled,
        };
        let check = TrustCheck {
            certutil_install: kept.is_blind.then(|| "install it".into()),
            ..trust.into()
        };
        ready(if kept.is_broken {
            Err(broken())
        } else {
            Ok(check)
        })
        .boxed()
    }

    fn install<'a>(&'a self, ca: &'a Ca, _: Leaf) -> BoxFuture<'a, Result<(), ApiError>> {
        ready(self.change(|held| held.push(ca.fingerprint.clone()))).boxed()
    }

    fn holds<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, Result<bool, ApiError>> {
        let kept = lock(&self.0);
        let holds = kept.held.contains(&ca.fingerprint);
        let is_told = !kept.is_broken && (holds || !kept.is_blind);
        ready(is_told.then_some(holds).ok_or_else(broken)).boxed()
    }

    fn remove<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, ()> {
        let _ = self.change(|held| held.retain(|held| *held != ca.fingerprint));
        ready(()).boxed()
    }
}

struct Computer {
    served: Served,
    keeper: Arc<Keeper>,
}

impl Starts for Computer {
    fn run(&self) -> &Run<Sources> {
        self.served.run()
    }

    fn abilities(&self) -> &'static [&'static str] {
        self.served.abilities()
    }

    fn connect(&self) {
        self.served.connect();
    }

    fn start(&self) -> Result<(), ApiError> {
        self.served.start()
    }

    fn stop(&self) -> Result<(), ApiError> {
        self.served.stop()
    }

    fn restart(&self) -> Done {
        self.served.restart()
    }

    fn trust_store(&self) -> Result<Arc<dyn TrustStore>, ApiError> {
        Ok(self.keeper.clone())
    }

    fn collect_usage(&self) {
        self.served.collect_usage();
    }

    fn record_usage(&self, on: bool) {
        self.served.record_usage(on);
    }
}

fn ca(fingerprint: &str) -> Json {
    json!({"certificate": {
        "pem": "-----BEGIN CERTIFICATE-----\nb3Vycw==\n-----END CERTIFICATE-----\n",
        "fingerprint": fingerprint,
        "subject": "FlClash CA 1",
        "not-before": "2026-10-24T00:00:00Z",
        "not-after": "2126-09-30T00:00:00Z",
    }})
}

struct Desk {
    app: App,
    keeper: Arc<Keeper>,
}

/// Whose Core has the CA `old`, and makes `new`. It was found trusted before.
async fn desk(developer_build: bool, kept: Kept) -> Desk {
    let keeper = Arc::new(Keeper(kept.into()));
    let store = keeper.clone();
    let computer = |served| {
        Box::new(Computer {
            served,
            keeper: store,
        }) as Box<dyn Starts>
    };
    let app = app_of("macos", &rows(), developer_build, || {}, computer).await;
    app.core.always("mitm.certificate", ca("old"));
    app.core.always("mitm.generateCertificate", ca("new"));
    app.edit(TRUSTED, "old".into()).await;
    Desk { app, keeper }
}

fn holding(held: &str) -> Kept {
    Kept {
        held: vec![held.into()],
        ..Kept::default()
    }
}

impl Desk {
    async fn asks(&self, name: &str) -> Result<Json, ApiError> {
        self.app.answer(name, json!({})).await
    }

    fn trusted(&self) -> Json {
        self.app.setting(TRUSTED)
    }

    fn has_made(&self) -> bool {
        let seen = self.app.core.seen();
        seen.iter()
            .any(|call| call.starts_with("mitm.generateCertificate"))
    }
}

fn sample() -> Json {
    serde_json::from_str(include_str!("../../../tests/wire/trust.json")).unwrap()
}

#[tokio::test]
async fn only_the_ca_that_was_looked_at_is_recorded_as_trusted() {
    let desk = desk(false, holding("other")).await;
    desk.app
        .core
        .next("mitm.certificate", Answer::Result(ca("other")));
    assert_eq!(desk.asks("trust.check").await.unwrap()["trust"], "ready");
    assert_eq!(desk.trusted(), "other");

    lock(&desk.keeper.0).is_broken = true;
    assert!(desk.asks("trust.check").await.is_err());
    assert_eq!(desk.trusted(), "other", "nothing is known of it");

    lock(&desk.keeper.0).is_broken = false;
    let check = desk.asks("trust.check").await.unwrap();
    assert_eq!(check["trust"], "not_installed");
    assert_eq!(desk.trusted(), Json::Null);

    desk.app.edit(TRUSTED, "old".into()).await;
    let none = json!({"certificate": null});
    desk.app.core.always("mitm.certificate", none);
    let check = desk.asks("trust.check").await.unwrap();
    assert_eq!(check["trust"], "not_generated");
    assert_eq!(desk.trusted(), Json::Null);
    assert_eq!(desk.asks("trust.install").await, Ok(Json::Null));
}

#[tokio::test]
async fn a_developers_build_leaves_the_store_alone() {
    let desk = desk(true, holding("old")).await;
    assert_eq!(desk.asks("trust.install").await, Ok(Json::Null));
    assert_eq!(desk.asks("trust.remove").await, Ok(Json::Null));
    let made = desk.asks("trust.regenerate").await;
    assert_eq!(made, Ok(json!({"removed": false})));
    assert!(desk.has_made());
    assert_eq!(lock(&desk.keeper.0).changes, 0);
}

#[tokio::test]
async fn an_installed_ca_is_recorded_and_a_refused_one_is_not() {
    let desk = desk(false, Kept::default()).await;
    desk.app.edit(TRUSTED, Json::Null).await;
    lock(&desk.keeper.0).refuses = true;
    let refused = desk.asks("trust.install").await.unwrap_err();
    assert_eq!(refused.message, "refused");
    assert_eq!(desk.trusted(), Json::Null);
    lock(&desk.keeper.0).refuses = false;
    let installed = desk.asks("trust.install").await.unwrap();
    assert_eq!(installed, sample()["install"]);
    assert_eq!(desk.trusted(), "old");
}

#[tokio::test]
async fn a_removal_counts_once_the_store_is_seen_without_it() {
    let refuses = Kept {
        refuses: true,
        ..holding("old")
    };
    let broken = Kept {
        is_broken: true,
        ..holding("old")
    };
    for (kept, outcome, trusted) in [
        (holding("old"), 0, Json::Null),
        (refuses, 1, "old".into()),
        (broken, 1, "old".into()),
    ] {
        let desk = desk(false, kept).await;
        let removed = desk.asks("trust.remove").await.unwrap();
        assert_eq!(removed, sample()["remove"][outcome]);
        assert_eq!(desk.trusted(), trusted);
    }
}

#[tokio::test]
async fn a_new_ca_is_made_whatever_becomes_of_the_old() {
    let refuses = Kept {
        refuses: true,
        ..holding("old")
    };
    let broken = Kept {
        is_broken: true,
        ..Kept::default()
    };
    let blind = Kept {
        is_blind: true,
        ..Kept::default()
    };
    for (kept, removed) in [
        (holding("old"), true),
        (Kept::default(), true),
        (refuses, false),
        (broken, false),
        (blind, true),
    ] {
        let desk = desk(false, kept).await;
        let made = desk.asks("trust.regenerate").await;
        assert_eq!(made, Ok(json!({"removed": removed})));
        assert!(desk.has_made());
    }

    let desk = desk(false, holding("old")).await;
    let failed = Answer::Error(broken_core());
    desk.app.core.next("mitm.generateCertificate", failed);
    assert!(desk.asks("trust.regenerate").await.is_err());
    assert_eq!(desk.trusted(), Json::Null, "the old one is gone");
}

fn broken_core() -> ApiError {
    ApiError::internal("no room")
}

#[tokio::test]
async fn the_trust_is_looked_at_with_each_core_and_each_app_while_the_app_decrypts() {
    for (decrypts, trusted) in [(false, "old".into()), (true, Json::Null)] {
        let desk = desk(false, Kept::default()).await;
        let enable = "/patchClashConfig/mitm/enable";
        desk.app.edit(enable, decrypts.into()).await;
        desk.app.call("run.begin", json!({})).await.unwrap();
        until(|| desk.app.status().core == CoreState::Connected).await;
        sleep(Duration::from_millis(50)).await;
        assert_eq!(desk.trusted(), trusted);
        if !decrypts {
            continue;
        }

        desk.asks("trust.install").await.unwrap();
        lock(&desk.keeper.0).held.clear();
        let shown = desk.app.engine.listen();
        until(|| desk.trusted() == Json::Null).await;

        desk.asks("trust.install").await.unwrap();
        lock(&desk.keeper.0).held.clear();
        drop(shown);
        sleep(Duration::from_millis(50)).await;
        assert_eq!(desk.trusted(), "old", "no app is there");
        let _shown = desk.app.engine.listen();
        until(|| desk.trusted() == Json::Null).await;
    }
}

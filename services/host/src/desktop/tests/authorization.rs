use std::future::{pending, ready};
use std::io;
use std::panic::AssertUnwindSafe;

use futures_util::FutureExt;
use tokio::sync::oneshot;

use crate::desktop::authorization::{Demand, Grant, State, Tun};
use crate::desktop::launch::Owner;
use crate::desktop::lifecycle::Session;
use crate::desktop::privilege::Authorized;

fn session(epoch: u64, owner: Owner, demand: Option<Demand>) -> Session {
    Session {
        owner,
        pid: Some(1),
        epoch,
        demand,
    }
}

/// None when it was not asked.
fn ask(tun: &Tun, answer: Authorized, revision: u64) -> Option<Option<Grant>> {
    let asked = tun.ask(ready(Ok(answer)), || revision).now_or_never();
    let (authorized, grant) = asked.unwrap().unwrap()?;
    assert_eq!(authorized, answer);
    Some(grant)
}

fn granted(tun: &Tun, answer: Authorized, revision: u64) -> Grant {
    ask(tun, answer, revision).expect("asked").expect("granted")
}

#[test]
fn a_grant_the_user_just_gave_holds_only_for_a_core_started_after_it() {
    for (authorized, epoch, admitted) in [
        (Authorized::Now, 3, false),
        (Authorized::Now, 4, true),
        (Authorized::Already, 1, true),
    ] {
        let tun = Tun::default();
        let core = session(epoch, Owner::Direct, None);
        assert!(!tun.admits(Some(&core), false));
        granted(&tun, authorized, 3);
        assert_eq!(tun.admits(Some(&core), false), admitted, "{authorized:?}");
        assert!(
            !tun.admits(Some(&core), true),
            "the Helper did not start it"
        );
        assert!(!tun.admits(None, false));
    }
}

#[test]
fn the_user_is_asked_once_until_something_calls_for_it_again() {
    let tun = Tun::default();
    let grant = granted(&tun, Authorized::Now, 1);
    assert_eq!(ask(&tun, Authorized::Now, 1), None);
    tun.revoke(grant);
    let later = granted(&tun, Authorized::Now, 2);
    tun.revoke(grant);
    assert_eq!(
        tun.state(),
        State::Granted(later),
        "another was given since"
    );
    for refusal in [Authorized::Refused, Authorized::NoManifest] {
        let tun = Tun::default();
        assert_eq!(ask(&tun, refusal, 1), Some(None));
        assert_eq!(ask(&tun, refusal, 1), None);
        assert!(!tun.disable(), "{refusal:?}");
        tun.turned_on(None, false);
        granted(&tun, Authorized::Now, 1);
    }
}

#[test]
fn leave_that_needs_no_question_is_given_unless_that_is_settled() {
    let tun = Tun::default();
    let grant = tun.allow().unwrap();
    assert_eq!(tun.state(), State::Granted(grant));
    assert!(tun.admits(Some(&session(1, Owner::Direct, None)), false));
    assert_eq!(tun.allow(), None);
    tun.disable();
    assert_eq!(tun.allow(), None);
    tun.turned_on(None, false);
    let mut asking = Box::pin(tun.ask(pending(), || 1));
    assert!(asking.as_mut().now_or_never().is_none());
    assert_eq!(tun.allow(), None);
}

#[test]
fn a_question_that_breaks_off_is_asked_again() {
    let tun = Tun::default();
    let failed = tun.ask(ready(Err(io::ErrorKind::NotFound.into())), || 1);
    assert!(failed.now_or_never().unwrap().is_err());
    assert_eq!(tun.state(), State::Unasked, "it failed");

    assert!(tun.ask(pending(), || 1).now_or_never().is_none());
    assert_eq!(tun.state(), State::Unasked, "it was dropped");

    let bug = tun.ask(async { panic!("a bug") }, || 1);
    let bug = AssertUnwindSafe(bug).catch_unwind().now_or_never();
    assert!(bug.unwrap().is_err());
    granted(&tun, Authorized::Now, 1);
}

#[tokio::test]
async fn a_tun_disabled_while_the_user_is_asked_stays_so_unless_turned_on() {
    for turned_on in [false, true] {
        let tun = Tun::default();
        let (answer, answered) = oneshot::channel();
        let asking = tun.ask(async { Ok(answered.await.unwrap()) }, || 1);
        let mut asking = Box::pin(asking);
        assert!(asking.as_mut().now_or_never().is_none());
        assert!(tun.disable());
        if turned_on {
            tun.turned_on(None, false);
        }
        let other = ask(&tun, Authorized::Now, 1);
        assert_eq!(other, None, "the first question is still open");
        answer.send(Authorized::Already).unwrap();
        let (_, grant) = asking.await.unwrap().unwrap();
        assert_eq!(grant.is_some(), turned_on);
        assert_eq!(tun.state() == State::Disabled, !turned_on);
    }
}

#[test]
fn a_core_that_missed_the_helper_counts_only_while_the_same_is_wanted() {
    let tun = Tun::default();
    assert_eq!(tun.demand(false), None);
    let unasked = tun.demand(true);
    assert_eq!(unasked, Some(Demand::Unasked));
    let core = session(1, Owner::Direct, unasked);
    assert!(Tun::is_unprivileged(&core, tun.demand(true)));
    let helped = session(1, Owner::Helper, unasked);
    assert!(!Tun::is_unprivileged(&helped, tun.demand(true)));

    granted(&tun, Authorized::Now, 1);
    assert!(!Tun::is_unprivileged(&core, tun.demand(true)));
    let granted = session(2, Owner::Direct, tun.demand(false));
    assert!(Tun::is_unprivileged(&granted, tun.demand(true)));
    tun.disable();
    assert!(!Tun::is_unprivileged(&granted, tun.demand(true)));
}

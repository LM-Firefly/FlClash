use std::future::Future;
use std::io;
use std::sync::Mutex;

use concord_common::sync::lock;

use super::launch::Owner;
use super::lifecycle::Session;
use super::privilege::Authorized;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Grant {
    /// The revision it was given at: only a Core started after that has it.
    /// None when the Core already had what it needs.
    fresh_after: Option<u64>,
}

impl Grant {
    fn reaches(&self, session: &Session) -> bool {
        self.fresh_after.is_none_or(|after| session.epoch > after)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Demand {
    /// An installed Helper this run has not asked the user about yet.
    Unasked,
    Granted(Grant),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum State {
    #[default]
    Unasked,
    Granted(Grant),
    /// Refused or failed; the user's setting stays as it is.
    Disabled,
}

#[derive(Default)]
pub(crate) struct Tun(Mutex<Inner>);

#[derive(Default)]
struct Inner {
    state: State,
    asking: bool,
}

impl Inner {
    fn is_open(&self) -> bool {
        self.state == State::Unasked && !self.asking
    }

    fn grant(&mut self, fresh_after: Option<u64>) -> Grant {
        let grant = Grant { fresh_after };
        self.state = State::Granted(grant);
        grant
    }
}

impl Tun {
    /// It is settled neither way, and nobody is being asked.
    pub fn is_open(&self) -> bool {
        lock(&self.0).is_open()
    }

    pub fn state(&self) -> State {
        lock(&self.0).state
    }

    /// Nobody has to be asked. None when that is settled or being asked.
    pub fn allow(&self) -> Option<Grant> {
        let mut inner = lock(&self.0);
        inner.is_open().then(|| inner.grant(None))
    }

    /// None when it is not to be asked now. `asking` that breaks off is no answer.
    pub async fn ask(
        &self,
        asking: impl Future<Output = io::Result<Authorized>>,
        revision: impl FnOnce() -> u64,
    ) -> io::Result<Option<(Authorized, Option<Grant>)>> {
        let Some(question) = self.open() else {
            return Ok(None);
        };
        let authorized = asking.await?;
        let grant = question.0.settle(authorized, revision());
        Ok(Some((authorized, grant)))
    }

    fn open(&self) -> Option<Question<'_>> {
        let mut inner = lock(&self.0);
        if !inner.is_open() {
            return None;
        }
        inner.asking = true;
        Some(Question(self))
    }

    fn settle(&self, authorized: Authorized, revision: u64) -> Option<Grant> {
        let mut inner = lock(&self.0);
        if inner.state != State::Unasked {
            return None;
        }
        let fresh_after = match authorized {
            Authorized::Refused | Authorized::NotOwnData | Authorized::NoManifest => {
                inner.state = State::Disabled;
                return None;
            }
            Authorized::Already => None,
            Authorized::Now => Some(revision),
        };
        Some(inner.grant(fresh_after))
    }

    /// A grant that no Core has had yet stays, for a restart for it is under way.
    pub fn turned_on(&self, session: Option<&Session>, by_helper: bool) {
        let mut inner = lock(&self.0);
        let went_without = |grant: Grant| {
            let direct = session.filter(|session| session.owner != Owner::Helper);
            by_helper && direct.is_some_and(|session| grant.reaches(session))
        };
        inner.state = match inner.state {
            State::Disabled => State::Unasked,
            State::Granted(grant) if went_without(grant) => State::Unasked,
            state => state,
        };
    }

    pub fn disable(&self) -> bool {
        let mut inner = lock(&self.0);
        let disabled = inner.state != State::Disabled;
        inner.state = State::Disabled;
        disabled
    }

    pub fn revoke(&self, grant: Grant) {
        let mut inner = lock(&self.0);
        if inner.state == State::Granted(grant) {
            inner.state = State::Unasked;
        }
    }

    /// `by_helper` is where only a Core the Helper started can have a TUN.
    pub fn admits(&self, session: Option<&Session>, by_helper: bool) -> bool {
        let (State::Granted(grant), Some(session)) = (self.state(), session) else {
            return false;
        };
        grant.reaches(session) && (!by_helper || session.owner == Owner::Helper)
    }

    pub fn demand(&self, helper_installed: bool) -> Option<Demand> {
        match self.state() {
            State::Granted(grant) => Some(Demand::Granted(grant)),
            State::Disabled => None,
            State::Unasked => helper_installed.then_some(Demand::Unasked),
        }
    }

    pub fn is_unprivileged(session: &Session, demand: Option<Demand>) -> bool {
        session.demand.is_some() && session.owner != Owner::Helper && session.demand == demand
    }
}

struct Question<'a>(&'a Tun);

impl Drop for Question<'_> {
    fn drop(&mut self) {
        lock(&self.0 .0).asking = false;
    }
}

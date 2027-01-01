use std::collections::BTreeMap;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde::{Deserialize, Serialize};
use tokio::sync::{oneshot, watch};
use tokio::time::timeout;
use zeroize::Zeroizing;

use crate::api::Topic;
use crate::topics::Topics;

const ANSWER_WITHIN: Duration = Duration::from_secs(120);

pub(crate) type Password = Zeroizing<String>;

/// Has the client that set something going ask the user for a password.
#[derive(Clone)]
pub struct Passwords(Arc<Inner>);

struct Inner {
    topics: Arc<Topics>,
    asked: Mutex<Asked>,
    client: watch::Sender<Option<u64>>,
    alone: OnceLock<Box<dyn Fn() + Send + Sync>>,
}

/// Only the client that is the one of its `host.hello` asks the user.
#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "PasswordRequest")
)]
pub(crate) struct Question {
    number: u64,
    client: u64,
}

pub(crate) const PASSWORD: Topic<Option<Question>> = Topic::new("password");

#[derive(Default)]
struct Asked {
    last: u64,
    waiting: Option<Waiting>,
}

struct Waiting {
    number: u64,
    client: u64,
    reply: oneshot::Sender<Password>,
}

#[derive(Deserialize)]
pub(crate) struct Answer {
    number: u64,
    /// None when the user would not say.
    password: Option<Password>,
}

struct Asking<'a> {
    of: &'a Passwords,
    number: u64,
}

impl Passwords {
    pub(crate) fn new(topics: Arc<Topics>) -> Self {
        Passwords(Arc::new(Inner {
            topics,
            asked: Mutex::default(),
            client: watch::Sender::default(),
            alone: OnceLock::new(),
        }))
    }

    /// Has `fetch` bring a client where there is none to ask.
    #[cfg_attr(
        not(desktop),
        expect(dead_code, reason = "only there the host goes on without a client")
    )]
    pub(crate) fn when_alone(&self, fetch: impl Fn() + Send + Sync + 'static) {
        let _ = self.0.alone.set(Box::new(fetch));
    }

    pub(crate) fn publish(&self, question: Option<Question>) {
        self.0
            .topics
            .publish(BTreeMap::from([PASSWORD.showing(&question)]));
    }

    pub(crate) fn set_going_by(&self, client: u64) {
        self.0.client.send_replace(Some(client));
    }

    /// An app that is there goes on being the one that asks.
    pub(crate) fn set_going_unless_begun(&self, client: u64) {
        let take = |last: &mut Option<u64>| last.replace(last.unwrap_or(client)).is_none();
        self.0.client.send_if_modified(take);
    }

    pub(crate) fn left(&self, client: u64) {
        let gone = |last: &mut Option<u64>| last.take_if(|last| *last == client).is_some();
        self.0.client.send_if_modified(gone);
        let mut asked = lock(&self.0.asked);
        let left = asked.waiting.take_if(|waiting| waiting.client == client);
        if left.is_some() {
            self.publish(None);
        }
    }

    /// None too when nobody is there to ask, or no answer comes in time.
    pub(crate) async fn ask(&self) -> Option<Password> {
        let (reply, answered) = oneshot::channel();
        let mut client = self.0.client.subscribe();
        if client.borrow_and_update().is_none() {
            self.0.alone.get()?();
        }
        let client = timeout(ANSWER_WITHIN, client.wait_for(Option::is_some)).await;
        let client = (*client.ok()?.ok()?)?;
        let _asking = {
            let mut asked = lock(&self.0.asked);
            asked.last += 1;
            let number = asked.last;
            asked.waiting = Some(Waiting {
                number,
                client,
                reply,
            });
            self.publish(Some(Question { number, client }));
            Asking { of: self, number }
        };
        timeout(ANSWER_WITHIN, answered).await.ok()?.ok()
    }

    pub(crate) fn answer(&self, client: u64, answer: Answer) -> Result<(), ApiError> {
        let mut asked = lock(&self.0.asked);
        let waiting = asked
            .waiting
            .take_if(|waiting| waiting.number == answer.number && waiting.client == client);
        let Some(Waiting { reply, .. }) = waiting else {
            let message = "nothing waits for this password";
            return Err(ApiError::conflict("expired", message));
        };
        self.publish(None);
        if let Some(password) = answer.password {
            let _ = reply.send(password);
        }
        Ok(())
    }
}

impl Drop for Asking<'_> {
    fn drop(&mut self) {
        let mut asked = lock(&self.of.0.asked);
        let waiting = &mut asked.waiting;
        if waiting.take_if(|it| it.number == self.number).is_some() {
            self.of.publish(None);
        }
    }
}

//! What the run asks of the platform and what the platform tells it, as JSON.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::os::fd::{FromRawFd, OwnedFd};
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc as blocking, Arc};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use tokio::sync::{mpsc, oneshot};

use crate::error::{Result, RunError};
use crate::network::Physical;
use crate::system::lost;

pub(crate) trait Platform {
    /// Only posts, for the platform answers later. False when it cannot be.
    fn ask(&self, ask: &str) -> bool;
    fn interface_index(&self, name: &str) -> Option<u32>;
    /// Ends the process after `limit`, whatever this thread does by then.
    fn exit_within(&self, limit: Duration);
    fn exit(&self);
    /// Until the system ends the process for what it takes, where that is known.
    fn memory_left(&self) -> Option<u64>;
}

#[derive(Serialize)]
#[serde(tag = "ask", rename_all = "camelCase")]
pub(crate) enum Ask<'a> {
    Attach {
        epoch: u64,
    },
    /// Answered with a descriptor of the interface, which is the run's.
    Establish {
        network: &'a RawValue,
        port: u32,
    },
    Reproxy {
        network: &'a RawValue,
        port: u32,
    },
    ReadNetwork,
    Up,
    Changed,
    WifiName,
    UsageKept,
    Slept,
    /// The last one: the system is to take the tunnel down.
    Leave {
        #[serde(skip_serializing_if = "Option::is_none")]
        code: Option<&'a str>,
        #[serde(skip_serializing_if = "Option::is_none")]
        message: Option<&'a str>,
    },
    Log {
        message: &'a str,
    },
}

#[derive(Serialize)]
struct Envelope<'a> {
    #[serde(skip_serializing_if = "Option::is_none")]
    id: Option<u64>,
    #[serde(flatten)]
    ask: &'a Ask<'a>,
}

pub(crate) struct Answer {
    pub name: Option<String>,
    pub descriptor: Option<OwnedFd>,
    pub dns: Option<Vec<String>>,
}

pub(crate) enum Message {
    Answer(u64, Result<Answer>),
    /// With what to tell once the end is on record, and why it loses the run.
    Stop(blocking::Sender<()>, Option<RunError>),
    Network(Option<Physical>),
    TakeUsage,
    StandingChanged,
    Pressure(i32),
    Sleep,
    Resume(bool),
    Unreadable(String),
}

#[derive(Deserialize)]
#[serde(tag = "tell", rename_all = "camelCase")]
enum Tell {
    Answer {
        id: u64,
        ok: Option<Given>,
        failed: Option<Failed>,
    },
    Stop {
        reason: Option<i64>,
    },
    NetworkChanged {
        network: Option<Physical>,
    },
    TakeUsage,
    StandingChanged,
    Pressure {
        level: i32,
    },
    Sleep,
    Resume {
        on: bool,
    },
}

#[derive(Default, Deserialize)]
struct Given {
    fd: Option<i32>,
    name: Option<String>,
    dns: Option<Vec<String>>,
}

#[derive(Deserialize)]
struct Failed {
    code: String,
    message: String,
}

pub(crate) struct Port {
    messages: mpsc::UnboundedSender<Message>,
    stopping: Arc<AtomicBool>,
    /// Runs on the thread that tells a stop, whatever the run is busy with.
    on_stop: Box<dyn Fn() + Send + Sync>,
}

pub(crate) struct Inbox {
    pub messages: mpsc::UnboundedReceiver<Message>,
    /// Set as soon as a stop is told, before the run reads it.
    pub stopping: Arc<AtomicBool>,
}

pub(crate) fn port(on_stop: impl Fn() + Send + Sync + 'static) -> (Port, Inbox) {
    let (messages, received) = mpsc::unbounded_channel();
    let stopping = Arc::new(AtomicBool::new(false));
    let seen = stopping.clone();
    let port = Port {
        messages,
        stopping,
        on_stop: Box::new(on_stop),
    };
    let inbox = Inbox {
        messages: received,
        stopping: seen,
    };
    (port, inbox)
}

impl Port {
    /// Takes over what `text` hands over before it returns. For a stop, gives
    /// what tells that the end is on record.
    pub fn tell(&self, text: &str) -> Option<blocking::Receiver<()>> {
        let mut recorded = None;
        let message = match serde_json::from_str::<Tell>(text) {
            Ok(Tell::Answer { id, ok, failed }) => Message::Answer(id, answer(ok, failed)),
            Ok(Tell::Stop { reason }) => {
                self.stopping.store(true, Ordering::SeqCst);
                (self.on_stop)();
                let (done, told) = blocking::channel();
                recorded = Some(told);
                Message::Stop(done, reason.and_then(lost))
            }
            Ok(Tell::NetworkChanged { network }) => Message::Network(network),
            Ok(Tell::TakeUsage) => Message::TakeUsage,
            Ok(Tell::StandingChanged) => Message::StandingChanged,
            Ok(Tell::Pressure { level }) => Message::Pressure(level),
            Ok(Tell::Sleep) => Message::Sleep,
            Ok(Tell::Resume { on }) => Message::Resume(on),
            Err(error) => Message::Unreadable(error.to_string()),
        };
        let _ = self.messages.send(message);
        recorded
    }
}

fn answer(ok: Option<Given>, failed: Option<Failed>) -> Result<Answer> {
    if let Some(Failed { code, message }) = failed {
        return Err(RunError::new(code, message));
    }
    let Given { fd, name, dns } = ok.unwrap_or_default();
    // SAFETY: the platform hands the number over with its answer.
    let owned = |fd| unsafe { OwnedFd::from_raw_fd(fd) };
    let descriptor = fd.filter(|fd| *fd >= 0).map(owned);
    Ok(Answer {
        name,
        descriptor,
        dns,
    })
}

pub(crate) struct Asks {
    pub platform: Rc<dyn Platform>,
    last: Cell<u64>,
    waiting: RefCell<HashMap<u64, oneshot::Sender<Result<Answer>>>>,
}

impl Asks {
    pub fn new(platform: Rc<dyn Platform>) -> Self {
        let (last, waiting) = Default::default();
        Self {
            platform,
            last,
            waiting,
        }
    }

    pub fn tell(&self, ask: Ask) {
        self.post(None, &ask);
    }

    pub async fn ask(&self, ask: Ask<'_>) -> Result<Answer> {
        let unreachable = || RunError::new("internal", "The platform cannot be reached");
        let id = self.last.get() + 1;
        self.last.set(id);
        let (answer, answered) = oneshot::channel();
        self.waiting.borrow_mut().insert(id, answer);
        let _waiting = Waiting { asks: self, id };
        if !self.post(Some(id), &ask) {
            return Err(unreachable());
        }
        answered.await.map_err(|_| unreachable())?
    }

    pub fn answered(&self, id: u64, answer: Result<Answer>) {
        if let Some(waiting) = self.waiting.borrow_mut().remove(&id) {
            let _ = waiting.send(answer);
        }
    }

    pub fn log(&self, message: &str) {
        self.tell(Ask::Log { message });
    }

    fn post(&self, id: Option<u64>, ask: &Ask) -> bool {
        let envelope = Envelope { id, ask };
        serde_json::to_string(&envelope).is_ok_and(|text| self.platform.ask(&text))
    }
}

struct Waiting<'a> {
    asks: &'a Asks,
    id: u64,
}

impl Drop for Waiting<'_> {
    fn drop(&mut self) {
        self.asks.waiting.borrow_mut().remove(&self.id);
    }
}

//! The extension's own JSON-RPC session with the Core in its process.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::{Rc, Weak};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use serde_json::{json, Value};
use tokio::sync::{mpsc, oneshot, watch};
use tokio::time::timeout;

use crate::core::Core;
use crate::error::{Result, RunError};

const CREDIT: u32 = 4;

/// What a stream tells. The Core ends the stream once this is dropped, answered or not.
pub(crate) struct Events {
    told: mpsc::UnboundedReceiver<Box<RawValue>>,
    session: Weak<Session>,
    id: u64,
}

impl Events {
    pub async fn recv(&mut self) -> Option<Box<RawValue>> {
        self.told.recv().await
    }

    pub fn try_recv(&mut self) -> Option<Box<RawValue>> {
        self.told.try_recv().ok()
    }
}

impl Drop for Events {
    fn drop(&mut self) {
        let Some(session) = self.session.upgrade() else {
            return;
        };
        let mut routes = session.routes.borrow_mut();
        let is_waiting = routes.calls.remove(&self.id).is_some();
        let open = routes.streams.len();
        routes.streams.retain(|_, stream| stream.id != self.id);
        let was_open = routes.streams.len() < open;
        drop(routes);
        if is_waiting || was_open {
            session.write(None, "$/cancel", Some(&json!({ "id": self.id })));
        }
    }
}

pub(crate) struct Session {
    core: Rc<dyn Core>,
    handle: u64,
    limit: Duration,
    routes: RefCell<Routes>,
    gone: watch::Sender<bool>,
}

#[derive(Default)]
struct Routes {
    last: u64,
    calls: HashMap<u64, Waiting>,
    streams: HashMap<u64, Stream>,
}

struct Stream {
    /// Of the call that opened it.
    id: u64,
    events: mpsc::UnboundedSender<Box<RawValue>>,
}

struct Waiting {
    answer: oneshot::Sender<Result<Box<RawValue>>>,
    /// Of a call that opens a stream, which has its reader before the next frame
    /// is read.
    stream: Option<mpsc::UnboundedSender<Box<RawValue>>>,
}

#[derive(Serialize)]
struct Frame<'a, P: Serialize + ?Sized> {
    jsonrpc: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    id: Option<u64>,
    method: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    params: Option<&'a P>,
}

#[derive(Deserialize)]
struct Received {
    id: Option<u64>,
    method: Option<String>,
    params: Option<Box<RawValue>>,
    result: Option<Box<RawValue>>,
    error: Option<Failure>,
}

#[derive(Deserialize)]
struct Failure {
    message: Option<String>,
    data: Option<Details>,
}

#[derive(Deserialize)]
struct Details {
    kind: Option<String>,
}

#[derive(Deserialize)]
struct Event {
    sub: u64,
    data: Option<Vec<Box<RawValue>>>,
    #[serde(default)]
    resync: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct General {
    pub mixed_port: u32,
    pub fell_back: Option<bool>,
}

#[derive(Deserialize)]
struct Opened {
    sub: u64,
    snapshot: Option<Box<RawValue>>,
}

impl Session {
    pub async fn open(core: Rc<dyn Core>, limit: Duration) -> Result<Rc<Self>> {
        let (frames, mut received) = mpsc::unbounded_channel::<Vec<u8>>();
        let handle = core.open(frames);
        if handle == 0 {
            return Err(RunError::new("core", "The Core did not open a session"));
        }
        let routes = RefCell::default();
        let gone = watch::Sender::new(false);
        let session = Rc::new(Self {
            core,
            handle,
            limit,
            routes,
            gone,
        });
        let pumped = session.clone();
        tokio::task::spawn_local(async move {
            while let Some(frame) = received.recv().await {
                pumped.accept(&frame);
            }
            pumped.end();
        });
        let hello = json!({
            "protocol": {"min": 1, "max": 1},
            "client": {"name": "flclash-extension", "version": ""},
        });
        session.call("core.hello", Some(&hello)).await?;
        Ok(session)
    }

    pub async fn call<P>(&self, method: &str, params: Option<&P>) -> Result<Box<RawValue>>
    where
        P: Serialize + ?Sized,
    {
        self.call_within(method, params, self.limit).await
    }

    pub async fn call_within<P>(
        &self,
        method: &str,
        params: Option<&P>,
        limit: Duration,
    ) -> Result<Box<RawValue>>
    where
        P: Serialize + ?Sized,
    {
        let id = self.next();
        let answer = self.request(id, method, params, limit, None).await;
        self.routes.borrow_mut().calls.remove(&id);
        answer
    }

    pub async fn general(&self) -> Result<General> {
        let general = self.call("config.general", None::<&()>).await?;
        Ok(serde_json::from_str(general.get())?)
    }

    /// The state the stream opens with, if it has one, then each change.
    pub async fn watch(self: &Rc<Self>, method: &str, mut params: Value) -> Result<Events> {
        let (stream, told) = mpsc::unbounded_channel();
        params["credit"] = CREDIT.into();
        let (session, id) = (Rc::downgrade(self), self.next());
        let events = Events { told, session, id };
        self.request(id, method, Some(&params), self.limit, Some(stream))
            .await?;
        Ok(events)
    }

    fn next(&self) -> u64 {
        let mut routes = self.routes.borrow_mut();
        routes.last += 1;
        routes.last
    }

    /// Returns once the Core ended the session.
    pub async fn gone(&self) {
        let _ = self.gone.subscribe().wait_for(|gone| *gone).await;
    }

    /// One that is late stays in `calls`, for the caller to take out.
    async fn request<P>(
        &self,
        id: u64,
        method: &str,
        params: Option<&P>,
        limit: Duration,
        stream: Option<mpsc::UnboundedSender<Box<RawValue>>>,
    ) -> Result<Box<RawValue>>
    where
        P: Serialize + ?Sized,
    {
        let (answer, answered) = oneshot::channel();
        let waiting = Waiting { answer, stream };
        self.routes.borrow_mut().calls.insert(id, waiting);
        let refused = || RunError::new("core", format!("The Core did not take {method}"));
        if *self.gone.borrow() || !self.write(Some(id), method, params) {
            self.routes.borrow_mut().calls.remove(&id);
            return Err(refused());
        }
        let answered = timeout(limit, answered).await;
        let late = || {
            let message = format!("No answer in {} ms", limit.as_millis());
            RunError::new("core_timeout", message)
        };
        answered.map_err(|_| late())?.map_err(|_| refused())?
    }

    fn write<P>(&self, id: Option<u64>, method: &str, params: Option<&P>) -> bool
    where
        P: Serialize + ?Sized,
    {
        let jsonrpc = "2.0";
        let frame = Frame {
            jsonrpc,
            id,
            method,
            params,
        };
        serde_json::to_vec(&frame).is_ok_and(|frame| self.core.send(self.handle, &frame))
    }

    fn accept(&self, frame: &[u8]) {
        let Ok(received) = serde_json::from_slice::<Received>(frame) else {
            return;
        };
        if received.method.as_deref() == Some("$/event") {
            self.deliver(received.params.as_deref());
        } else if let Some(failure) = received.error {
            let kind = failure.data.and_then(|data| data.kind);
            let kind = kind.unwrap_or_else(|| "core".into());
            let message = failure.message;
            let message = message.unwrap_or_else(|| "The Core refused a request".into());
            self.refuse(received.id, RunError::new(kind, message));
        } else if let Some(id) = received.id {
            self.settle(id, received.result);
        }
    }

    fn settle(&self, id: u64, result: Option<Box<RawValue>>) {
        let mut routes = self.routes.borrow_mut();
        let Some(Waiting { answer, stream }) = routes.calls.remove(&id) else {
            return;
        };
        let result = result.unwrap_or_else(|| RawValue::NULL.to_owned());
        if let Some(events) = stream {
            match serde_json::from_str::<Opened>(result.get()) {
                Ok(Opened { sub, snapshot }) => {
                    if let Some(snapshot) = snapshot {
                        let _ = events.send(snapshot);
                    }
                    routes.streams.insert(sub, Stream { id, events });
                }
                Err(error) => {
                    let _ = answer.send(Err(error.into()));
                    return;
                }
            }
        }
        let _ = answer.send(Ok(result));
    }

    /// A message too long for the Core is answered without its id.
    fn refuse(&self, id: Option<u64>, error: RunError) {
        let mut routes = self.routes.borrow_mut();
        let refused: Vec<_> = match id {
            Some(id) => routes.calls.remove(&id).into_iter().collect(),
            None => routes.calls.drain().map(|(_, waiting)| waiting).collect(),
        };
        for waiting in refused {
            let _ = waiting.answer.send(Err(error.clone()));
        }
    }

    fn deliver(&self, params: Option<&RawValue>) {
        let event = params.and_then(|params| serde_json::from_str::<Event>(params.get()).ok());
        let Some(Event { sub, data, resync }) = event else {
            return;
        };
        if resync {
            self.routes.borrow_mut().streams.remove(&sub);
        }
        let Some(data) = data else {
            return;
        };
        {
            let routes = self.routes.borrow();
            let Some(stream) = routes.streams.get(&sub) else {
                return;
            };
            for value in data {
                let _ = stream.events.send(value);
            }
        }
        let credit = json!({ "sub": sub, "n": 1 });
        self.write(None, "$/credit", Some(&credit));
    }

    fn end(&self) {
        self.gone.send_replace(true);
        self.routes.borrow_mut().streams.clear();
        self.refuse(None, RunError::new("core", "The Core ended the session"));
    }
}

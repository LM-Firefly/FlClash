use std::borrow::Cow;
use std::collections::HashMap;
use std::future::Future;
use std::io;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_message::{
    error_response, notification, resync_params, Incoming, MessageChannel, MessageReader,
    MessageWriter, SendError,
};
use concord_proto::{ApiError, ErrorData, ErrorObject, Kind, METHODS};
use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::value::RawValue;
use serde_json::Value as Json;
use tokio::sync::mpsc::{self, UnboundedReceiver, UnboundedSender};
use tokio::sync::watch;
use tokio::time::timeout;

/// Which method belongs here or in `EITHER` is in `.agents/ownership.md`.
pub(crate) const DIRECT: [&str; 34] = [
    "connection.close",
    "connection.watch",
    "convert.decodeLinks",
    "convert.encodeLinks",
    "core.capabilities",
    "core.hello",
    "core.releaseMemory",
    "core.stats",
    "debug.crash",
    "dns.clearCache",
    "dns.query",
    "dns.watch",
    "events.watch",
    "log.watch",
    "mesh.ping",
    "mesh.status",
    "mesh.watch",
    "mitm.body",
    "mitm.certificate",
    "mitm.exchange",
    "mitm.exchanges",
    "mitm.issueCertificate",
    "mitm.moduleStatus",
    "mitm.query",
    "mitm.readModule",
    "mitm.runScript",
    "mitm.validate",
    "proxy.definition",
    "rule.list",
    "rule.match",
    "ruleSet.dump",
    "traffic.watch",
    "validate.filters",
    "validate.proxies",
];

/// Calls that read files and answer. An app beside a Core that is not always
/// there has another for them, whose MITM CA a run finds.
pub(crate) const TOOLS: [&str; 9] = [
    "convert.decodeLinks",
    "convert.encodeLinks",
    "mitm.certificate",
    "mitm.issueCertificate",
    "mitm.readModule",
    "mitm.validate",
    "ruleSet.dump",
    "validate.filters",
    "validate.proxies",
];

/// Subscriptions from here on are the state's own, those below the Core's.
pub(crate) const FIRST_STATE_SUB: u64 = 1 << 32;

/// The host says who answers these, which also may be itself.
pub(crate) const EITHER: [&str; 3] = [PROXIES, "provider.get", "provider.list"];
pub(crate) const PROXIES: &str = "proxy.watch";

const HELLO: &str = "core.hello";

/// An apply may wait for its rule sets.
const ANSWER_WITHIN: Duration = Duration::from_secs(180);

/// How the Core's `concord_message` starts each kind of frame. What follows is
/// passed on unread.
const ANSWER: &[u8] = br#"{"jsonrpc":"2.0","id":"#;
const OPENED: &[u8] = br#","result":{"sub":"#;
const RESULT: &[u8] = br#","result":"#;
const EVENT: &[u8] = br#"{"jsonrpc":"2.0","method":"$/event","params":{"sub":"#;
const RESYNC: &[u8] = br#","resync":true}}"#;

/// The one session with the Core, shared by every client.
#[derive(Clone)]
pub(crate) struct Relay(Arc<Mutex<Routes>>);

/// Where a host takes its Core. It has one, so it has one Core at a time.
pub struct CorePort(Relay);

#[derive(Default)]
struct Routes {
    core: Option<Core>,
    /// How many Cores there were.
    sessions: watch::Sender<u64>,
    last: u64,
    calls: HashMap<u64, Call>,
    /// The call that opened each subscription.
    subs: HashMap<u64, u64>,
}

struct Core {
    outbox: UnboundedSender<Vec<u8>>,
    hello: Vec<u8>,
    takes_files: bool,
    /// Dropped with the Core, which is what a caller waits for.
    here: watch::Sender<()>,
}

struct Call {
    client: u64,
    id: String,
    /// Whether its answer may still open a subscription.
    awaits_sub: bool,
    outbox: UnboundedSender<Vec<u8>>,
}

#[derive(Deserialize)]
struct Head<'a> {
    #[serde(borrow, default)]
    id: Option<&'a RawValue>,
    #[serde(borrow, default)]
    method: Option<Cow<'a, str>>,
    #[serde(borrow, default)]
    params: Option<&'a RawValue>,
}

#[derive(Deserialize)]
struct Cancel<'a> {
    #[serde(borrow)]
    id: &'a RawValue,
}

#[derive(Deserialize)]
struct Credit {
    sub: u64,
}

impl Relay {
    pub fn open() -> (Self, CorePort) {
        let relay = Relay(Arc::default());
        (relay.clone(), CorePort(relay))
    }

    /// Dropping the client cancels what it still has running in the Core.
    pub fn client(&self, outbox: UnboundedSender<Vec<u8>>) -> Client {
        Client {
            number: lock(&self.0).next(),
            relay: self.clone(),
            outbox,
            only_tools: false,
        }
    }

    pub fn end(&self) {
        lock(&self.0).detach();
    }

    /// Changes with each Core that comes.
    pub fn sessions(&self) -> watch::Receiver<u64> {
        lock(&self.0).sessions.subscribe()
    }

    pub fn caller(&self) -> Option<Caller> {
        let routes = lock(&self.0);
        let core = routes.core.as_ref()?;
        let session = *routes.sessions.borrow();
        Some(Caller {
            session,
            here: core.here.subscribe(),
            takes_files: core.takes_files,
            relay: self.clone(),
        })
    }
}

impl CorePort {
    /// `hello` is the parameters of `core.hello`.
    pub(crate) async fn serve(
        &mut self,
        channel: impl MessageChannel,
        hello: &str,
        init: Option<&str>,
        attached: impl FnOnce(),
    ) -> io::Result<()> {
        let mut greeted = greet(channel, hello).await?;
        if let Some(init) = init {
            let init = request("1", "core.init", Some(init));
            greeted.writer.send(init).await.map_err(broken)?;
            answer_to(1, &mut greeted.reader).await?;
        }
        let serving = self.attach(greeted);
        attached();
        serving.await
    }

    /// Clients reach the Core for as long as the answer is polled.
    pub(crate) fn attach<C: MessageChannel>(
        &mut self,
        greeted: Greeted<C>,
    ) -> impl Future<Output = io::Result<()>> + Send + 'static {
        let (outbox, outgoing) = mpsc::unbounded_channel();
        let Greeted {
            reader,
            writer,
            hello,
        } = greeted;
        let mut routes = lock(&self.0 .0);
        routes.sessions.send_modify(|sessions| *sessions += 1);
        let before = routes.core.replace(Core {
            outbox,
            takes_files: takes_files(&hello),
            hello,
            here: watch::Sender::new(()),
        });
        drop(routes);
        debug_assert!(before.is_none(), "two Cores at once");
        Attached(self.0.clone()).exchange(reader, writer, outgoing)
    }
}

pub(crate) struct Greeted<C: MessageChannel> {
    reader: C::Reader,
    writer: C::Writer,
    hello: Vec<u8>,
}

struct Attached(Relay);

impl Attached {
    async fn exchange(
        self,
        mut reader: impl MessageReader,
        mut writer: impl MessageWriter,
        mut outgoing: UnboundedReceiver<Vec<u8>>,
    ) -> io::Result<()> {
        let writing = async {
            while let Some(message) = outgoing.recv().await {
                match writer.send(message).await {
                    Err(SendError::Broken(error)) => return Err(error),
                    Ok(()) | Err(SendError::Dropped(_)) => {}
                }
            }
            Ok(())
        };
        let reading = async {
            while let Some(incoming) = reader.recv().await? {
                if let Incoming::Message(frame) = incoming {
                    lock(&self.0 .0).deliver(frame);
                }
            }
            Ok(())
        };
        tokio::select! {
            outcome = writing => outcome,
            outcome = reading => outcome,
        }
    }
}

impl Drop for Attached {
    fn drop(&mut self) {
        lock(&self.0 .0).detach();
    }
}

pub(crate) async fn greet<C: MessageChannel>(channel: C, hello: &str) -> io::Result<Greeted<C>> {
    let (mut reader, mut writer) = channel.split();
    let greeting = request("0", HELLO, Some(hello));
    writer.send(greeting).await.map_err(broken)?;
    let hello = answer_to(0, &mut reader).await?;
    Ok(Greeted {
        reader,
        writer,
        hello,
    })
}

#[derive(Deserialize)]
struct Hello {
    server: Server,
}

#[derive(Deserialize)]
struct Server {
    version: String,
}

/// An older one would run a file that another program changed.
fn takes_files(hello: &[u8]) -> bool {
    let hello = serde_json::from_slice::<Hello>(hello);
    hello.is_ok_and(|hello| hello.server.version == concord_common::VERSION)
}

async fn answer_to(id: u64, reader: &mut impl MessageReader) -> io::Result<Vec<u8>> {
    while let Some(incoming) = reader.recv().await? {
        let Incoming::Message(frame) = incoming else {
            continue;
        };
        let Some((_, end)) = number(&frame, ANSWER).filter(|(of, _)| *of == id) else {
            continue;
        };
        let result = frame[end..].strip_prefix(RESULT);
        let Some(result) = result.and_then(|rest| rest.strip_suffix(b"}")) else {
            let refusal = String::from_utf8_lossy(&frame[end..]).into_owned();
            return Err(io::Error::other(refusal));
        };
        return Ok(result.to_vec());
    }
    Err(io::ErrorKind::UnexpectedEof.into())
}

pub(crate) struct Client {
    number: u64,
    relay: Relay,
    outbox: UnboundedSender<Vec<u8>>,
    only_tools: bool,
}

impl Client {
    pub fn for_tools(mut self) -> Self {
        self.only_tools = true;
        self
    }

    pub fn number(&self) -> u64 {
        self.number
    }

    /// Gives back a message that is not for the Core.
    pub fn take(&self, frame: Vec<u8>) -> Option<Vec<u8>> {
        let taken = lock(&self.relay.0).take(self, &frame);
        (!taken).then_some(frame)
    }

    fn refuse(&self, id: &str, error: &ApiError) {
        let _ = self.outbox.send(error_response(Some(id), error));
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let mut routes = lock(&self.relay.0);
        let own = |(id, call): (&u64, &Call)| (call.client == self.number).then_some(*id);
        for id in routes.calls.iter().filter_map(own).collect::<Vec<_>>() {
            routes.cancel(id);
            routes.forget(id);
        }
    }
}

/// Reaches one Core, never the one after it.
#[derive(Clone)]
pub(crate) struct Caller {
    session: u64,
    here: watch::Receiver<()>,
    takes_files: bool,
    relay: Relay,
}

impl Caller {
    pub fn session(&self) -> u64 {
        self.session
    }

    pub fn takes_files(&self) -> bool {
        self.takes_files
    }

    pub fn is_attached(&self) -> bool {
        self.here.has_changed().is_ok()
    }

    pub async fn gone(&self) {
        let _ = self.here.clone().changed().await;
    }

    /// For a stream that ended or did not open: false once the Core is gone.
    pub async fn may_reopen(&self, after: Duration) -> bool {
        let _ = timeout(after, self.gone()).await;
        self.is_attached()
    }

    /// Sent before it returns, so the Core gets calls in the order they were
    /// made. Dropping the answer cancels the call.
    pub fn call(&self, method: &str, params: &str) -> Pending {
        let (outbox, inbox) = mpsc::unbounded_channel();
        let mut routes = lock(&self.relay.0);
        let call = Call {
            client: 0,
            id: "0".into(),
            awaits_sub: true,
            outbox,
        };
        let attached = self.is_attached();
        let number = attached.then(|| routes.place(call, method, Some(params)));
        Pending {
            relay: self.relay.clone(),
            number,
            inbox,
        }
    }
}

impl crate::recipe::Core for Caller {
    async fn call(&self, method: &'static str, params: Json) -> Result<Json, ApiError> {
        self.call(method, &params.to_string()).result().await
    }
}

pub(crate) struct Pending {
    relay: Relay,
    number: Option<u64>,
    inbox: UnboundedReceiver<Vec<u8>>,
}

#[derive(Deserialize)]
struct Answered<T> {
    result: Option<T>,
    error: Option<ErrorObject>,
}

#[derive(Deserialize)]
struct Opened<T> {
    sub: u64,
    snapshot: Option<T>,
}

#[derive(Deserialize)]
struct Event {
    params: Batch,
}

#[derive(Deserialize)]
struct Batch {
    data: Option<Vec<Box<RawValue>>>,
    #[serde(default)]
    dropped: u64,
}

impl Pending {
    pub async fn result<T: DeserializeOwned>(mut self) -> Result<T, ApiError> {
        self.answer().await
    }

    pub async fn answer<T: DeserializeOwned>(&mut self) -> Result<T, ApiError> {
        let frame = timeout(ANSWER_WITHIN, self.inbox.recv()).await;
        let late = ErrorData::Timeout {
            after: Some(ANSWER_WITHIN.as_millis() as u64),
        };
        let frame = frame.map_err(|_| ApiError::new(late, "the Core did not answer"))?;
        let frame = frame.ok_or_else(stopped)?;
        let answered: Answered<T> = serde_json::from_slice(&frame).map_err(unreadable)?;
        match (answered.result, answered.error) {
            (_, Some(ErrorObject { message, data, .. })) => Err(ApiError { message, data }),
            (Some(result), None) => Ok(result),
            (None, None) => Err(ApiError::internal("the Core answered nothing")),
        }
    }

    pub async fn opened<T: DeserializeOwned>(mut self) -> Result<(Option<T>, Watch), ApiError> {
        let Opened { sub, snapshot } = self.answer().await?;
        Ok((snapshot, Watch { call: self, sub }))
    }
}

impl Drop for Pending {
    fn drop(&mut self) {
        let mut routes = lock(&self.relay.0);
        if let Some(id) = self.number.filter(|id| routes.calls.contains_key(id)) {
            routes.cancel(id);
            routes.forget(id);
        }
    }
}

pub(crate) struct Watch {
    call: Pending,
    sub: u64,
}

impl Watch {
    /// What this build does not know is left out. None when the stream is over
    /// and has to be opened again.
    pub async fn next<T: DeserializeOwned>(&mut self) -> Option<Vec<T>> {
        self.next_counted().await.map(|(events, _)| events)
    }

    /// With how many events the Core dropped before them.
    pub async fn next_counted<T: DeserializeOwned>(&mut self) -> Option<(Vec<T>, u64)> {
        let frame = self.call.inbox.recv().await?;
        let Batch { data, dropped } = serde_json::from_slice::<Event>(&frame).ok()?.params;
        let batch = data?;
        self.credit(1);
        let known = batch.iter().map(|event| serde_json::from_str(event.get()));
        Some((known.filter_map(Result::ok).collect(), dropped))
    }

    /// Has the Core send what it holds back or, holding nothing, the next event as it comes.
    pub fn send_now(&self) {
        self.credit(0);
    }

    fn credit(&self, batches: u8) {
        let credit = format!("{{\"sub\":{},\"n\":{batches}}}", self.sub);
        lock(&self.call.relay.0).send(notification("$/credit", credit.as_bytes()));
    }
}

fn unreadable(error: serde_json::Error) -> ApiError {
    ApiError::internal(format!("the Core's answer: {error}"))
}

impl Routes {
    fn next(&mut self) -> u64 {
        self.last += 1;
        self.last
    }

    fn take(&mut self, client: &Client, frame: &[u8]) -> bool {
        let Ok(head) = serde_json::from_slice::<Head>(frame) else {
            return false;
        };
        let Some(method) = head.method.as_deref() else {
            return false;
        };
        if EITHER.contains(&method)
            || client.only_tools && method != "$/cancel" && !TOOLS.contains(&method)
        {
            return false;
        }
        let params = head.params.map(RawValue::get);
        match method {
            "$/cancel" => {
                let Some(id) = read::<Cancel>(params).and_then(|named| self.find(client, named.id))
                else {
                    return false;
                };
                self.cancel(id);
                if self.subs.values().any(|open| *open == id) {
                    self.forget(id);
                } else if let Some(call) = self.calls.get_mut(&id) {
                    call.awaits_sub = false;
                }
                return true;
            }
            "$/credit" => {
                let Some(Credit { sub }) = read(params) else {
                    return false;
                };
                let call = self.subs.get(&sub).and_then(|id| self.calls.get(id));
                if call.is_some_and(|call| call.client == client.number) {
                    self.send(frame.to_vec());
                }
                return sub < FIRST_STATE_SUB;
            }
            _ => {}
        }
        let Some(spec) = METHODS.iter().find(|spec| spec.name == method) else {
            return false;
        };
        let Some(id) = head.id.map(RawValue::get) else {
            return true;
        };
        if !DIRECT.contains(&method) {
            client.refuse(id, &ApiError::unsupported_method(method));
            return true;
        }
        let Some(core) = &self.core else {
            client.refuse(id, &stopped());
            return true;
        };
        if spec.kind == Kind::Rpc {
            let _ = client.outbox.send(answer(id, &[RESULT, &core.hello, b"}"]));
            return true;
        }
        let call = Call {
            client: client.number,
            id: id.to_owned(),
            awaits_sub: spec.kind == Kind::Stream,
            outbox: client.outbox.clone(),
        };
        self.place(call, method, params);
        true
    }

    fn place(&mut self, call: Call, method: &str, params: Option<&str>) -> u64 {
        let number = self.next();
        self.calls.insert(number, call);
        self.send(request(&number.to_string(), method, params));
        number
    }

    fn find(&self, client: &Client, id: &RawValue) -> Option<u64> {
        let named = |call: &Call| call.client == client.number && call.id == id.get();
        self.calls
            .iter()
            .find_map(|(number, call)| named(call).then_some(*number))
    }

    fn send(&self, message: Vec<u8>) {
        if let Some(core) = &self.core {
            let _ = core.outbox.send(message);
        }
    }

    fn cancel(&self, id: u64) {
        self.send(notification(
            "$/cancel",
            format!("{{\"id\":{id}}}").as_bytes(),
        ));
    }

    fn forget(&mut self, id: u64) {
        self.calls.remove(&id);
        self.subs.retain(|_, call| *call != id);
    }

    fn deliver(&mut self, frame: Vec<u8>) {
        if let Some((id, end)) = number(&frame, ANSWER) {
            let Some(call) = self.calls.get(&id) else {
                return;
            };
            let rest = &frame[end..];
            let _ = call.outbox.send(answer(&call.id, &[rest]));
            match number(rest, OPENED).filter(|_| call.awaits_sub) {
                Some((sub, _)) => {
                    self.subs.insert(sub, id);
                }
                None => self.forget(id),
            }
        } else if let Some((sub, _)) = number(&frame, EVENT) {
            let Some(id) = self.subs.get(&sub).copied() else {
                return;
            };
            let ended = frame.ends_with(RESYNC);
            let _ = self.calls[&id].outbox.send(frame);
            if ended {
                self.forget(id);
            }
        }
    }

    /// A subscription ends the way the Core ends one that must be opened again,
    /// which then fails as every other call does.
    fn detach(&mut self) {
        self.core = None;
        for (sub, id) in self.subs.drain() {
            if let Some(call) = self.calls.remove(&id) {
                let end = notification("$/event", &resync_params(sub, 0));
                let _ = call.outbox.send(end);
            }
        }
        for (_, call) in self.calls.drain() {
            let _ = call.outbox.send(error_response(Some(&call.id), &stopped()));
        }
    }
}

fn stopped() -> ApiError {
    ApiError::unavailable("core", "the Core is not connected")
}

fn broken(error: SendError) -> io::Error {
    match error {
        SendError::Dropped(error) | SendError::Broken(error) => error,
    }
}

fn read<'a, T: Deserialize<'a>>(params: Option<&'a str>) -> Option<T> {
    serde_json::from_str(params?).ok()
}

fn request(id: &str, method: &str, params: Option<&str>) -> Vec<u8> {
    let params = params.unwrap_or("{}");
    let rest = format!(",\"method\":\"{method}\",\"params\":{params}}}");
    answer(id, &[rest.as_bytes()])
}

fn answer(id: &str, rest: &[&[u8]]) -> Vec<u8> {
    [&[ANSWER, id.as_bytes()], rest].concat().concat()
}

/// The digits after `head`, and where they end.
fn number(frame: &[u8], head: &[u8]) -> Option<(u64, usize)> {
    let rest = frame.strip_prefix(head)?;
    let digits = rest.iter().take_while(|byte| byte.is_ascii_digit()).count();
    let number = std::str::from_utf8(&rest[..digits]).ok()?.parse().ok()?;
    Some((number, head.len() + digits))
}

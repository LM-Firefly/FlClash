use std::collections::VecDeque;
use std::fs;
use std::io;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_message::{
    Call, Encoded, Incoming, MessageChannel, MessageReader, MessageWriter, Reply, SendError,
    Server, Service, StreamReply,
};
use concord_proto::types::Limits;
use concord_proto::{ApiError, Exec, METHODS};
use futures_util::StreamExt;
use rusqlite::Connection;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::mpsc::{self, UnboundedReceiver, UnboundedSender};
use tokio::time::timeout;

use super::{golden, sample, seed, start, FILE};
use crate::relay::{DIRECT, EITHER, TOOLS};
use crate::restore;
use crate::{pipe, CorePort, Host, Sender};

const SOON: Duration = Duration::from_secs(10);

/// A client of the host, as the app is one.
pub(crate) struct App {
    sender: Sender,
    inbox: UnboundedReceiver<Json>,
    /// What came before the answer a call waited for.
    early: VecDeque<Json>,
    /// An open stream keeps its call's id.
    calls: u64,
}

impl App {
    fn connect(host: &Arc<Host>) -> Self {
        let (outbox, inbox) = mpsc::unbounded_channel();
        let (sender, pipe) = pipe(move |message| {
            outbox
                .send(serde_json::from_slice(&message).unwrap())
                .is_ok()
        });
        let host = host.clone();
        tokio::spawn(async move { host.serve(pipe).await });
        App {
            sender,
            inbox,
            early: VecDeque::new(),
            calls: 100,
        }
    }

    pub async fn greeted(host: &Arc<Host>) -> Self {
        let mut app = App::connect(host);
        app.result("host.hello", hello()).await;
        app
    }

    pub fn send(&self, id: impl Into<Json>, method: &str, params: Json) {
        let id = id.into();
        let call = json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params});
        assert!(self.sender.send(call.to_string().into_bytes()));
    }

    pub fn notify(&self, method: &str, params: Json) {
        let message = json!({"jsonrpc": "2.0", "method": method, "params": params});
        assert!(self.sender.send(message.to_string().into_bytes()));
    }

    pub async fn next(&mut self) -> Json {
        match self.early.pop_front() {
            Some(message) => message,
            None => self.receive().await,
        }
    }

    async fn receive(&mut self) -> Json {
        let message = timeout(SOON, self.inbox.recv()).await;
        message.expect("a message in time").expect("a message")
    }

    pub async fn call(&mut self, method: &str, params: Json) -> Json {
        self.calls += 1;
        self.send(self.calls, method, params);
        loop {
            let message = self.receive().await;
            if message["id"] == self.calls {
                return message;
            }
            self.early.push_back(message);
        }
    }

    pub async fn result(&mut self, method: &str, params: Json) -> Json {
        let mut answer = self.call(method, params).await;
        assert!(answer["error"].is_null(), "{method}: {answer}");
        answer["result"].take()
    }

    pub async fn error(&mut self, method: &str, params: Json) -> Json {
        self.call(method, params).await["error"].take()
    }

    pub async fn kind(&mut self, method: &str, params: Json) -> Json {
        self.error(method, params).await["data"]["kind"].take()
    }
}

pub(crate) fn hello() -> Json {
    json!({"protocol": {"min": 1, "max": 1}, "client": {"name": "test", "version": "1"}})
}

fn host() -> (TempDir, Arc<Host>) {
    let (home, host, _) = host_and_port();
    (home, host)
}

fn host_and_port() -> (TempDir, Arc<Host>, CorePort) {
    let home = tempfile::tempdir().unwrap();
    seed(home.path(), &sample("restore/live"));
    let (host, port) = start(home.path(), "0.9.8+1");
    (home, host, port)
}

#[tokio::test]
async fn a_client_is_sent_what_the_app_reads() {
    let (_home, host) = host();
    let mut app = App::connect(&host);
    let early = app.call("scripts.list", json!({})).await;
    assert_eq!(early["error"]["data"]["state"], "hello_required", "{early}");
    app.result("host.hello", hello()).await;

    let updates = golden("wire/updates");
    let opened = app.result("state.watch", json!({"credit": 1})).await;
    let mut snapshot = opened["snapshot"].clone();
    let topics = snapshot["topics"].as_object_mut().unwrap();
    topics.retain(|name, _| !updates[0]["topics"][name].is_null());
    assert_eq!(snapshot, updates[0]);
    let mut greeting = app.result("host.hello", hello()).await;
    greeting["run"] = "18f3a".into();
    greeting["client"] = 1.into();
    assert_eq!(greeting, golden("wire/hello"));

    app.send(2, "scripts.reorder", json!({"ids": [8, 5]}));
    let (mut answer, mut event) = (app.next().await, app.next().await);
    if answer["id"].is_null() {
        std::mem::swap(&mut answer, &mut event);
    }
    assert_eq!(answer["result"], json!({"rev": 4, "result": null}));
    assert_eq!(event["params"]["sub"], opened["sub"]);
    assert_eq!(event["params"]["data"], json!([updates[1]]));
    let scripts = app.result("scripts.list", json!({})).await;
    assert_eq!(scripts, golden("wire/scripts"));
}

#[tokio::test]
async fn commands_run_in_the_order_they_were_sent() {
    let (_home, host) = host();
    let mut app = App::greeted(&host).await;
    for id in 0..40 {
        let ids = if id % 2 == 0 { [5, 8] } else { [8, 5] };
        app.send(id, "scripts.reorder", json!({"ids": ids}));
    }
    let mut revs = vec![Json::Null; 40];
    for _ in 0..40 {
        let answer = app.next().await;
        let id = answer["id"].as_u64().unwrap() as usize;
        revs[id] = answer["result"]["rev"].clone();
    }
    assert_eq!(Json::from(revs), Json::from_iter(4..44));
    let scripts = app.result("scripts.list", json!({})).await;
    assert_eq!(scripts, golden("wire/scripts"));
}

#[tokio::test]
async fn a_client_without_credit_is_sent_only_the_last_state() {
    let (_home, host) = host();
    let mut app = App::greeted(&host).await;
    let opened = app.result("state.watch", json!({"credit": 0})).await;
    for _ in 0..3 {
        app.result("scripts.reorder", json!({"ids": [8, 5]})).await;
    }
    app.notify("$/credit", json!({"sub": opened["sub"], "n": 5}));
    let event = app.next().await;
    let last = json!([{"rev": 6, "topics": {"tables": {"scripts": 3}}}]);
    assert_eq!(event["params"]["data"], last);
}

#[tokio::test]
async fn a_database_that_does_not_open_fails_every_call_but_the_hello() {
    let home = tempfile::tempdir().unwrap();
    fs::write(home.path().join(FILE), "x".repeat(4096)).unwrap();
    let (host, _) = start(home.path(), "1");
    let mut app = App::greeted(&host).await;
    for method in ["scripts.list", "scripts.reorder", "state.watch"] {
        let kind = app.kind(method, json!({"ids": []})).await;
        assert_eq!(kind, "unavailable", "{method}");
    }
    let greeting = app.result("host.hello", hello()).await;
    assert_eq!(greeting["phase"], "failed");
}

async fn refused(host: &Host, from: &str, source: Json) -> &'static str {
    let restore = json!({"from": from, "source": source, "mode": "merge"});
    let restore = serde_json::from_value(restore).unwrap();
    let restored = host.state.change(|state| restore::run(state, restore));
    restored.await.err().unwrap().data.kind()
}

#[tokio::test]
async fn erasing_leaves_nothing_to_write_to() {
    for text in [None, Some("x".repeat(4096))] {
        let home = tempfile::tempdir().unwrap();
        seed(home.path(), &sample("restore/live"));
        if let Some(text) = &text {
            fs::write(home.path().join(FILE), text).unwrap();
        }
        let kept = ["GEOIP.metadb"];
        let erased = [
            "shared_preferences.json",
            "usage.sqlite",
            "accepted.json",
            "accepted/1.body",
            "profiles/1.yaml",
            "scripts/5.js",
            "shared_preferences.json.7.tmp",
            "state named by a profile/key",
            "temp/given",
        ];
        for file in kept.iter().chain(&erased) {
            let path = home.path().join(file);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, "").unwrap();
        }
        let (host, _) = start(home.path(), "1");
        let mut app = App::greeted(&host).await;
        if text.is_some() {
            assert_eq!(
                refused(&host, "temp/given", json!({"rows": {}})).await,
                "unavailable"
            );
        }
        app.send(1, "scripts.reorder", json!({"ids": [8, 5]}));
        app.send(2, "state.erase", json!({}));
        app.send(3, "scripts.reorder", json!({"ids": [8, 5]}));
        let mut failed = [false; 4];
        for _ in 0..3 {
            let answer = app.next().await;
            failed[answer["id"].as_u64().unwrap() as usize] = !answer["error"].is_null();
        }
        assert_eq!(failed, [false, text.is_some(), false, true]);
        assert!(!host.is_open());
        let left = fs::read_dir(home.path()).unwrap();
        let mut left: Vec<_> = left.map(|entry| entry.unwrap().file_name()).collect();
        left.sort();
        assert_eq!(left, kept);
        assert_eq!(app.result("host.hello", hello()).await["phase"], "closed");

        seed(&home.path().join("temp/staging"), &sample("restore/live"));
        let source = json!({"archive": {"all": true}});
        assert_eq!(refused(&host, "temp/staging", source).await, "unavailable");
        assert!(!home.path().join(FILE).exists());

        let (host, _) = start(home.path(), "1");
        let mut other = App::greeted(&host).await;
        assert_eq!(other.result("scripts.list", json!({})).await, json!([]));
        assert_eq!(app.kind("state.erase", json!({})).await, "unavailable");
        assert!(home.path().join(FILE).exists() && host.is_open());
    }
}

#[tokio::test]
async fn a_client_changes_and_saves_the_settings() {
    let home = tempfile::tempdir().unwrap();
    let path = home.path().join("shared_preferences.json");
    let (host, _) = start(home.path(), "1");
    let mut app = App::greeted(&host).await;
    let mode = json!({"set": {"/patchClashConfig/mode": "direct"}});
    assert_eq!(
        app.result("settings.edit", mode).await["result"],
        Json::Null
    );
    let wrong = json!({"set": {"/patchClashConfig/mode": "sideways"}});
    assert_eq!(app.kind("settings.edit", wrong).await, "invalid_params");
    let left = app.result("settings.flush", json!({})).await;
    assert_eq!(left["result"], Json::Null);
    assert!(fs::read_to_string(&path).unwrap().contains("direct"));
    assert_eq!(app.kind("settings.reset", json!({})).await, "rejected");
    app.result("state.erase", json!({})).await;
    assert_eq!(fs::read_dir(home.path()).unwrap().count(), 0);
}

#[tokio::test]
async fn closing_finishes_the_commands_already_sent() {
    let (home, host) = host();
    let mut app = App::greeted(&host).await;
    app.result("scripts.list", json!({})).await;
    let writer = Connection::open(home.path().join(FILE)).unwrap();
    writer.execute_batch("BEGIN IMMEDIATE").unwrap();
    app.send(1, "scripts.reorder", json!({"ids": [8, 5]}));
    // Read after the command, so once it is answered the command is queued.
    app.result("scripts.list", json!({})).await;
    let mut closing = std::pin::pin!(host.close());
    let early = timeout(Duration::from_millis(50), &mut closing).await;
    assert!(early.is_err(), "{early:?}");
    writer.execute_batch("COMMIT").unwrap();
    drop(writer);
    timeout(SOON, closing).await.unwrap().unwrap();
    let answer = app.next().await;
    assert_eq!(answer["id"], 1);
    assert_eq!(answer["result"]["rev"], 4, "{answer}");
    assert_eq!(app.kind("scripts.list", json!({})).await, "unavailable");
    assert!(!home.path().join("database.sqlite-wal").exists());
}

#[tokio::test]
async fn a_host_that_broke_says_so_and_still_closes() {
    for reader in [true, false] {
        let (home, host) = host();
        let mut app = App::greeted(&host).await;
        app.result("scripts.reorder", json!({"ids": [8, 5]})).await;
        let broken: Result<(), _> = match reader {
            true => host.reader.run(|_| panic!("a query's bug")).await,
            false => host.state.run(|_| panic!("a command's bug")).await,
        };
        assert!(broken.is_err());
        let method = ["scripts.reorder", "scripts.list"][usize::from(reader)];
        assert_eq!(app.kind(method, json!({"ids": []})).await, "internal");
        let failed = async {
            while app.result("host.hello", hello()).await["phase"] != "failed" {
                tokio::task::yield_now().await;
            }
        };
        timeout(SOON, failed).await.expect("it says it failed");
        assert_eq!(host.close().await.is_ok(), reader);
        assert!(!home.path().join("database.sqlite-wal").exists());
    }
}

struct End(UnboundedSender<Vec<u8>>, UnboundedReceiver<Vec<u8>>);
struct Reader(UnboundedReceiver<Vec<u8>>);
struct Writer(UnboundedSender<Vec<u8>>);

fn link() -> (End, End) {
    let (near, far) = (mpsc::unbounded_channel(), mpsc::unbounded_channel());
    (End(near.0, far.1), End(far.0, near.1))
}

impl MessageChannel for End {
    type Reader = Reader;
    type Writer = Writer;

    fn split(self) -> (Reader, Writer) {
        (Reader(self.1), Writer(self.0))
    }
}

impl MessageReader for Reader {
    async fn recv(&mut self) -> io::Result<Option<Incoming>> {
        Ok(self.0.recv().await.map(Incoming::Message))
    }
}

impl MessageWriter for Writer {
    async fn send(&mut self, message: Vec<u8>) -> Result<(), SendError> {
        let sent = self.0.send(message);
        sent.map_err(|_| SendError::Broken(io::ErrorKind::BrokenPipe.into()))
    }
}

/// Answers a call with its own name and parameters, and a watch with whatever
/// `events` is sent until the watch ends. Nothing sent asks it to resync.
#[derive(Default)]
struct Core {
    events: Arc<Mutex<Vec<UnboundedSender<Vec<u8>>>>>,
}

impl Service for Core {
    type Hello = ();
    const HELLO: &'static str = "core.hello";

    fn route(&self, _: &str, (): &()) -> Result<Exec, ApiError> {
        Ok(Exec::Concurrent)
    }

    fn hello(&self, _: Option<&RawValue>, _: Limits) -> Result<((), Vec<u8>), ApiError> {
        Ok(((), b"{\"server\":\"fake\"}".to_vec()))
    }

    fn call(&self, name: &str, params: Option<Box<RawValue>>, _: usize) -> Call {
        if ["mitm.runScript", "connection.watch"].contains(&name) {
            return Box::pin(std::future::pending());
        }
        if name.ends_with(".watch") {
            let (sender, mut events) = mpsc::unbounded_channel();
            self.events.lock().unwrap().push(sender);
            let events = futures_util::stream::poll_fn(move |cx| events.poll_recv(cx));
            let reply = StreamReply {
                options: serde_json::from_str(params.unwrap().get()).unwrap(),
                snapshot: None,
                events: events
                    .map(|data| match data.is_empty() {
                        true => Encoded::Resync,
                        false => Encoded::Event { data, dropped: 0 },
                    })
                    .boxed(),
                due: Arc::default(),
            };
            return Box::pin(async { Ok(Reply::Stream(reply)) });
        }
        let body = json!({"sub": 7, "name": name, "params": params});
        Box::pin(async move { Ok(Reply::Unary(body.to_string().into())) })
    }
}

struct Attached {
    events: Arc<Mutex<Vec<UnboundedSender<Vec<u8>>>>>,
    core: tokio::task::JoinHandle<()>,
}

impl Attached {
    async fn to(host: &Arc<Host>, mut port: CorePort) -> Self {
        let (near, far) = link();
        let core = Core::default();
        let events = core.events.clone();
        let core = tokio::spawn(async move { Server::new(Arc::new(core)).serve(far).await });
        tokio::spawn(async move { port.serve(near, "{}", None, || ()).await });
        let mut app = App::connect(host);
        while app.call("core.hello", json!({})).await["result"].is_null() {
            tokio::task::yield_now().await;
        }
        Attached { events, core }
    }

    fn emit(&self, watch: usize, event: &str) -> bool {
        let events = self.events.lock().unwrap();
        events[watch].send(event.into()).is_ok()
    }

    async fn ended(&self, watch: usize) {
        let events = self.events.lock().unwrap()[watch].clone();
        let closed = timeout(SOON, events.closed()).await;
        closed.expect("the Core's side ends in time");
    }
}

#[tokio::test]
async fn clients_share_one_session_with_the_core() {
    let (_home, host, port) = host_and_port();
    let mut first = App::greeted(&host).await;
    assert_eq!(first.kind("core.stats", json!({})).await, "unavailable");
    let _core = Attached::to(&host, port).await;
    let mut second = App::greeted(&host).await;

    let greeting = first.result("core.hello", json!({})).await;
    assert_eq!(greeting, json!({"server": "fake"}));
    first.send("a\"b", "core.stats", json!({"from": 1}));
    second.send("a\"b", "core.stats", json!({"from": 2}));
    for (app, from) in [(&mut first, 1), (&mut second, 2)] {
        let answer = app.next().await;
        assert_eq!(answer["id"], "a\"b");
        let result = json!({"sub": 7, "name": "core.stats", "params": {"from": from}});
        assert_eq!(answer["result"], result);
    }
    let listed = listed();
    let others = METHODS.iter().map(|spec| spec.name);
    for name in others.filter(|name| !listed.contains(name)) {
        let refused = first.call(name, json!({})).await["error"].take();
        assert_eq!(refused["data"]["kind"], "unsupported", "{name}");
        assert_eq!(refused["data"]["method"], name);
    }
}

#[tokio::test]
async fn a_core_stream_reaches_the_client_that_opened_it() {
    let (_home, host, port) = host_and_port();
    let core = Attached::to(&host, port).await;
    let mut first = App::greeted(&host).await;
    let mut second = App::greeted(&host).await;
    let own = second.result("state.watch", json!({"credit": 1})).await;
    let opened = first
        .result("log.watch", json!({"credit": 0, "maxBatchMs": 0}))
        .await;
    let other = second
        .result("traffic.watch", json!({"credit": 1, "maxBatchMs": 0}))
        .await;
    assert_ne!(own["sub"], other["sub"]);

    assert!(core.emit(1, "\"up\""));
    assert_eq!(second.next().await["params"]["data"], json!(["up"]));
    assert!(core.emit(0, "\"line\""));
    second.notify("$/credit", json!({"sub": opened["sub"], "n": 1}));
    let early = timeout(Duration::from_millis(50), first.inbox.recv()).await;
    assert!(early.is_err(), "{early:?}");
    first.notify("$/credit", json!({"sub": opened["sub"], "n": 1}));
    assert_eq!(first.next().await["params"]["data"], json!(["line"]));
    second.result("scripts.reorder", json!({"ids": [8]})).await;
    assert_eq!(second.next().await["params"]["sub"], own["sub"]);
}

#[tokio::test]
async fn a_client_that_leaves_takes_its_core_calls_with_it() {
    let (_home, host, port) = host_and_port();
    let core = Attached::to(&host, port).await;
    let mut staying = App::greeted(&host).await;
    staying.send(9, "log.watch", json!({"credit": 1}));
    staying.next().await;
    let mut leaving = App::greeted(&host).await;
    leaving.result("log.watch", json!({"credit": 1})).await;
    drop(leaving);
    core.ended(1).await;
    assert!(core.emit(0, "1"));
    staying.next().await;

    staying.notify("$/cancel", json!({"id": 9}));
    core.ended(0).await;
    for (id, method) in [(3, "mitm.runScript"), (4, "connection.watch")] {
        staying.send(id, method, json!({}));
        staying.notify("$/cancel", json!({"id": id}));
        let answer = staying.next().await;
        assert_eq!(answer["id"], id);
        assert_eq!(answer["error"]["data"]["kind"], "cancelled", "{answer}");
    }
}

#[tokio::test]
async fn a_stream_cancelled_while_it_opens_sends_nothing() {
    let (_home, host, mut port) = host_and_port();
    let (near, End(outbox, mut inbox)) = link();
    tokio::spawn(async move { port.serve(near, "{}", None, || ()).await });
    let mut heard = async || -> Json {
        let message = timeout(SOON, inbox.recv()).await;
        serde_json::from_slice(&message.unwrap().unwrap()).unwrap()
    };
    let say = |rest: &str| {
        let message = format!(r#"{{"jsonrpc":"2.0",{rest}}}"#);
        outbox.send(message.into_bytes()).unwrap();
    };
    assert_eq!(heard().await["method"], "core.hello");
    say(r#""id":0,"result":{}"#);
    let mut app = App::greeted(&host).await;
    while app.call("core.hello", json!({})).await["result"].is_null() {
        tokio::task::yield_now().await;
    }
    app.send(1, "log.watch", json!({}));
    app.notify("$/cancel", json!({"id": 1}));
    app.send(2, "core.stats", json!({}));
    let opening = heard().await["id"].take();
    assert_eq!(heard().await["method"], "$/cancel");
    let last = heard().await["id"].take();
    say(&format!(r#""id":{opening},"result":{{"sub":7}}"#));
    say(r#""method":"$/event","params":{"sub":7,"seq":0,"data":[1]}"#);
    say(&format!(r#""id":{last},"result":1"#));
    assert_eq!(app.next().await["id"], 1);
    assert_eq!(app.next().await["id"], 2);
}

#[tokio::test]
async fn a_stream_the_core_ends_is_over_for_the_client_too() {
    let (_home, host, port) = host_and_port();
    let core = Attached::to(&host, port).await;
    let mut app = App::greeted(&host).await;
    let opened = app.result("log.watch", json!({"credit": 1})).await;
    assert!(core.emit(0, ""));
    let end = app.next().await;
    assert_eq!(end["params"]["sub"], opened["sub"]);
    assert_eq!(end["params"]["resync"], true, "{end}");
    app.send(4, "mitm.runScript", json!({}));
    app.result("core.stats", json!({})).await;
    core.core.abort();
    assert_eq!(app.next().await["id"], 4, "it is not ended twice");
}

#[tokio::test]
async fn a_core_that_ends_fails_what_it_was_doing() {
    let (_home, host, port) = host_and_port();
    let core = Attached::to(&host, port).await;
    let mut app = App::greeted(&host).await;
    let opened = app.result("log.watch", json!({"credit": 1})).await;
    app.send(4, "mitm.runScript", json!({}));
    app.result("scripts.reorder", json!({"ids": []})).await;
    core.core.abort();
    let end = app.next().await;
    assert_eq!(end["params"]["sub"], opened["sub"]);
    assert_eq!(end["params"]["resync"], true, "{end}");
    let answer = app.next().await;
    assert_eq!(answer["id"], 4);
    assert_eq!(answer["error"]["data"]["target"], "core", "{answer}");
    assert_eq!(app.kind("core.stats", json!({})).await, "unavailable");
}

fn listed() -> Vec<&'static str> {
    [&DIRECT[..], &EITHER].concat()
}

#[test]
fn every_listed_method_is_one_of_the_core_and_listed_once() {
    let listed = listed();
    for name in &listed {
        assert!(METHODS.iter().any(|spec| spec.name == *name), "{name}");
        assert_eq!(
            listed.iter().filter(|other| *other == name).count(),
            1,
            "{name}"
        );
    }
    for name in TOOLS {
        assert!(listed.contains(&name), "{name}");
    }
}

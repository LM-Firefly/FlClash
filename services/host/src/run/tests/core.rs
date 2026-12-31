use std::collections::{HashMap, VecDeque};
use std::sync::mpsc::{channel, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::GeneralState;
use concord_proto::{ApiError, DEFAULT_CREDIT};
use serde_json::{json, Value as Json};
use tokio::sync::mpsc::{self, UnboundedSender};
use tokio::task::JoinHandle;
use tokio::time::{sleep, timeout};

use crate::pipe;
use crate::relay::{greet, CorePort};
use crate::tests::net::{page, serve};
use crate::tests::updates::view;

const SOON: Duration = Duration::from_secs(10);

pub(crate) enum Answer {
    Result(Json),
    Error(ApiError),
    /// Given later, by `release`.
    Withheld,
}

/// What stands in for the Core: notes each call and answers it as a working one
/// would, unless told otherwise.
#[derive(Default)]
pub(crate) struct Script(Mutex<Inner>);

#[derive(Default)]
struct Inner {
    outbox: Option<UnboundedSender<Vec<u8>>>,
    seen: Vec<(String, Json)>,
    next: HashMap<&'static str, VecDeque<Answer>>,
    /// Before `next`, for a call with these params.
    next_of: Vec<(&'static str, Json, Answer)>,
    /// Once `next` has no more.
    always: HashMap<&'static str, Json>,
    /// The last call of each method.
    ids: HashMap<String, u64>,
    streams: HashMap<u64, Stream>,
    served: Option<&'static str>,
    held: Option<Sender<()>>,
}

/// As the Core does, sends nothing that no credit was given for.
struct Stream {
    credit: u64,
    held: VecDeque<String>,
}

impl Script {
    pub fn attach(&self, outbox: UnboundedSender<Vec<u8>>) {
        lock(&self.0).outbox = Some(outbox);
    }

    /// The far end is gone, as when its process ends.
    pub fn end(&self) {
        lock(&self.0).outbox = None;
    }

    pub fn next(&self, method: &'static str, answer: Answer) {
        let mut inner = lock(&self.0);
        inner.next.entry(method).or_default().push_back(answer);
    }

    /// For calls that may come in any order.
    pub fn next_of(&self, method: &'static str, params: Json, answer: Answer) {
        lock(&self.0).next_of.push((method, params, answer));
    }

    pub fn always(&self, method: &'static str, result: Json) {
        lock(&self.0).always.insert(method, result);
    }

    pub fn serve(&self, body: &'static str) {
        let mut inner = lock(&self.0);
        inner.served = Some(body);
        inner.held = None;
    }

    /// Opens a port for the requests, each noted as a call of `web.get`.
    pub fn web(self: &Arc<Self>) -> u16 {
        let script = self.clone();
        serve(move |url, credential| {
            let here = url.strip_prefix("http://127.0.0.1:");
            let named = here.and_then(|rest| rest.split_once('/'));
            let url = named.map_or(url.to_owned(), |(_, rest)| format!("http://{rest}"));
            script.page(&url, !credential.is_empty())
        })
    }

    /// Has the Core say that it listens at `web`, which the settings then follow.
    pub fn listens_at(&self, web: u16) {
        let mut general = json!(general(1));
        general["mixedPort"] = web.into();
        self.always("config.general", general);
    }

    fn page(&self, url: &str, proxied: bool) -> Option<Vec<u8>> {
        let mut inner = lock(&self.0);
        let params = json!({"url": url, "proxied": proxied});
        inner.seen.push(("web.get".into(), params));
        match inner.next.get_mut("web.get").and_then(VecDeque::pop_front) {
            Some(Answer::Withheld) => {
                let (held, released) = channel();
                inner.held = Some(held);
                drop(inner);
                let _ = released.recv();
            }
            Some(_) => return None,
            None => drop(inner),
        }
        let served = lock(&self.0).served?;
        Some(page(&[], served.as_bytes()))
    }

    /// What it is asked until it is asked for `last`.
    pub async fn seen_to(&self, last: &str) -> Vec<String> {
        let mut seen: Vec<String> = vec![];
        let asked = async {
            while !seen.iter().any(|call| call.starts_with(last)) {
                sleep(Duration::from_millis(5)).await;
                seen.extend(self.seen());
            }
        };
        let asked = timeout(SOON, asked).await;
        assert!(asked.is_ok(), "no {last} in {seen:?}");
        seen
    }

    pub fn take(&self, message: &[u8]) {
        let mut message: Json = serde_json::from_slice(message).unwrap();
        let method = message["method"].as_str().unwrap().to_owned();
        let mut inner = lock(&self.0);
        let params = message["params"].take();
        inner.seen.push((method.clone(), params.clone()));
        let Some(id) = message["id"].as_u64() else {
            if method == "$/credit" {
                let sub = params["sub"].as_u64().unwrap();
                inner.stream(sub).credit += params["n"].as_u64().unwrap();
                inner.pump(sub);
            }
            return;
        };
        inner.stream(id).credit = params["credit"].as_u64().unwrap_or(DEFAULT_CREDIT.into());
        inner.ids.insert(method.clone(), id);
        let mut of = inner.next_of.iter();
        let at = of.position(|(of, with, _)| *of == method && *with == params);
        let next = at.map(|at| inner.next_of.remove(at).2);
        let next = next.or_else(|| inner.next.get_mut(method.as_str())?.pop_front());
        let answer = next.unwrap_or_else(|| {
            let always = inner.always.get(method.as_str()).cloned();
            Answer::Result(always.unwrap_or_else(|| usual(&method, id)))
        });
        inner.answer(id, answer);
    }

    pub fn release(&self, method: &str, answer: Answer) {
        let mut inner = lock(&self.0);
        let id = inner.ids[method];
        inner.answer(id, answer);
    }

    pub fn open(&self, method: &str, snapshot: Json) {
        let sub = lock(&self.0).ids[method];
        let opened = json!({"sub": sub, "snapshot": snapshot});
        self.release(method, Answer::Result(opened));
    }

    pub fn event(&self, method: &str, data: Json) {
        self.events(method, vec![data]);
    }

    pub fn events(&self, method: &str, data: Vec<Json>) {
        self.events_after(0, method, data);
    }

    pub fn events_after(&self, dropped: u64, method: &str, data: Vec<Json>) {
        let data = Json::Array(data);
        let mut inner = lock(&self.0);
        let sub = inner.ids[method];
        let event = format!(
            "{{\"jsonrpc\":\"2.0\",\"method\":\"$/event\",\"params\":{{\"sub\":{sub},\"data\":{data},\"dropped\":{dropped}}}}}"
        );
        inner.stream(sub).held.push_back(event);
        inner.pump(sub);
    }

    pub fn resync(&self, method: &str) {
        let mut inner = lock(&self.0);
        let sub = inner.ids[method];
        let end = format!(
            "{{\"jsonrpc\":\"2.0\",\"method\":\"$/event\",\"params\":{{\"sub\":{sub},\"resync\":true}}}}"
        );
        inner.stream(sub).held.push_back(end);
        inner.pump(sub);
    }

    /// The calls since this was last asked, without those made on every start.
    pub fn seen(&self) -> Vec<String> {
        let seen = std::mem::take(&mut lock(&self.0).seen);
        let quiet = |method: &str| {
            let quiet = [
                "$/credit",
                "$/cancel",
                "core.hello",
                "core.lastWarnings",
                "config.general",
                "engine.state",
                "events.watch",
                "provider.list",
            ];
            quiet.contains(&method)
        };
        let seen = seen.into_iter().filter(|(method, _)| !quiet(method));
        seen.map(|(method, params)| match params {
            Json::Object(params) if params.is_empty() => method,
            params => format!("{method} {params}"),
        })
        .collect()
    }

    pub fn count(&self, method: &str) -> usize {
        let inner = lock(&self.0);
        inner.seen.iter().filter(|(seen, _)| seen == method).count()
    }
}

impl Inner {
    fn answer(&mut self, id: u64, answer: Answer) {
        let (key, body) = match answer {
            Answer::Result(result) => ("result", result),
            Answer::Error(ApiError { message, data }) => {
                let error = json!({"code": -32000, "message": message, "data": data});
                ("error", error)
            }
            Answer::Withheld => return,
        };
        self.send(format!(
            "{{\"jsonrpc\":\"2.0\",\"id\":{id},\"{key}\":{body}}}"
        ));
    }

    fn stream(&mut self, sub: u64) -> &mut Stream {
        self.streams.entry(sub).or_insert(Stream {
            credit: 0,
            held: VecDeque::new(),
        })
    }

    fn pump(&mut self, sub: u64) {
        while let Some(stream) = self.streams.get_mut(&sub).filter(|open| open.credit > 0) {
            let Some(event) = stream.held.pop_front() else {
                return;
            };
            stream.credit -= 1;
            self.send(event);
        }
    }

    fn send(&mut self, frame: String) {
        if let Some(outbox) = &self.outbox {
            let _ = outbox.send(frame.into_bytes());
        }
    }
}

pub(crate) fn led_to(web: u16, rows: &Json) -> Json {
    let rows = rows.to_string();
    let rows = rows.replace("http://", &format!("http://127.0.0.1:{web}/"));
    serde_json::from_str(&rows).unwrap()
}

/// Ends once `core` does.
pub(crate) async fn until(is_so: impl Fn() -> bool) {
    let so = async {
        while !is_so() {
            sleep(Duration::from_millis(5)).await;
        }
    };
    timeout(SOON, so).await.expect("in time");
}

pub(crate) async fn attach(port: &mut CorePort, core: &Arc<Script>) -> JoinHandle<()> {
    let (answers, mut answered) = mpsc::unbounded_channel();
    core.attach(answers);
    let core = core.clone();
    let (sender, pipe) = pipe(move |message| {
        core.take(&message);
        true
    });
    tokio::spawn(async move {
        while let Some(answer) = answered.recv().await {
            sender.send(answer);
        }
    });
    let attached = port.attach(greet(pipe, "{}").await.unwrap());
    tokio::spawn(async { drop(attached.await) })
}

fn usual(method: &str, id: u64) -> Json {
    match method {
        "core.hello" => json!({"server": {"version": concord_common::VERSION}}),
        "engine.state" => json!({"sub": id, "snapshot": {"state": "created"}}),
        "events.watch" | "connection.watch" | "dns.watch" | "log.watch" => json!({"sub": id}),
        "config.general" => json!(general(1)),
        "core.lastWarnings" => json!({"warnings": []}),
        "config.apply" => json!({"warnings": []}),
        "config.patch" => json!({"seq": 1}),
        "mitm.readModule" => view("one").unwrap(),
        "provider.list" => json!({"providers": []}),
        "proxy.select" => json!({"changed": true, "seq": 1}),
        "usage.take" => json!({"id": 0, "entries": []}),
        _ => json!({}),
    }
}

pub(crate) fn general(seq: u64) -> GeneralState {
    let state = json!({
        "seq": seq,
        "port": 0,
        "socksPort": 0,
        "redirPort": 0,
        "tproxyPort": 0,
        "mixedPort": 7890,
        "allowLan": false,
        "bindAddress": "*",
        "lanAllowedIps": [],
        "lanDisallowedIps": [],
        "authentication": [],
        "skipAuthPrefixes": [],
        "mode": "rule",
        "logLevel": "info",
        "ipv6": false,
        "tcpConcurrent": false,
        "unifiedDelay": false,
        "findProcessMode": "strict",
        "interfaceName": "",
        "routingMark": 0,
        "sniffing": false,
        "globalUa": "",
        "keepAliveIdle": 0,
        "keepAliveInterval": 0,
        "disableKeepAlive": false,
        "geoAutoUpdate": false,
        "geoUpdateInterval": 24,
        "geoxUrl": {},
        "tun": {
            "enable": false,
            "device": "",
            "autoRoute": false,
            "autoDetectInterface": false,
            "dnsHijack": [],
            "mtu": 9000,
        },
        "selections": {},
    });
    serde_json::from_value(state).unwrap()
}

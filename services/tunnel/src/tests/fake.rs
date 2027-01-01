use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::os::fd::{IntoRawFd, OwnedFd};
use std::path::Path;
use std::rc::Rc;
use std::time::Duration;

use serde_json::{json, Value};
use tokio::sync::mpsc::UnboundedSender;
use tokio::task::{yield_now, LocalSet};

use crate::core::Core;
use crate::error::Result;
use crate::platform::{Platform, Port};

/// What a run did to the system and to the Core, in order.
pub(super) type Steps = Rc<RefCell<Vec<String>>>;

pub(super) async fn local<T>(test: impl std::future::Future<Output = T>) -> T {
    LocalSet::new().run_until(test).await
}

/// Without letting the clock move.
pub(super) async fn until(holds: impl Fn() -> bool) {
    for _ in 0..1000 {
        if holds() {
            return;
        }
        yield_now().await;
    }
    panic!("it never held");
}

/// Answers like the Core, but for the calls it is told to hold.
#[derive(Default)]
pub(super) struct FakeCore {
    pub steps: Steps,
    pub sent: RefCell<Vec<String>>,
    pub answers: RefCell<HashMap<&'static str, Value>>,
    /// Sent right behind the answer to the method.
    pub events: RefCell<HashMap<&'static str, Value>>,
    pub held: RefCell<HashSet<&'static str>>,
    pub listening: Cell<i32>,
    pub takes_pressure: Cell<bool>,
    frames: RefCell<Option<UnboundedSender<Vec<u8>>>>,
}

impl FakeCore {
    pub fn new(steps: Steps) -> Rc<Self> {
        let core = Self {
            steps,
            ..Self::default()
        };
        let answers = [
            ("config.general", json!({"mixedPort": 7890})),
            (
                "engine.state",
                json!({"sub": 1, "snapshot": {"faults": []}}),
            ),
            ("usage.take", json!({"id": 0})),
        ];
        core.answers.borrow_mut().extend(answers);
        Rc::new(core)
    }

    pub fn methods(&self) -> Vec<String> {
        let sent = self.sent.borrow();
        let parsed = sent.iter().filter_map(|frame| {
            let frame: Value = serde_json::from_str(frame).ok()?;
            Some(frame["method"].as_str()?.to_owned())
        });
        parsed.collect()
    }

    pub fn params(&self, method: &str) -> Vec<Value> {
        let sent = self.sent.borrow();
        let parsed = sent.iter().filter_map(|frame| {
            let mut frame: Value = serde_json::from_str(frame).ok()?;
            (frame["method"] == method).then(|| frame["params"].take())
        });
        parsed.collect()
    }

    pub fn reply(&self, message: Value) {
        if let Some(frames) = &*self.frames.borrow() {
            let _ = frames.send(message.to_string().into_bytes());
        }
    }

    pub fn die(&self) {
        self.frames.borrow_mut().take();
    }
}

/// Of the rules, those the Core would tell for `params`.
fn page(list: &mut Value, params: &Value) {
    let Some(rules) = list["rules"].as_array_mut() else {
        return;
    };
    if let Some(search) = params["search"].as_str().map(str::to_lowercase) {
        rules.retain(|rule| {
            let texts = ["type", "payload", "target"].map(|field| rule[field].as_str().unwrap());
            texts
                .iter()
                .any(|text| text.to_lowercase().contains(&search))
        });
    }
    let offset = params["offset"].as_u64().unwrap_or_default() as usize;
    rules.drain(..offset.min(rules.len()));
    let limit = params["limit"]
        .as_u64()
        .map_or(rules.len(), |limit| limit as usize);
    let more = rules.len().saturating_sub(limit);
    rules.truncate(limit);
    list["more"] = more.into();
}

impl Core for FakeCore {
    fn start(&self) -> Result<()> {
        Ok(())
    }

    fn open(&self, frames: UnboundedSender<Vec<u8>>) -> u64 {
        self.frames.replace(Some(frames));
        1
    }

    fn send(&self, _session: u64, frame: &[u8]) -> bool {
        let text = String::from_utf8_lossy(frame).into_owned();
        let message: Value = serde_json::from_str(&text).unwrap();
        self.sent.borrow_mut().push(text);
        let method = message["method"].as_str().unwrap();
        let is_held = self.held.borrow().contains(method);
        let Some(id) = message["id"].as_u64().filter(|_| !is_held) else {
            return true;
        };
        let result = self.answers.borrow().get(method).cloned();
        let mut result = result.unwrap_or_else(|| json!({}));
        if method == "rule.list" && result["more"].is_null() {
            page(&mut result, &message["params"]);
        }
        // One that opens a stream with no number of its own gets one.
        if result["sub"] == 0 {
            result["sub"] = id.into();
        }
        // An answer that names an error is a refusal.
        let member = if result["error"].is_object() {
            json!({"jsonrpc": "2.0", "id": id, "error": result["error"]})
        } else {
            json!({"jsonrpc": "2.0", "id": id, "result": result})
        };
        self.reply(member);
        if let Some(mut event) = self.events.borrow().get(method).cloned() {
            if event["sub"] == 0 {
                event["sub"] = id.into();
            }
            self.reply(json!({"jsonrpc": "2.0", "method": "$/event", "params": event}));
        }
        true
    }

    fn adopt(&self, _descriptor: OwnedFd) -> u64 {
        self.steps.borrow_mut().push("adopt".into());
        9
    }

    fn listen(&self, _path: &Path, _token: &str) -> i32 {
        self.steps.borrow_mut().push("listen".into());
        self.listening.get()
    }

    fn pressure(&self, level: i32) -> bool {
        let takes = self.takes_pressure.get();
        if takes {
            self.steps.borrow_mut().push(format!("pressure {level}"));
        }
        takes
    }
}

/// Answers at once, but for what it is told to hold.
#[derive(Default)]
pub(super) struct FakePlatform {
    pub steps: Steps,
    pub port: RefCell<Option<Port>>,
    pub asked: RefCell<Vec<Value>>,
    pub held: RefCell<HashSet<&'static str>>,
    /// What it answers when asked for the system's resolvers.
    pub dns: RefCell<Vec<String>>,
    pub memory_left: Cell<Option<u64>>,
}

impl FakePlatform {
    pub fn tell(&self, message: Value) -> Option<std::sync::mpsc::Receiver<()>> {
        let port = self.port.borrow();
        port.as_ref().unwrap().tell(&message.to_string())
    }
}

impl Platform for FakePlatform {
    fn ask(&self, ask: &str) -> bool {
        let ask: Value = serde_json::from_str(ask).unwrap();
        let name = ask["ask"].as_str().unwrap().to_owned();
        self.asked.borrow_mut().push(ask.clone());
        if name != "log" {
            self.steps.borrow_mut().push(name.clone());
        }
        let Some(id) = ask["id"].as_u64() else {
            return true;
        };
        if self.held.borrow().contains(name.as_str()) {
            return true;
        }
        let ok = match name.as_str() {
            "establish" => json!({"fd": File::open("/dev/null").unwrap().into_raw_fd()}),
            "wifiName" => json!({"name": "Home"}),
            "readNetwork" => json!({"dns": *self.dns.borrow()}),
            _ => json!({}),
        };
        self.tell(json!({"tell": "answer", "id": id, "ok": ok}));
        true
    }

    fn interface_index(&self, name: &str) -> Option<u32> {
        (name == "wlan0").then_some(7)
    }

    fn exit_within(&self, _limit: Duration) {
        self.steps.borrow_mut().push("exitWithin".into());
    }

    fn exit(&self) {
        self.steps.borrow_mut().push("exit".into());
    }

    fn memory_left(&self) -> Option<u64> {
        self.memory_left.get()
    }
}

use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use concord_ipc::{respond, FramedChannel, Token};
use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter};
use interprocess::local_socket::tokio::{prelude::*, Listener};
use serde::de::IgnoredAny;
use serde_json::{json, Value as Json};
use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;
use tokio::time::{sleep, timeout};

use super::control::call_in;
use super::host::{device, opened};
use crate::access;
use crate::engine::control::Endpoint;
use crate::engine::dial::dial_each;
use crate::relay::Relay;
use crate::run::tests::core::{attach, until, Script};
use crate::tests::host::App;

const SOON: Duration = Duration::from_secs(10);
const A_WHILE: Duration = Duration::from_millis(300);
pub(crate) const TOKENS: [&str; 2] = [
    "00000000000000000000000000000001",
    "00000000000000000000000000000002",
];

/// Where the Core of a VPN extension listens.
pub(crate) struct Door {
    address: String,
    listener: Listener,
}

impl Door {
    fn address(directory: &Path) -> String {
        match cfg!(windows) {
            true => crate::desktop::address(),
            false => format!("{}/run/core.sock", directory.display()),
        }
    }

    pub fn open(directory: &Path) -> Self {
        Door::at(Door::address(directory))
    }

    fn at(address: String) -> Self {
        let listener = access::listen(&address).unwrap();
        Door { address, listener }
    }

    /// What the app tells the host of its tunnel.
    pub fn up(&self, token: &str) -> Json {
        let endpoint = json!({"address": self.address, "token": token});
        json!({"startedAt": 7, "tunnelUp": true, "endpoint": endpoint})
    }

    /// The Core the host reached, and what ends with their connection.
    pub async fn answer(&self, token: &str) -> (Arc<Script>, JoinHandle<()>) {
        let dialled = timeout(SOON, self.listener.accept()).await;
        let mut stream = dialled.expect("dialled in time").unwrap();
        let token = Token::parse(token).unwrap();
        respond(&mut stream, &token).await.unwrap();
        let (mut reader, mut writer) = FramedChannel::new(stream).split();
        let (answers, mut answered) = mpsc::unbounded_channel();
        let core = Arc::<Script>::default();
        core.attach(answers);
        tokio::spawn(async move {
            while let Some(answer) = answered.recv().await {
                if writer.send(answer).await.is_err() {
                    return;
                }
            }
        });
        let asked = core.clone();
        let ended = tokio::spawn(async move {
            while let Ok(Some(Incoming::Message(message))) = reader.recv().await {
                asked.take(&message);
            }
            asked.end();
        });
        (core, ended)
    }
}

#[tokio::test]
async fn a_tunnel_that_is_up_is_reached_once_the_app_can_make_its_config() {
    let (home, host, port) = opened();
    let door = Door::open(home.path());
    let mut here = host.serve_core(device("ios"), port, |_| ());
    let mut app = App::greeted(&host).await;
    app.result("run.begin", json!({})).await;
    app.result("run.observed", door.up(TOKENS[0])).await;
    let early = timeout(A_WHILE, door.listener.accept()).await;
    assert!(early.is_err(), "nothing can make a config yet");

    let reader = Arc::<Script>::default();
    let _serving = attach(&mut here.port, &reader).await;
    let (core, _ended) = door.answer(TOKENS[0]).await;
    let seen = core.seen_to("config.apply").await;
    let config = call_in(&seen, "config.apply");
    assert!(config.contains(r#""whole":{"#), "{config}");
    assert!(!config.contains("fallback"), "{config}");
}

#[tokio::test]
async fn a_connection_lasts_as_long_as_the_run_it_is_of() {
    let home = tempfile::tempdir().unwrap();
    let door = Door::open(home.path());
    let (relay, port) = Relay::open();
    let (endpoint, reached) = watch::channel(None);
    tokio::spawn(dial_each(reached, port, "{}".into(), |_| ()));
    let run = |token: &str| {
        endpoint.send_replace(Some(Endpoint {
            address: door.address.clone(),
            token: token.into(),
        }))
    };
    run(TOKENS[0]);
    let (first, ended) = door.answer(TOKENS[0]).await;
    until(|| relay.caller().is_some()).await;
    let session = relay.caller().unwrap().session();
    run(TOKENS[0]);
    sleep(A_WHILE).await;
    assert!(!ended.is_finished(), "it is the same run");

    run(TOKENS[1]);
    let (second, _ended) = door.answer(TOKENS[1]).await;
    timeout(SOON, ended).await.expect("it was let go").unwrap();
    let caller = || relay.caller().filter(|core| core.session() != session);
    until(|| caller().is_some()).await;
    first.seen();
    second.seen();
    let asked = caller().unwrap().call("asked", "{}").result::<IgnoredAny>();
    asked.await.unwrap();
    assert_eq!(
        (first.seen(), second.seen()),
        (vec![], vec!["asked".into()])
    );
}

#[tokio::test]
async fn a_core_that_is_not_there_is_tried_at_once_when_told_of_again() {
    let home = tempfile::tempdir().unwrap();
    let (_relay, port) = Relay::open();
    let address = Door::address(home.path());
    let at = Some(Endpoint {
        address: address.clone(),
        token: TOKENS[0].into(),
    });
    let (endpoint, reached) = watch::channel(at.clone());
    tokio::spawn(dial_each(reached, port, "{}".into(), |_| ()));
    // By now it waits longer than is waited for below.
    sleep(Duration::from_millis(1700)).await;
    let door = Door::at(address);
    endpoint.send_replace(at);
    let dialled = timeout(Duration::from_millis(700), door.listener.accept()).await;
    dialled.expect("at once").unwrap();
}

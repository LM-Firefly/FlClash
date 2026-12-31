use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use concord_message::{Encoded, Reply, StreamReply};
use concord_proto::ApiError;
use futures_util::StreamExt;
use serde_json::value::RawValue;
use serde_json::{json, Value as Json};
use tokio::time::{sleep, timeout};

use super::control::{app_with, call_in, App};
use super::sources::rows;
use crate::files::FINAL_CONFIG;
use crate::relay::EITHER;
use crate::run::status::CoreState;
use crate::run::tests::core::{attach, until, Answer};
use crate::run::{Inputs, Syncing};
use crate::tests::net::{page, serve};
use crate::updates::no_core;

const SOON: Duration = Duration::from_secs(10);
const NODES: &str = "proxies: [{name: n, type: socks5, server: 192.0.2.1, port: 1}]\n";

async fn begun() -> App {
    let app = app_with(&rows(), true, || {}).await;
    app.edit("/currentProfileId", json!(1)).await;
    app.call("run.begin", json!({})).await.unwrap();
    app.seen_to("config.apply").await;
    app
}

async fn applied() -> App {
    let app = begun().await;
    until(|| app.status().loaded).await;
    app
}

async fn alone() -> App {
    let app = applied().await;
    app.lose().await;
    app
}

impl App {
    async fn lose(&self) {
        self.core.end();
        until(|| self.status().core == CoreState::Disconnected).await;
    }

    async fn list(&self, name: &str, params: Json) -> Result<Reply, ApiError> {
        let list = EITHER.into_iter().find(|list| *list == name).unwrap();
        let params = RawValue::from_string(params.to_string()).unwrap();
        let listed = timeout(SOON, self.engine.list(list, Some(&params))).await;
        listed.expect("in time")
    }

    async fn unary(&self, name: &str, params: Json) -> Result<Json, ApiError> {
        match self.list(name, params).await? {
            Reply::Unary(told) => Ok(serde_json::from_slice(&told).unwrap()),
            Reply::Stream(_) => panic!("{name} is a stream"),
        }
    }

    async fn watch(&self) -> (Json, StreamReply) {
        let as_the_app = json!({"credit": 0});
        match self.list("proxy.watch", as_the_app).await.unwrap() {
            Reply::Stream(mut stream) => {
                let snapshot = stream.snapshot.take().unwrap();
                (serde_json::from_slice(&snapshot).unwrap(), stream)
            }
            Reply::Unary(_) => panic!("proxy.watch is no stream"),
        }
    }

    fn file(&self, entry: &str) -> PathBuf {
        self.base.app.home.path().join(entry)
    }

    fn use_provider(&self) {
        let url = format!("http://127.0.0.1:{}/nodes.example.org/", self.web);
        let sub = json!({"type": "http", "url": url});
        let group = json!({"name": "G", "type": "select", "use": ["sub"]});
        let profile = json!({"proxy-providers": {"sub": sub}, "proxy-groups": [group]});
        self.write_profile(1, &profile.to_string());
    }

    async fn provider(&self) -> Json {
        let sub = json!({"name": "sub"});
        self.unary("provider.get", sub).await.unwrap()
    }

    fn staged(&self) -> usize {
        fs::read_dir(self.file("temp")).map_or(0, Iterator::count)
    }
}

async fn is_over(stream: &mut StreamReply) {
    let last = timeout(SOON, stream.events.next()).await.expect("in time");
    assert!(matches!(last, Some(Encoded::Resync)));
}

async fn goes_on(stream: &mut StreamReply) {
    let next = timeout(Duration::from_millis(200), stream.events.next());
    assert!(next.await.is_err());
}

#[tokio::test]
async fn what_changes_in_the_core_reaches_a_client_that_gives_its_credit_later() {
    let app = applied().await;
    app.core.next("proxy.watch", Answer::Withheld);
    app.core.seen();
    let opens = async {
        until(|| app.core.count("proxy.watch") == 1).await;
        app.core.open("proxy.watch", json!({"order": ["Core"]}));
    };
    let ((_, mut stream), ()) = tokio::join!(app.watch(), opens);
    let changes = ["1", "2", "3", "4", "5", "6"].map(|name| json!({"removed": [name]}));
    app.core.events("proxy.watch", changes[..2].to_vec());
    for change in &changes[2..] {
        app.core.event("proxy.watch", change.clone());
    }
    for change in changes {
        let next = timeout(SOON, stream.events.next()).await.expect("in time");
        let Some(Encoded::Event { data, dropped: 0 }) = next else {
            panic!("the stream is over");
        };
        assert_eq!(serde_json::from_slice::<Json>(&data).unwrap(), change);
    }
}

#[tokio::test]
async fn a_core_that_ends_while_it_answers_leaves_the_list_to_the_host() {
    let app = applied().await;
    let of_core = json!({"sub": 1, "snapshot": {"order": ["Core"]}});
    app.core.next("proxy.watch", Answer::Result(of_core));
    let (told, mut stream) = app.watch().await;
    assert_eq!(told["order"], json!(["Core"]));

    app.core.next("proxy.watch", Answer::Withheld);
    let ends = async {
        until(|| app.core.count("proxy.watch") == 1).await;
        app.core.end();
    };
    app.core.seen();
    let ((told, mut last), ()) = tokio::join!(app.watch(), ends);
    assert!(told.to_string().contains("First"), "{told}");
    is_over(&mut stream).await;
    goes_on(&mut last).await;
}

#[tokio::test]
async fn however_a_core_ends_before_it_has_a_config_the_list_goes_on() {
    type End = fn(&App);
    let ends: [(&str, End); 4] = [
        ("is gone", |app| app.core.end()),
        ("takes none", |app| {
            let refused = ApiError::rejected("no", false);
            app.core.release("config.apply", Answer::Error(refused));
        }),
        ("takes one", |app| {
            let of_core = json!({"sub": 1, "snapshot": {"order": ["First"]}});
            app.core.next("proxy.watch", Answer::Result(of_core));
            let taken = json!({"warnings": []});
            app.core.release("config.apply", Answer::Result(taken));
        }),
        ("never came up", |app| {
            app.core.end();
            let status = app.base.sources.status.get().unwrap();
            status.edit(|status| status.core = CoreState::Disconnected);
        }),
    ];
    for (what, end) in ends {
        let app = app_with(&rows(), true, || {}).await;
        app.edit("/currentProfileId", json!(1)).await;
        app.core.next("config.apply", Answer::Withheld);
        app.call("run.begin", json!({})).await.unwrap();
        app.seen_to("config.apply").await;
        if what == "never came up" {
            let status = app.base.sources.status.get().unwrap();
            status.edit(|status| status.core = CoreState::Connecting);
        }
        let waits = timeout(Duration::from_millis(100), app.watch()).await;
        assert!(waits.is_err(), "{what}");
        let ended = async {
            sleep(Duration::from_millis(50)).await;
            end(&app);
        };
        let ((told, mut stream), ()) = tokio::join!(app.watch(), ended);
        assert!(told.to_string().contains("First"), "{what}: {told}");
        assert!(!app.status().applying || what == "takes one", "{what}");
        goes_on(&mut stream).await;
    }
}

#[tokio::test]
async fn another_config_leaves_none_of_the_last_one() {
    let app = alone().await;
    let made = app.file(FINAL_CONFIG);
    assert!(made.exists());
    app.edit("/currentProfileId", Json::Null).await;
    until(|| !made.exists()).await;

    let app = alone().await;
    let made = app.file(FINAL_CONFIG);
    fs::remove_file(app.file("profiles/1.yaml")).unwrap();
    app.list("proxy.watch", json!({})).await.err().unwrap();
    assert!(!made.exists());
}

#[tokio::test]
async fn an_edit_is_told_to_a_client_whose_list_failed() {
    let app = alone().await;
    app.write_profile(1, "proxies: [");
    let error = app.list("proxy.watch", json!({})).await.err().unwrap();
    assert_eq!(error.data.kind(), "rejected");
    let told = app.status().config_edits;
    app.write_profile(1, NODES);
    app.edit("/currentProfileId", Json::Null).await;
    until(|| app.status().config_edits > told).await;
    app.watch().await;
}

#[tokio::test]
async fn a_provider_only_a_core_can_download_is_told_apart() {
    let app = alone().await;
    let sub = |proxy: &str| {
        let url = format!("http://127.0.0.1:{}/nodes.example.org/", app.web);
        json!({"type": "http", "url": url, "proxy": proxy})
    };
    let subs = json!({"direct": sub(""), "through": sub("DIRECT")});
    let rules = json!({"direct": {"type": "http", "behavior": "domain", "url": "http://127.0.0.1:1/",
        "proxy": "DIRECT"}, "own": {"type": "http", "behavior": "domain", "url": "http://127.0.0.1:1/"}});
    let profile = json!({"proxy-providers": subs, "rule-providers": rules});
    app.write_profile(1, &profile.to_string());
    let told = app.unary("provider.list", json!({})).await.unwrap();
    let told = told["providers"].as_array().unwrap().iter();
    let mut told: Vec<_> = told
        .map(|it| {
            (
                it["name"].as_str(),
                it["type"].as_str(),
                it["awaitsCore"].as_bool(),
            )
        })
        .collect();
    told.sort();
    let expected = [
        (Some("direct"), Some("proxy"), Some(false)),
        (Some("direct"), Some("rule"), Some(true)),
        (Some("own"), Some("rule"), Some(true)),
        (Some("through"), Some("proxy"), Some(true)),
    ];
    assert_eq!(told, expected);
    let through = json!({"name": "through"});
    let through = app.unary("provider.get", through).await.unwrap();
    assert_eq!(through["awaitsCore"], true);
}

#[tokio::test]
async fn a_pick_is_listed_and_not_written() {
    let app = alone().await;
    let group = "proxies: [{name: a, type: direct}, {name: b, type: direct}]\n\
                 proxy-groups: [{name: G, type: select, proxies: [a, b]}]\n";
    app.write_profile(1, group);
    let now = |told: &Json| {
        let mut groups = told["groups"].as_array().unwrap().iter();
        groups.find(|group| group["name"] == "G").unwrap()["now"].clone()
    };
    let (told, mut stream) = app.watch().await;
    assert_eq!(now(&told), "a");
    let made = fs::read(app.file(FINAL_CONFIG)).unwrap();
    let pick = json!({"profile": 1, "group": "G", "proxy": "b"});
    app.call("run.pick", pick).await.unwrap();
    is_over(&mut stream).await;
    let (told, _) = app.watch().await;
    assert_eq!(now(&told), "b");
    assert_eq!(fs::read(app.file(FINAL_CONFIG)).unwrap(), made);
}

#[tokio::test]
async fn a_missing_file_is_downloaded_once_for_a_config() {
    let app = alone().await;
    app.use_provider();
    let (_, mut stream) = app.watch().await;
    app.seen_to("web.get").await;
    app.watch().await;
    sleep(Duration::from_millis(100)).await;
    assert_eq!(call_in(&app.core.seen(), "web.get"), "", "it failed once");
    goes_on(&mut stream).await;

    app.core.serve(NODES);
    let sub = json!({"name": "sub"});
    app.call("resources.update_provider", sub.clone())
        .await
        .unwrap();
    is_over(&mut stream).await;
    assert_eq!(app.provider().await["count"], 1);

    app.core.serve("<html>");
    app.call("resources.update_provider", sub)
        .await
        .unwrap_err();
    let provider = app.provider().await;
    assert_eq!(provider["count"], 1, "what is no list of nodes is not kept");
    let file = provider["path"].as_str().unwrap();
    assert_eq!(fs::read_to_string(file).unwrap(), NODES);
    assert_eq!(app.staged(), 0);
}

#[tokio::test]
async fn without_a_core_a_proxy_provider_is_reached_past_a_rule_set_of_its_name() {
    let app = alone().await;
    app.core.serve(NODES);
    let url = format!("http://127.0.0.1:{}/nodes.example.org/", app.web);
    let nodes = json!({"both": {"type": "http", "url": url}});
    let rules = json!({"both": {"type": "http", "behavior": "domain", "url": url}});
    let profile = json!({"proxy-providers": nodes, "rule-providers": rules});
    app.write_profile(1, &profile.to_string());
    let of = |kind: &str| json!({"name": "both", "type": kind});
    app.call("resources.update_provider", of("proxy"))
        .await
        .unwrap();
    let refused = app.call("resources.update_provider", of("rule")).await;
    assert_eq!(refused.unwrap_err(), no_core());
    for (kind, count) in [("proxy", 1), ("rule", 0)] {
        let told = app.unary("provider.get", of(kind)).await.unwrap();
        assert_eq!(
            (&told["type"], &told["count"]),
            (&json!(kind), &json!(count))
        );
    }
}

#[tokio::test]
async fn no_more_than_eight_files_are_downloaded_at_once() {
    let app = alone().await;
    let (asked, open) = (
        Arc::new(AtomicUsize::new(0)),
        Arc::new(AtomicBool::new(false)),
    );
    let (seen, is_open) = (asked.clone(), open.clone());
    let port = serve(move |_, _| {
        seen.fetch_add(1, Ordering::Relaxed);
        while !is_open.load(Ordering::Relaxed) {
            thread::sleep(Duration::from_millis(5));
        }
        Some(page(&[], NODES.as_bytes()))
    });
    let subs = (0..12).map(|n| {
        let url = format!("http://127.0.0.1:{port}/{n}");
        (n.to_string(), json!({"type": "http", "url": url}))
    });
    let subs = Json::Object(subs.collect());
    app.write_profile(1, &json!({"proxy-providers": subs}).to_string());
    app.watch().await;
    until(|| asked.load(Ordering::Relaxed) == 8).await;
    sleep(Duration::from_millis(100)).await;
    let first = asked.load(Ordering::Relaxed);
    open.store(true, Ordering::Relaxed);
    assert_eq!(first, 8);
    until(|| asked.load(Ordering::Relaxed) == 12).await;
}

#[tokio::test]
async fn a_core_and_a_close_do_not_wait_for_a_download() {
    for closes in [false, true] {
        let mut app = alone().await;
        app.use_provider();
        app.core.serve(NODES);
        app.core.next("web.get", Answer::Withheld);
        app.watch().await;
        app.seen_to("web.get").await;
        let path = app.provider().await["path"].take();
        if closes {
            let closed = app.engine.close(|_: &str| ());
            timeout(SOON / 5, closed).await.expect("in time").unwrap();
            timeout(SOON / 5, app.engine.ended())
                .await
                .expect("in time");
        } else {
            let composed = app.base.sources.compose(false, Syncing::default());
            timeout(SOON / 5, composed).await.expect("in time").err();
            let core = app.core.clone();
            let _serving = attach(&mut app.base.ports[0], &core).await;
        }
        app.core.serve(NODES);
        sleep(Duration::from_millis(100)).await;
        assert_eq!(app.staged(), 0, "{closes}");
        assert!(!PathBuf::from(path.as_str().unwrap()).exists());
    }
}

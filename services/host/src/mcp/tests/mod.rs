#[cfg(desktop)]
mod desktop;
mod edits;
#[cfg(unix)]
mod errands;
mod mask;
mod names;

use std::fs;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, TcpListener, UdpSocket};
use std::time::Duration;

use concord_proto::ApiError;
use mcp::tools::{page, shorten, PAGE};
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::{sleep, timeout};

use super::serving::CONNECTIONS;
use crate::engine::tests::ground::{phone_with, Phone};
use crate::engine::tests::host::opened_at;
use crate::run::tests::core::{until, Answer};
use crate::tests::commands::fill;
use crate::tests::fetch::profile;

const PROFILE: &str = include_str!("../../../tests/mcp_profile.yaml");
/// One the Core takes, unlike the above.
const SIMPLE: &str = "proxies:\n  - {name: a, type: socks5, server: 192.0.2.1, port: 1080}\n";
const MODERN: &str = "2026-07-28";
const FORMER: &str = "2025-11-25";
const TOOLS: [&str; 45] = [
    "status",
    "list_profiles",
    "list_proxies",
    "search_rules",
    "match_rule",
    "traffic",
    "read_profile",
    "list_connections",
    "list_requests",
    "list_dns_queries",
    "list_logs",
    "start",
    "stop",
    "use_profile",
    "update_profiles",
    "use_proxy",
    "test_proxies",
    "list_added_rules",
    "list_modules",
    "read_module",
    "add_rule",
    "change_rule",
    "move_rule",
    "delete_rule",
    "add_module",
    "edit_module",
    "switch_module",
    "delete_module",
    "edit_profile",
    "switch_rule",
    "update_rule_sets",
    "manage_profiles",
    "list_items",
    "edit_item",
    "set_mode",
    "list_captures",
    "read_capture",
    "switch_capture",
    "switch_core_logs",
    "add_rule_set",
    "switch_tun",
    "switch_system_proxy",
    "close_connections",
    "diagnose",
    "clear_dns_cache",
];

/// An assistant at a phone that has MCP on.
struct Bench {
    phone: Phone,
    port: u16,
    token: String,
}

#[derive(Debug)]
struct Reply {
    status: u16,
    body: Json,
    session: Option<String>,
}

/// The system also gives out ports that it refuses when asked for by number, and those where
/// another app listens on the loopback alone, which would be the one that answers.
fn free_port() -> u16 {
    let any = |port| TcpListener::bind((Ipv6Addr::UNSPECIFIED, port));
    loop {
        let port = any(0).unwrap().local_addr().unwrap().port();
        if any(port).is_ok() && TcpListener::bind((Ipv4Addr::LOCALHOST, port)).is_ok() {
            return port;
        }
    }
}

/// None where nobody listens.
async fn send(port: u16, head: &str, body: &str) -> Option<Reply> {
    let mut stream = TcpStream::connect(("127.0.0.1", port)).await.ok()?;
    let length = body.len();
    let request = format!("{head}\r\nHost: phone\r\nContent-Length: {length}\r\n\r\n{body}");
    stream.write_all(request.as_bytes()).await.ok()?;
    let mut answer = String::new();
    stream.read_to_string(&mut answer).await.ok()?;
    let (head, body) = answer.split_once("\r\n\r\n")?;
    Some(Reply {
        status: head.split(' ').nth(1)?.parse().ok()?,
        body: serde_json::from_str(body).unwrap_or_default(),
        session: head
            .lines()
            .find_map(|line| line.strip_prefix("mcp-session-id: "))
            .map(str::to_owned),
    })
}

async fn bench() -> Bench {
    bench_at(tempfile::tempdir().unwrap(), json!({})).await
}

/// With two profiles and the rows of `more`.
async fn bench_at(home: TempDir, more: Json) -> Bench {
    fs::create_dir_all(home.path().join("profiles")).unwrap();
    let rows = [(1, "Home"), (2, "Work")].map(|(id, label)| {
        fs::write(home.path().join(format!("profiles/{id}.yaml")), SIMPLE).unwrap();
        let mut row = profile("");
        row["id"] = id.into();
        row["label"] = label.into();
        row
    });
    fill(home.path(), &json!({"profiles": rows}));
    fill(home.path(), &more);
    let (host, core) = opened_at(&home, None);
    let mut bench = Bench {
        phone: phone_with((home, host, core)).await,
        port: free_port(),
        token: String::new(),
    };
    bench.set("/currentProfileId", 1).await;
    bench.set("/mcp/port", bench.port).await;
    bench.set("/mcp/enable", true).await;
    bench.token = bench.token_now();
    while bench.ask(FORMER, "ping", json!({})).await.is_none() {}
    bench
}

fn head(revision: &str, token: &str, more: &[(&str, &str)]) -> String {
    let mut head = format!(
        "POST /mcp HTTP/1.1\r\nAuthorization: Bearer {token}\r\nMCP-Protocol-Version: {revision}"
    );
    for (name, value) in more {
        head.push_str(&format!("\r\n{name}: {value}"));
    }
    head
}

fn message(method: &str, params: &Json) -> String {
    json!({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).to_string()
}

fn modern(mut params: Json) -> Json {
    params["_meta"] = json!({
        "io.modelcontextprotocol/protocolVersion": MODERN,
        "io.modelcontextprotocol/clientCapabilities": {},
    });
    params
}

impl Bench {
    fn token_now(&self) -> String {
        let (settings, _) = self.phone.engine().sources.shown().unwrap();
        settings.mcp().text("token").to_owned()
    }

    async fn set(&mut self, path: &str, value: impl Into<Json>) {
        let edit = json!({"set": {path: value.into()}});
        self.phone.app.result("settings.edit", edit).await;
    }

    async fn allow(&mut self, is_allowed: bool) {
        self.set("/mcp/allowEditing", is_allowed).await;
    }

    /// As a client that keeps to its revision does.
    async fn ask(&self, revision: &str, method: &str, params: Json) -> Option<Reply> {
        if revision == FORMER {
            let head = head(revision, &self.token, &[]);
            return send(self.port, &head, &message(method, &params)).await;
        }
        let name = params["name"].as_str().unwrap_or_default().to_owned();
        let mut more = vec![("Mcp-Method", method)];
        if !name.is_empty() {
            more.push(("Mcp-Name", &name));
        }
        let head = head(revision, &self.token, &more);
        send(self.port, &head, &message(method, &modern(params))).await
    }

    async fn listed(&self, revision: &str) -> Vec<String> {
        let reply = self.ask(revision, "tools/list", json!({})).await.unwrap();
        let tools = reply.body["result"]["tools"].as_array().unwrap().iter();
        tools
            .map(|tool| tool["name"].as_str().unwrap().into())
            .collect()
    }

    async fn call(&self, name: &str, arguments: Json) -> Result<Vec<String>, String> {
        let params = json!({"name": name, "arguments": arguments});
        let reply = self.ask(MODERN, "tools/call", params).await.unwrap();
        let result = &reply.body["result"];
        let content = result["content"].as_array().expect("a result").iter();
        let texts: Vec<String> = content
            .map(|text| text["text"].as_str().unwrap().into())
            .collect();
        match result["isError"] == true {
            true => Err(texts.concat()),
            false => Ok(texts),
        }
    }

    async fn told(&self, name: &str, arguments: Json) -> Json {
        let texts = self.call(name, arguments).await.unwrap();
        serde_json::from_str(&texts[0]).unwrap()
    }

    /// Leaves the Core unable to read a profile.
    fn spoil(&self, id: i64) {
        let path = format!("profiles/{id}.yaml");
        fs::write(
            self.phone.home.path().join(path),
            "proxies: [{name: a, type: vless, server: a.example, port: 443, uuid: x, tls: true, \
             ech-opts: {enable: true, config: '-'}}]",
        )
        .unwrap();
    }

    /// The core as one with a group and a rule.
    fn furnish(&self) {
        let group = json!({
            "name": "Auto", "type": "Selector", "now": "a", "all": ["a", "b"],
            "testUrl": "", "hidden": false, "icon": "", "emptyFallback": "",
        });
        let nodes = json!([{"name": "a", "type": "ss"}, {"name": "b", "type": "ss"}]);
        let rule = json!({"type": "DOMAIN", "payload": "one.test", "target": "Auto"});
        let found = json!({
            "mode": "rule", "rule": "DOMAIN", "payload": "one.test", "index": 0,
            "chains": ["a", "Auto"], "ip": "192.0.2.1", "unknown": [],
        });
        let core = &self.phone.core;
        let groups = json!({"order": ["Auto"], "groups": [group], "nodes": nodes});
        core.always("proxy.groups", groups);
        core.always("proxy.states", json!({"proxies": []}));
        core.always("rule.list", json!({"rules": [rule]}));
        core.always("rule.match", found);
    }
}

#[tokio::test]
async fn only_a_client_with_the_token_is_heard() {
    let bench = bench().await;
    assert_eq!(bench.token.len(), 32);
    let ping = message("ping", &json!({}));
    let head = |more: &[(&str, &str)]| head(FORMER, &bench.token, more);
    let whole = "x".repeat(1024 * 1024 + 1);
    let bare = "POST /mcp HTTP/1.1".to_owned();
    for (head, body, status) in [
        (head(&[]), &ping, 200),
        (bare.clone(), &ping, 401),
        (format!("{bare}\r\nAuthorization: Bearer "), &ping, 401),
        (format!("{bare}\r\nAuthorization: Bearer x"), &ping, 401),
        (
            format!("{bare}\r\nAuthorization: Basic {}", bench.token),
            &ping,
            401,
        ),
        (head(&[("Origin", "http://phone")]), &ping, 403),
        (head(&[("Origin", "null")]), &ping, 403),
        (head(&[]).replace("/mcp", "/"), &ping, 404),
        (head(&[]).replace("POST", "GET"), &ping, 405),
        (head(&[]), &whole, 413),
        (head(&[]), &"{".to_owned(), 400),
    ] {
        let reply = send(bench.port, &head, body).await.expect(&head);
        assert_eq!(reply.status, status, "{head}: {reply:?}");
        assert_eq!(reply.body["result"].is_object(), status == 200, "{head}");
    }
}

#[tokio::test]
async fn both_revisions_list_the_tools_and_call_one() {
    let bench = bench().await;
    for revision in [MODERN, FORMER] {
        assert_eq!(bench.listed(revision).await, TOOLS, "{revision}");
        let params = json!({"name": "status"});
        let called = bench.ask(revision, "tools/call", params).await.unwrap();
        let result = &called.body["result"];
        let status: Json =
            serde_json::from_str(result["content"][0]["text"].as_str().unwrap()).unwrap();
        assert_eq!(status["running"], false, "{status}");
        let kind = &result["resultType"];
        assert_eq!(kind == "complete", revision == MODERN, "{result}");
    }
    let none = json!({"name": "erase"});
    let reply = bench.ask(MODERN, "tools/call", none).await.unwrap();
    assert_eq!(reply.body["error"]["code"], -32602);
    let listed = bench.ask(MODERN, "tools/list", json!({})).await.unwrap();
    let result = &listed.body["result"];
    assert_eq!(
        (&result["ttlMs"], &result["cacheScope"]),
        (&json!(0), &json!("private"))
    );

    let hello = json!({"protocolVersion": "2024-11-05", "capabilities": {}});
    let hello = bench.ask(FORMER, "initialize", hello).await.unwrap();
    assert_eq!(hello.body["result"]["protocolVersion"], FORMER);
    let notice = json!({"jsonrpc": "2.0", "method": "notifications/initialized"});
    let head = head(FORMER, &bench.token, &[]);
    let reply = send(bench.port, &head, &notice.to_string()).await.unwrap();
    assert_eq!((reply.status, reply.body), (202, Json::Null));
    let found = bench.ask(MODERN, "server/discover", json!({})).await;
    let versions = &found.unwrap().body["result"]["supportedVersions"];
    assert_eq!(*versions, json!([MODERN, FORMER]));

    for (revision, status) in [(MODERN, 404), (FORMER, 200)] {
        let reply = bench.ask(revision, "no/such", json!({})).await.unwrap();
        let code = reply.body["error"]["code"].as_i64();
        assert_eq!((reply.status, code), (status, Some(-32601)), "{revision}");
    }
}

#[tokio::test]
async fn who_called_and_what_came_of_it_is_counted() {
    let mut bench = bench().await;
    let hello = json!({"clientInfo": {"name": " 编辑器\n"}});
    let hello = bench.ask(FORMER, "initialize", hello).await.unwrap();
    let session = hello.session.expect("a session");
    let former = head(FORMER, &bench.token, &[("Mcp-Session-Id", &session)]);
    let wrong = head(FORMER, "x", &[]);
    let status = message("tools/call", &json!({"name": "status"}));
    let odd = json!({"name": "traffic", "arguments": {"secret": 1}});
    for (head, body) in [
        (&former, &status),
        (&former, &message("tools/call", &odd)),
        (&wrong, &status),
    ] {
        send(bench.port, head, body).await.unwrap();
    }
    bench.call("add_rule", json!({})).await.unwrap_err();

    let calls = bench.phone.app.result("mcp.calls", json!({})).await;
    let calls = &calls["result"];
    let of = |client: &str, tool: &str, failures: u8| {
        json!({
            "client": client, "ip": "127.0.0.1", "tool": tool, "calls": 1, "failures": failures,
        })
    };
    let callers = [
        of("", "add_rule", 1),
        of("编辑器", "status", 0),
        of("编辑器", "traffic", 1),
    ];
    assert_eq!(calls["callers"], json!(callers));
    assert_eq!(calls["strangers"], json!([{"ip": "127.0.0.1", "calls": 1}]));
    let today = calls["today"].as_array().unwrap().iter();
    let mut ended: Vec<_> = today.map(|row| row["ended"].as_str().unwrap()).collect();
    ended.sort_unstable();
    assert_eq!(ended, ["arguments", "off", "well"]);

    let files = fs::read_dir(bench.phone.home.path()).unwrap();
    let files = files.map(|file| file.unwrap().path());
    let files = files.filter(|file| file.to_string_lossy().contains("usage.sqlite"));
    let kept: Vec<u8> = files.flat_map(|file| fs::read(file).unwrap()).collect();
    let is_kept = |text: &str| kept.windows(text.len()).any(|part| part == text.as_bytes());
    assert!(is_kept("add_rule") && is_kept("编辑器"));
    for text in ["secret", "running", &bench.token] {
        assert!(!is_kept(text), "{text}");
    }
}

#[tokio::test]
async fn a_client_that_goes_early_keeps_its_connection_until_it_is_counted() {
    let mut bench = bench().await;
    let (release, held) = std::sync::mpsc::channel::<()>();
    let usage = &bench.phone.engine().sources.usage;
    let holding = usage.run(move |_| Ok(held.recv().is_ok()));
    for _ in 0..CONNECTIONS {
        let mut stream = TcpStream::connect(("127.0.0.1", bench.port)).await.unwrap();
        let request = b"POST /mcp HTTP/1.1\r\nHost: phone\r\n\r\n";
        stream.write_all(request).await.unwrap();
    }
    let (head, ping) = (head(FORMER, &bench.token, &[]), message("ping", &json!({})));
    let mut next = Box::pin(send(bench.port, &head, &ping));
    let early = timeout(Duration::from_millis(500), &mut next).await;
    assert!(early.is_err(), "{early:?}");
    release.send(()).unwrap();
    assert!(holding.await.unwrap());
    assert_eq!(next.await.unwrap().status, 200);
    let calls = bench.phone.app.result("mcp.calls", json!({})).await;
    let strangers = json!([{"ip": "127.0.0.1", "calls": CONNECTIONS}]);
    assert_eq!(calls["result"]["strangers"], strangers);
}

#[tokio::test]
async fn a_request_whose_headers_say_another_thing_is_refused() {
    let bench = bench().await;
    let call = json!({"name": "status"});
    let named = ("Mcp-Name", "status");
    let method = ("Mcp-Method", "tools/call");
    let mut unlike = modern(call.clone());
    unlike["_meta"]["io.modelcontextprotocol/protocolVersion"] = "2027-01-01".into();
    let mut bare = modern(call.clone());
    bare["_meta"]
        .as_object_mut()
        .unwrap()
        .remove("io.modelcontextprotocol/clientCapabilities");
    for (revision, more, params, code) in [
        (MODERN, vec![method, named], modern(call.clone()), None),
        (
            MODERN,
            vec![method, ("Mcp-Name", "=?base64?c3RhdHVz?=")],
            modern(call.clone()),
            None,
        ),
        (
            FORMER,
            vec![method, named],
            modern(call.clone()),
            Some(-32020),
        ),
        (MODERN, vec![named], modern(call.clone()), Some(-32020)),
        (
            MODERN,
            vec![("Mcp-Method", "tools/list"), named],
            modern(call.clone()),
            Some(-32020),
        ),
        (
            MODERN,
            vec![method, ("Mcp-Name", "stop")],
            modern(call.clone()),
            Some(-32020),
        ),
        ("2027-01-01", vec![method, named], unlike, Some(-32022)),
        (MODERN, vec![method, named], bare, Some(-32602)),
        (MODERN, vec![method, named], call.clone(), Some(-32602)),
        ("2025-06-18", vec![], call, Some(-32022)),
    ] {
        let head = head(revision, &bench.token, &more);
        let reply = send(bench.port, &head, &message("tools/call", &params)).await;
        let reply = reply.unwrap();
        assert_eq!(reply.body["error"]["code"].as_i64(), code, "{head}");
        assert_eq!(reply.status == 200, code.is_none(), "{head}");
    }
}

#[tokio::test]
async fn a_new_token_ends_the_old_one() {
    let mut bench = bench().await;
    bench.set("/mcp/token", "").await;
    let old = bench.ask(FORMER, "ping", json!({})).await.unwrap();
    assert_eq!(old.status, 401);
    let new = bench.token_now();
    assert_eq!(new.len(), 32);
    assert_ne!(new, bench.token);
    bench.token = new;
    let reply = bench.ask(FORMER, "ping", json!({})).await.unwrap();
    assert_eq!(reply.status, 200);
}

#[tokio::test]
async fn a_port_another_app_has_is_told_until_another_is_set() {
    let mut bench = bench().await;
    assert_eq!(bench.phone.topic("mcp_fault"), Json::Null);
    let other = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let taken = other.local_addr().unwrap().port();
    for others_may_connect in [false, true] {
        bench.set("/mcp/allowLan", others_may_connect).await;
        bench.set("/mcp/port", taken).await;
        until(|| bench.phone.topic("mcp_fault") == "port_taken").await;
        let gone = bench.ask(FORMER, "ping", json!({})).await;
        assert!(gone.is_none(), "it left the port it had");
        bench.set("/mcp/port", bench.port).await;
        until(|| bench.phone.topic("mcp_fault").is_null()).await;
        bench.ask(FORMER, "ping", json!({})).await.unwrap();
    }
}

#[tokio::test]
async fn turned_off_and_on_it_finds_its_own_port_free() {
    let mut bench = bench().await;
    bench.set("/mcp/allowLan", true).await;
    for is_on in [false, true, false, true] {
        bench.set("/mcp/enable", is_on).await;
        let turned = async {
            while bench.ask(FORMER, "ping", json!({})).await.is_some() != is_on {
                sleep(Duration::from_millis(5)).await;
            }
        };
        let turned = timeout(Duration::from_secs(3), turned).await;
        assert!(turned.is_ok(), "it waits for a port it had itself: {is_on}");
        assert_eq!(bench.phone.topic("mcp_fault"), Json::Null);
    }
}

async fn is_open_at_another_address(port: u16) -> bool {
    let reached = TcpStream::connect((Ipv6Addr::LOCALHOST, port)).await;
    reached.is_ok()
}

#[tokio::test]
async fn other_devices_reach_it_only_while_the_user_lets_them() {
    let mut bench = bench().await;
    assert!(!is_open_at_another_address(bench.port).await);
    for is_let in [true, false, true, false] {
        bench.set("/mcp/allowLan", is_let).await;
        let turned = async {
            while is_open_at_another_address(bench.port).await != is_let
                || bench.ask(FORMER, "ping", json!({})).await.is_none()
            {
                sleep(Duration::from_millis(5)).await;
            }
        };
        let turned = timeout(Duration::from_secs(3), turned).await;
        assert!(
            turned.is_ok(),
            "it waits for a port it had itself: {is_let}"
        );
        assert_eq!(bench.phone.topic("mcp_fault"), Json::Null);
    }
}

/// This device in its network, not in a proxy's TUN, which answers at every port.
fn own_address() -> Option<IpAddr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((Ipv4Addr::new(224, 0, 0, 1), 9)).ok()?;
    Some(socket.local_addr().ok()?.ip())
}

#[tokio::test]
async fn peers_that_come_by_ipv6_are_heard_and_the_network_is_not() {
    let mut bench = bench().await;
    for is_let in [true, false, true] {
        bench.set("/mcp/allowTailscale", is_let).await;
        let turned = async {
            while is_open_at_another_address(bench.port).await != is_let
                || bench.ask(FORMER, "ping", json!({})).await.is_none()
            {
                sleep(Duration::from_millis(5)).await;
            }
        };
        let turned = timeout(Duration::from_secs(3), turned).await;
        assert!(turned.is_ok(), "{is_let}");
        if let Some(own) = own_address() {
            let reached = TcpStream::connect((own, bench.port)).await;
            assert!(reached.is_err(), "{is_let}");
        }
    }
}

#[tokio::test]
async fn turned_off_it_hears_nobody_and_keeps_nothing() {
    let mut bench = bench().await;
    let core = bench.phone.core.clone();
    bench.set("/appSettingProps/openLogs", true).await;
    until(|| core.count("dns.watch") == 1 && core.count("log.watch") > 0).await;
    let line = json!({"level": "info", "time": 1, "text": "one.test"});
    core.event("log.watch", line);
    let query = json!({
        "id": 1, "domain": "one.test", "type": "A", "initiator": "app", "answers": [],
        "delay": 1, "time": 1,
    });
    core.event("dns.watch", query);
    let kept = async |bench: &Bench| {
        let mut kept = [0, 0];
        for (count, tool) in kept.iter_mut().zip(["list_dns_queries", "list_logs"]) {
            let listed = bench.told(tool, json!({"search": "one.test"})).await;
            *count = listed["total"].as_u64().unwrap();
        }
        kept
    };
    while kept(&bench).await.contains(&0) {}
    let shared = bench.phone.engine().sources.records.watch().unwrap().0;
    assert!(!String::from_utf8(shared).unwrap().contains("one.test"));

    let mut open = TcpStream::connect(("127.0.0.1", bench.port)).await.unwrap();
    open.write_all(b"POST /mcp HTTP/1.1\r\n").await.unwrap();
    bench.set("/mcp/enable", false).await;
    let _ = open.read_to_end(&mut vec![]).await;
    assert!(bench.ask(FORMER, "ping", json!({})).await.is_none());
    bench.set("/mcp/enable", true).await;
    while bench.ask(FORMER, "ping", json!({})).await.is_none() {}
    assert_eq!(kept(&bench).await, [0, 0]);
}

#[tokio::test]
async fn it_starts_and_stops_the_run() {
    let bench = bench().await;
    let Bench { phone, port, token } = bench;
    let caller = |name: &'static str| {
        let head = head(FORMER, &token, &[]);
        let body = message("tools/call", &json!({"name": name}));
        tokio::spawn(async move { send(port, &head, &body).await.unwrap().body })
    };
    let mut phone = phone;
    for (name, up) in [("start", true), ("start", true), ("stop", false)] {
        let is_new = phone.topic("run")["running"] != up;
        let called = caller(name);
        if is_new {
            phone.asked(up).await;
            match up {
                true => phone.up().await,
                false => phone.down().await,
            }
        }
        let body = called.await.unwrap();
        let text = body["result"]["content"][0]["text"].as_str().unwrap();
        let status: Json = serde_json::from_str(text).expect(text);
        assert_eq!(
            (&status["running"], &status["ready"]),
            (&json!(up), &json!(up))
        );
    }
    phone
        .core
        .next("engine.start", refusal("the port is taken"));
    let called = caller("start");
    phone.asked(true).await;
    phone.up().await;
    phone.asked(false).await;
    phone.down().await;
    let result = called.await.unwrap()["result"].take();
    assert_eq!(result["isError"], true, "{result}");
    let text = result["content"][0]["text"].as_str().unwrap();
    assert!(text.contains("the port is taken"), "{text}");
}

fn refusal(message: &str) -> Answer {
    Answer::Error(ApiError::rejected(message, false))
}

#[tokio::test]
async fn why_a_profile_does_not_run_is_told() {
    let mut bench = bench().await;
    bench.spoil(2);
    bench.set("/currentProfileId", 2).await;
    // Without the app a start runs what the Core last took.
    bench.phone.app.result("run.begin", json!({})).await;
    let Bench { phone, port, token } = &mut bench;
    let head = head(FORMER, token, &[]);
    for params in [
        json!({"name": "start"}),
        json!({"name": "use_profile", "arguments": {"name": "Work"}}),
    ] {
        let body = message("tools/call", &params);
        let mut called = Box::pin(send(*port, &head, &body));
        let reply = loop {
            tokio::select! {
                reply = &mut called => break reply.unwrap(),
                () = sleep(Duration::from_millis(5)) => {}
            }
            if phone.topic("ground")["ask"] == "leave" {
                phone.down().await;
            }
        };
        let result = &reply.body["result"];
        assert_eq!(result["isError"], true, "{result}");
        let why = result["content"][0]["text"].as_str().unwrap();
        assert!(why.contains("ech config"), "{params}: {why}");
    }
}

#[tokio::test]
async fn a_start_says_at_once_why_the_run_has_no_profile() {
    let mut bench = bench().await;
    bench.phone.runs().await;
    bench.phone.app.result("run.begin", json!({})).await;
    bench.spoil(2);
    bench.set("/currentProfileId", 2).await;
    until(|| bench.phone.topic("run")["applied"]["state"] == "fallback").await;
    let started = timeout(Duration::from_secs(10), bench.told("start", json!({})));
    let status = started.await.expect("at once");
    assert_eq!(status["running"], true, "{status}");
    let why = status["error"]["message"].as_str().unwrap();
    assert!(why.contains("ech config"), "{why}");
}

#[tokio::test]
async fn each_tool_reaches_what_it_names() {
    let mut bench = bench().await;
    bench.furnish();
    bench.phone.runs().await;
    for (name, arguments, holds) in [
        ("status", json!({}), "Home"),
        ("list_profiles", json!({}), "Work"),
        ("list_proxies", json!({"limit": 1}), r#""node_count":2"#),
        ("search_rules", json!({"search": "one"}), "one.test"),
        (
            "match_rule",
            json!({"address": "https://one.test/page"}),
            "DOMAIN",
        ),
        ("traffic", json!({"days": 9999}), "days"),
        ("list_connections", json!({}), "connections"),
        ("list_requests", json!({}), "connections"),
        ("list_dns_queries", json!({}), "queries"),
        ("list_logs", json!({}), "lines"),
        ("use_proxy", json!({"name": "b"}), "b"),
        ("test_proxies", json!({"group": "Auto"}), "Auto"),
        ("use_profile", json!({"name": "Work"}), "Work"),
    ] {
        let texts = bench.call(name, arguments).await;
        let texts = texts.unwrap_or_else(|why| panic!("{name}: {why}"));
        assert!(texts[0].contains(holds), "{name}: {texts:?}");
    }
    let seen = bench.phone.core.seen();
    let matched = seen.iter().find(|call| call.starts_with("rule.match"));
    let matched = matched.unwrap();
    assert!(
        matched.contains("one.test") && matched.contains("443"),
        "{matched}"
    );
    assert_eq!(
        bench.told("status", json!({})).await["profile"]["name"],
        "Work"
    );
}

#[tokio::test]
async fn what_a_tool_does_not_take_is_refused() {
    let bench = bench().await;
    for (name, arguments, why) in [
        ("match_rule", json!({}), "address is missing"),
        ("match_rule", json!({"address": null}), "address is missing"),
        (
            "match_rule",
            json!({"address": 1}),
            "address has to be a string",
        ),
        (
            "match_rule",
            json!({"address": " "}),
            "That is no domain, IP address or URL.",
        ),
        (
            "match_rule",
            json!({"address": "a", "network": "icmp"}),
            "network is one of tcp, udp",
        ),
        (
            "match_rule",
            json!({"address": "a", "port": "x"}),
            "port has to be a number",
        ),
        ("status", json!({"all": true}), "There is no argument all"),
        ("status", json!([1]), "The arguments are not an object"),
    ] {
        assert_eq!(bench.call(name, arguments).await.unwrap_err(), why);
    }
}

#[tokio::test]
async fn a_profile_is_whole_only_once_that_is_allowed() {
    let mut bench = bench().await;
    for id in [1, 2] {
        let file = format!("profiles/{id}.yaml");
        fs::write(bench.phone.home.path().join(file), PROFILE).unwrap();
    }
    let read = async |bench: &Bench, arguments: Json| -> (Json, String) {
        let mut texts = bench.call("read_profile", arguments).await.unwrap();
        let text = texts.pop().unwrap();
        (serde_json::from_str(&texts[0]).unwrap(), text)
    };
    let (head, text) = read(&bench, json!({})).await;
    assert_eq!(
        (&head["name"], &head["masked"]),
        (&json!("Home"), &json!(true))
    );
    assert_eq!(head["next_offset"], Json::Null);
    assert!(!text.contains("s3cr3t"), "{text}");
    let (_, section) = read(&bench, json!({"name": "Work", "section": "listeners"})).await;
    assert!(section.starts_with("listeners:") && !section.contains("s3cr3t"));

    bench.allow(true).await;
    let (head, text) = read(&bench, json!({})).await;
    assert_eq!((&head["masked"], text.as_str()), (&json!(false), PROFILE));

    let long = format!("{PROFILE}# {}\n", "长".repeat(PAGE)) + &"  # line\n".repeat(PAGE / 4);
    fs::write(bench.phone.home.path().join("profiles/1.yaml"), &long).unwrap();
    let mut whole = String::new();
    let mut offset = json!(0);
    while !offset.is_null() {
        let (mut head, text) = read(&bench, json!({"offset": offset})).await;
        assert!(text.len() <= PAGE);
        assert_eq!(head["size"], long.len());
        whole.push_str(&text);
        offset = head["next_offset"].take();
    }
    assert!(whole == long);
    bench.allow(false).await;
    fs::write(
        bench.phone.home.path().join("profiles/1.yaml"),
        "a: [s3cr3t",
    )
    .unwrap();
    let why = bench.call("read_profile", json!({})).await.unwrap_err();
    assert!(!why.contains("s3cr3t"), "{why}");
}

#[test]
fn a_limit_is_of_the_nodes_of_all_groups() {
    let mut proxies = json!({"groups": [{"nodes": [1, 2]}, {"nodes": [3, 4]}, {"nodes": [5]}]});
    shorten(&mut proxies, 3);
    let shown = json!({"groups": [
        {"nodes": [1, 2], "node_count": 2},
        {"nodes": [3], "node_count": 2},
        {"nodes": [], "node_count": 1},
    ]});
    assert_eq!(proxies, shown);

    let mut logs = json!({"lines": []});
    shorten(&mut logs, 3);
    assert_eq!(logs, json!({"lines": []}));
}

#[test]
fn a_page_ends_with_a_line_and_never_within_a_character() {
    let lines = format!("{}\n{}", "a".repeat(PAGE - 2), "b".repeat(9));
    assert_eq!(
        page(&lines, 0).unwrap(),
        (&lines[..PAGE - 1], Some(PAGE - 1))
    );
    assert_eq!(page(&lines, PAGE - 1).unwrap(), ("bbbbbbbbb", None));
    let wide = "长".repeat(PAGE);
    let (text, next) = page(&wide, 0).unwrap();
    assert_eq!((text.len() % 3, next), (0, Some(text.len())));
    assert!(page(&wide, 1).is_err());
    assert!(page("a", 2).is_err());
}

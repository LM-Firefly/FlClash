mod errands;
mod live;

use std::collections::BTreeSet;
use std::fs;
use std::net::{Ipv4Addr, Ipv6Addr, TcpListener};
use std::rc::Rc;
use std::time::Duration;

use query::offered::{tool_on_iphone, Where, OFFERED};
use serde_json::{json, Value};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::task::spawn_local;
use tokio::time::{sleep, timeout};

use super::fake::local;
use super::run::Rig;
use crate::system::System;

const TOKEN: &str = "fedcba9876543210fedcba9876543210";
const MIB: u64 = 1 << 20;

struct Bench {
    rig: Rig,
    port: u16,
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

fn row(id: u64, host: &str) -> Value {
    json!({
        "id": id, "start": 1000 + id, "network": "tcp", "sourceIp": "198.18.0.1",
        "sourcePort": 4000, "destinationPort": 443, "host": host, "inboundType": "tun",
        "rule": "MATCH", "rulePayload": "", "chains": ["a", "Auto"], "upload": 1, "download": 2,
    })
}

async fn on_each_system(test: impl AsyncFn(Bench)) {
    for rig in [Rig::ios(), Rig::ohos()] {
        local(async { test(bench(rig).await).await }).await;
    }
}

/// With two connections open, of which the Core then tells that the first ended.
async fn bench(rig: Rig) -> Bench {
    let bench = Bench {
        rig,
        port: free_port(),
    };
    let core = &bench.rig.core;
    core.answers.borrow_mut().extend([
        ("config.general", json!({"mixedPort": 7890, "mode": "rule"})),
        (
            "connection.watch",
            json!({"sub": 0, "snapshot": {"connections": [row(1, "one.test"), row(2, "two.test")]}}),
        ),
        ("dns.watch", json!({"sub": 0})),
        ("log.watch", json!({"sub": 0})),
        (
            "traffic.watch",
            json!({"sub": 0, "snapshot": {"up": 0, "down": 0, "totalUp": 5, "totalDown": 6}}),
        ),
    ]);
    let ended = json!({
        "closed": [1], "counters": [{"id": 1, "upload": 7, "download": 8}],
        "ended": [{"id": 1, "reason": "reset", "endedAt": 1500, "message": "reset by peer"}],
    });
    let query = json!({
        "id": 1, "domain": "one.test", "type": "A", "initiator": "app", "delay": 3, "time": 9,
        "answers": ["192.0.2.1"],
    });
    let events = [
        ("connection.watch", json!({"sub": 0, "data": [ended]})),
        ("dns.watch", json!({"sub": 0, "data": [query]})),
    ];
    core.events.borrow_mut().extend(events);
    bench.hand_over(json!({}), "");
    bench.rig.up().await;
    while bench.post(TOKEN, "ping", json!({})).await.is_none() {
        sleep(Duration::from_millis(5)).await;
    }
    bench
}

impl Bench {
    /// As the host does, with `more` over what it usually says.
    fn hand_over(&self, more: Value, profile: &str) {
        let mut given = json!({
            "port": self.port, "allowLan": false, "token": TOKEN, "version": "1.2.3", "coreLogs": false,
            "closeConnections": true,
            "testUrl": "http://test/", "trusted": false,
            "profile": {"id": 1, "name": "Home"},
            "profiles": [{"id": 1, "name": "Home", "current": true}],
            "file": {"size": profile.len(), "sections": []}, "unreadable": null,
        });
        let fields = given.as_object_mut().unwrap();
        fields.extend(more.as_object().unwrap().clone());
        fs::create_dir_all(self.rig.file("mcp")).unwrap();
        fs::write(self.rig.file("mcp/profile.yaml"), profile).unwrap();
        fs::write(self.rig.file("mcp/mcp.json"), given.to_string()).unwrap();
    }

    async fn standing_changed(&self) {
        self.rig.platform.tell(json!({"tell": "standingChanged"}));
        sleep(Duration::from_millis(50)).await;
    }

    /// None where nobody listens.
    async fn post(&self, token: &str, method: &str, params: Value) -> Option<(u16, Value)> {
        let mut stream = TcpStream::connect(("127.0.0.1", self.port)).await.ok()?;
        let message = json!({"jsonrpc": "2.0", "id": 1, "method": method, "params": params});
        let message = message.to_string();
        let head = format!(
            "POST /mcp HTTP/1.1\r\nHost: phone\r\nAuthorization: Bearer {token}\r\n\
             MCP-Protocol-Version: 2025-11-25\r\nContent-Length: {}\r\n\r\n",
            message.len()
        );
        stream.write_all((head + &message).as_bytes()).await.ok()?;
        let mut answer = String::new();
        let read = stream.read_to_string(&mut answer);
        timeout(Duration::from_secs(10), read).await.unwrap().ok()?;
        let (head, body) = answer.split_once("\r\n\r\n")?;
        let status = head.split(' ').nth(1)?.parse().ok()?;
        Some((status, serde_json::from_str(body).unwrap_or_default()))
    }

    async fn call(&self, name: &str, arguments: Value) -> Result<Vec<String>, String> {
        let params = json!({"name": name, "arguments": arguments});
        let (_, answer) = self.post(TOKEN, "tools/call", params).await.unwrap();
        let result = &answer["result"];
        let content = result["content"].as_array().expect("a result").iter();
        let texts = content.map(|text| text["text"].as_str().unwrap().to_owned());
        let texts: Vec<_> = texts.collect();
        match result["isError"] == true {
            true => Err(texts.concat()),
            false => Ok(texts),
        }
    }

    async fn told(&self, name: &str, arguments: Value) -> Value {
        let texts = self.call(name, arguments).await.unwrap();
        serde_json::from_str(&texts[0]).unwrap()
    }
}

#[tokio::test]
async fn it_listens_for_as_long_as_the_app_has_it_on() {
    on_each_system(async |bench| {
        let (status, _) = bench.post("x", "ping", json!({})).await.unwrap();
        assert_eq!(status, 401);
        let (_, listed) = bench.post(TOKEN, "tools/list", json!({})).await.unwrap();
        let tools = listed["result"]["tools"].as_array().unwrap().iter();
        let names: Vec<_> = tools.map(|tool| tool["name"].as_str().unwrap()).collect();
        let mut known = vec![
            "status",
            "stop",
            "list_profiles",
            "list_proxies",
            "use_proxy",
            "test_proxies",
            "search_rules",
            "match_rule",
            "traffic",
            "read_profile",
            "list_connections",
            "list_requests",
            "list_dns_queries",
            "list_logs",
        ];
        known.extend(mcp::stored::ALL.iter().map(|tool| tool.name));
        known.extend(mcp::live::ALL.iter().map(|tool| tool.name));
        assert_eq!(names, known);
        assert_eq!(names.len(), 42);
        let start = json!({"name": "start", "arguments": {}});
        let (_, refused) = bench.post(TOKEN, "tools/call", start).await.unwrap();
        assert!(refused["error"].is_object(), "{refused}");

        fs::remove_dir_all(bench.rig.file("mcp")).unwrap();
        bench.standing_changed().await;
        assert!(bench.post(TOKEN, "ping", json!({})).await.is_none());

        bench.hand_over(json!({"token": "another"}), "");
        bench.standing_changed().await;
        let (status, _) = bench.post(TOKEN, "ping", json!({})).await.unwrap();
        assert_eq!(status, 401);
    })
    .await;
}

#[tokio::test]
async fn the_phone_lists_what_the_host_does() {
    for of in &OFFERED {
        assert_eq!(of.on_iphone, tool_on_iphone(of.tool), "{}", of.name);
    }
    local(async {
        let bench = bench(Rig::ios()).await;
        let (_, listed) = bench.post(TOKEN, "tools/list", json!({})).await.unwrap();
        let tools = listed["result"]["tools"].as_array().unwrap().iter();
        let listed: BTreeSet<_> = tools.map(|tool| tool["name"].as_str().unwrap()).collect();
        let offered = OFFERED.iter().filter(|of| of.on_iphone != Where::Never);
        assert_eq!(listed, offered.map(|of| of.tool).collect());
    })
    .await;
}

#[tokio::test]
async fn other_devices_reach_it_only_while_the_user_lets_them() {
    on_each_system(async |bench| {
        // An address of this device that is not the one it always listens at.
        let others = (Ipv6Addr::LOCALHOST, bench.port);
        for allowed in [None, Some(true), Some(false), Some(true), None] {
            bench.hand_over(json!({"allowLan": allowed}), "");
            if allowed.is_none() {
                let file = bench.rig.file("mcp/mcp.json");
                let mut given: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
                given.as_object_mut().unwrap().remove("allowLan");
                fs::write(file, given.to_string()).unwrap();
            }
            bench.standing_changed().await;
            let is_open = TcpStream::connect(others).await.is_ok();
            assert_eq!(is_open, allowed == Some(true), "{allowed:?}");
            let (status, _) = bench.post(TOKEN, "ping", json!({})).await.unwrap();
            assert_eq!(status, 200, "{allowed:?}");
        }
    })
    .await;
}

#[tokio::test]
async fn peers_of_the_tailnet_are_heard_by_ipv6_too_while_the_user_lets_them() {
    on_each_system(async |bench| {
        for allowed in [true, false, true] {
            bench.hand_over(json!({"allowTailscale": allowed}), "");
            bench.standing_changed().await;
            let reached = TcpStream::connect((Ipv6Addr::LOCALHOST, bench.port)).await;
            assert_eq!(reached.is_ok(), allowed);
            let (status, _) = bench.post(TOKEN, "ping", json!({})).await.unwrap();
            assert_eq!(status, 200, "{allowed}");
        }
    })
    .await;
}

#[tokio::test]
async fn an_iphone_listens_anew_in_another_network_and_keeps_who_is_connected() {
    on_each_system(async |bench| {
        let connect = async || TcpStream::connect(("127.0.0.1", bench.port)).await.unwrap();
        let mut served = [connect().await, connect().await];
        // Two are served at a time, so this one waits at the listener and ends with it.
        let mut waiting = connect().await;
        sleep(Duration::from_millis(50)).await;
        let network = json!({"tell": "networkChanged", "network": {"id": 4}});
        bench.rig.platform.tell(network);
        let mut byte = [0];
        let ended = timeout(Duration::from_millis(500), waiting.read(&mut byte)).await;
        assert_eq!(ended.is_ok(), bench.rig.system == System::Ios);

        let first = &mut served[0];
        first.write_all(b"GET / HTTP/1.1\r\n\r\n").await.unwrap();
        let read = timeout(Duration::from_secs(10), first.read(&mut byte)).await;
        assert_eq!(read.unwrap().unwrap(), 1);
        drop((served, waiting));
        let (status, _) = bench.post(TOKEN, "ping", json!({})).await.unwrap();
        assert_eq!(status, 200);
    })
    .await;
}

#[tokio::test]
async fn what_the_core_closed_is_told_until_memory_is_short() {
    local(async {
        let bench = bench(Rig::ios()).await;
        let requests = bench.told("list_requests", json!({})).await;
        assert_eq!(requests["total"], 2);
        let closed = requests["connections"].as_array().unwrap().iter();
        let closed: Vec<_> = closed.filter(|row| !row["closed_at"].is_null()).collect();
        assert_eq!(closed.len(), 1);
        assert_eq!(
            (&closed[0]["closed_at"], &closed[0]["error"]),
            (&json!(1500), &json!("reset by peer"))
        );

        let queries = bench.told("list_dns_queries", json!({})).await;
        assert_eq!(queries["queries"][0]["domain"], "one.test");

        // The Core closes its connections at 5 MiB.
        for (left, is_short) in [(5 * MIB + 1, false), (5 * MIB, true)] {
            bench.rig.platform.memory_left.set(Some(left));
            let told = bench.call("list_requests", json!({})).await;
            assert_eq!(told.is_err(), is_short, "{told:?}");
        }
        bench.rig.platform.memory_left.set(None);
        let requests = bench.told("list_requests", json!({})).await;
        let mut rows = requests["connections"].as_array().unwrap().iter();
        assert!(rows.all(|row| row["closed_at"].is_null()));
    })
    .await;
}

#[tokio::test]
async fn a_look_at_the_core_leaves_no_stream_behind() {
    on_each_system(async |bench| {
        let before = bench.rig.core.params("$/cancel").len();
        let traffic = bench.told("traffic", json!({})).await;
        assert_eq!(
            (&traffic["upload"], &traffic["download"]),
            (&json!(5), &json!(6))
        );
        let found = bench
            .told("list_connections", json!({"search": "two"}))
            .await;
        assert_eq!(
            (&found["total"], &found["connections"][0]["id"]),
            (&json!(1), &json!(2))
        );
        assert_eq!(bench.rig.core.params("$/cancel").len(), before + 2);

        bench.rig.core.answers.borrow_mut().insert(
            "connection.watch",
            json!({"sub": 0, "snapshot": {"connections": [row(2, "two.test")], "more": 30}}),
        );
        let all = bench.told("list_connections", json!({"limit": 1})).await;
        assert_eq!(all["total"], 31);
        let some = bench
            .told("list_connections", json!({"search": "two"}))
            .await;
        assert_eq!(
            (&some["total"], &some["not_searched"]),
            (&json!(1), &json!(30))
        );
        let asked = bench.rig.core.params("connection.watch");
        let asked: Vec<_> = asked.iter().map(|asked| &asked["limit"]).collect();
        assert_eq!(asked, [500, 500, 1, 500]);
    })
    .await;
}

#[tokio::test]
async fn a_rule_is_found_by_the_text_it_is_shown_with() {
    on_each_system(async |bench| {
        let mut rules: Vec<_> = (0..4500)
            .map(|index| {
                json!({"index": index, "type": "Domain", "payload": "a.test", "target": "Auto"})
            })
            .collect();
        for (index, kind, payload) in [
            (4100, "AND", "((DomainSuffix,x.test) && (DstPort,443))"),
            (4200, "NOT", "(!(DomainSuffix,x.test))"),
        ] {
            rules[index]["type"] = kind.into();
            rules[index]["payload"] = payload.into();
        }
        let core = &bench.rig.core;
        core.answers
            .borrow_mut()
            .insert("rule.list", json!({"rules": rules}));
        bench.hand_over(json!({"trusted": true}), "");
        bench.standing_changed().await;

        for (search, total) in [
            ("DOMAIN-SUFFIX", 2),
            ("DOMAIN-SUFFIX,x.test", 2),
            ("-suffix,X.test", 2),
            ("((DOMAIN-SUFFIX", 2),
            ("x.test),(DST-PORT,443", 1),
            ("DOMAIN-SUFFIX,y.test", 0),
        ] {
            let given = json!({"search": search, "limit": 1});
            let found = bench.told("search_rules", given).await;
            assert_eq!(found["total"], total, "{search}");
            let shown = found["rules"].as_array().unwrap();
            assert_eq!(shown.len(), total.min(1), "{search}");
            assert!(shown.iter().all(|rule| rule["index"] == 4100), "{search}");
            assert!(found["more"].is_null(), "{search}");
        }
        let asked = core.params("rule.list");
        assert!(
            asked.iter().all(|asked| asked["limit"] == 2000),
            "{asked:?}"
        );
    })
    .await;
}

#[tokio::test]
async fn the_core_is_asked_for_no_more_than_is_told() {
    on_each_system(async |bench| {
        let rule = json!({"index": 41, "type": "DOMAIN", "payload": "one.test", "target": "Auto"});
        let group = json!({
            "name": "Auto", "type": "Selector", "now": "a", "all": ["a"], "more": 899,
            "testUrl": "", "hidden": false, "icon": "", "emptyFallback": "",
        });
        let health = json!({
            "url": "http://test/", "alive": true, "history": [{"time": 9, "delay": 30}],
        });
        bench.rig.core.answers.borrow_mut().extend([
            ("rule.list", json!({"rules": [rule], "more": 6})),
            (
                "proxy.groups",
                json!({"order": ["Auto"], "groups": [group], "nodes": [{"name": "a", "type": "ss"}]}),
            ),
            (
                "proxy.states",
                json!({"proxies": [{"name": "a", "udp": true, "alive": true, "history": [], "extra": [health]}]}),
            ),
        ]);
        // Without it the extension looks through more by itself.
        bench.hand_over(json!({"trusted": true}), "");
        bench.standing_changed().await;

        let rules = bench.told("search_rules", json!({"search": "one", "limit": 1})).await;
        assert_eq!((&rules["total"], &rules["rules"][0]["index"]), (&json!(7), &json!(41)));
        assert_eq!(
            bench.rig.core.params("rule.list"),
            [json!({"search": "one", "limit": 1})]
        );

        let groups = bench.told("list_proxies", json!({"limit": 1})).await;
        let group = &groups["groups"][0];
        assert_eq!((&group["node_count"], &group["selected"]), (&json!(900), &json!("a")));
        let node = json!({"name": "a", "type": "ss", "delay": 30, "tested_at": 9});
        assert_eq!(group["nodes"], json!([node]));
        assert_eq!(
            bench.rig.core.params("proxy.groups"),
            [
                json!({"search": null, "limit": 0}),
                json!({"group": "Auto", "search": null, "limit": 1}),
            ]
        );
        let unclear = bench.call("list_proxies", json!({"name": "b"})).await;
        assert!(unclear.unwrap_err().contains("Give more of the name"));
        assert_eq!(bench.rig.core.params("proxy.states"), [json!({"names": ["a"]})]);
        let asked = bench.rig.core.params("proxy.groups");
        assert!(asked.iter().all(|asked| asked["limit"].as_u64() <= Some(500)));

        let status = bench.told("status", json!({})).await;
        assert_eq!(status["node"], json!({"group": "Auto", "name": "a"}));
        assert_eq!((&status["running"], &status["ready"]), (&json!(true), &json!(true)));
    })
    .await;
}

#[tokio::test]
async fn a_profile_is_read_a_page_at_a_time() {
    on_each_system(async |bench| {
        let rules = format!("rules:\n{}", "  - DOMAIN,例子.test,DIRECT\n".repeat(4000));
        let profile = format!("dns: {{}}\n{rules}");
        let sections = json!([["dns", 0, 8], ["rules", 8, profile.len()]]);
        let file = json!({"size": profile.len(), "sections": sections, "version": "v1"});
        bench.hand_over(json!({ "file": file }), &profile);

        for (section, whole) in [(json!({}), &profile), (json!({"section": "rules"}), &rules)] {
            let (mut read, mut pages, mut given) = (String::new(), 0, section);
            loop {
                let texts = bench.call("read_profile", given.clone()).await.unwrap();
                let head: Value = serde_json::from_str(&texts[0]).unwrap();
                assert_eq!(
                    (&head["masked"], &head["size"]),
                    (&json!(true), &json!(whole.len()))
                );
                read += &texts[1];
                assert_eq!(head["version"], "v1");
                pages += 1;
                if head["next_offset"].is_null() {
                    break;
                }
                given["offset"] = head["next_offset"].clone();
            }
            assert!(pages > 1);
            assert_eq!(&read, whole);
        }
        let missing = bench.call("read_profile", json!({"section": "tun"})).await;
        assert!(missing.unwrap_err().contains("dns, rules"));

        fs::write(bench.rig.file("mcp/profile.yaml"), "dns: {}\n").unwrap();
        let changed = bench.call("read_profile", json!({})).await;
        assert!(changed.unwrap_err().contains("just changed"));

        bench.hand_over(json!({"file": null, "unreadable": "It is no YAML."}), "");
        let why = bench.call("read_profile", json!({})).await;
        assert_eq!(why.unwrap_err(), "It is no YAML.");
    })
    .await;
}

/// A group with `nodes` nodes, of which the first is picked, beside one that picks by itself.
fn groups(nodes: usize) -> Value {
    let names: Vec<_> = (0..nodes).map(|n| format!("node-{n}")).collect();
    let group = |name: &str, kind: &str| {
        json!({
            "name": name, "type": kind, "now": names[0], "all": names, "testUrl": "",
            "hidden": false, "icon": "", "emptyFallback": "",
        })
    };
    let kinds: Vec<_> = names
        .iter()
        .map(|name| json!({"name": name, "type": "ss"}))
        .collect();
    let groups = [group("Fast", "URLTest"), group("Pick", "Selector")];
    json!({"order": ["Fast", "Pick"], "groups": groups, "nodes": kinds})
}

fn left(bench: &Bench, what: &str) -> Vec<Value> {
    let files = fs::read_dir(bench.rig.file(what));
    let files = files.into_iter().flatten().map(|file| file.unwrap().path());
    let read = |path| serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
    files.map(read).collect()
}

#[tokio::test]
async fn a_node_is_picked_at_the_core() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        core.answers.borrow_mut().extend([
            ("proxy.groups", groups(3)),
            ("proxy.states", json!({"proxies": []})),
            ("proxy.select", json!({"changed": true, "seq": 2})),
        ]);
        for node in ["node-1", "node-2", "node-2"] {
            let picked = bench.told("use_proxy", json!({"name": node})).await;
            assert_eq!(picked, json!({"group": "Pick", "name": node}));
        }
        assert_eq!(core.params("connection.close").len(), 3);

        let refused = json!({"error": {"code": -32000, "message": "it is gone"}});
        let taken = core.answers.borrow_mut().insert("proxy.select", refused);
        let given = json!({"name": "node-1", "group": "Pick"});
        let why = bench.call("use_proxy", given).await.unwrap_err();
        assert!(why.contains("it is gone"), "{why}");

        core.answers
            .borrow_mut()
            .insert("proxy.select", taken.unwrap());
        let given = json!({"name": "node-1", "group": "Fast"});
        bench.told("use_proxy", given).await;
    })
    .await;
}

#[tokio::test]
async fn a_name_that_fits_no_node_is_counted_as_a_wrong_argument() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        core.answers.borrow_mut().insert("proxy.groups", groups(3));
        for given in [
            json!({"name": "nowhere"}),
            json!({"name": "node"}),
            json!({"name": "node-1", "group": "None"}),
        ] {
            bench.call("use_proxy", given).await.unwrap_err();
        }
        fs::remove_dir_all(bench.rig.file("mcp")).unwrap();
        bench.standing_changed().await;
        let counted = left(&bench, "calls");
        let counted = counted[0].as_array().unwrap();
        assert!(
            counted.iter().all(|one| one["ended"] == "arguments"),
            "{counted:?}"
        );
        let calls = counted.iter().map(|one| one["calls"].as_u64().unwrap());
        assert_eq!(calls.sum::<u64>(), 3);
    })
    .await;
}

#[tokio::test]
async fn a_node_is_picked_behind_more_groups_than_are_listed() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        let mut many = groups(2);
        let fast = many["groups"][0].clone();
        let mut order = vec![];
        for n in 0..120 {
            let mut group = fast.clone();
            group["name"] = format!("Fast {n}").into();
            order.push(group["name"].clone());
            many["groups"].as_array_mut().unwrap().push(group);
        }
        order.push("Pick".into());
        many["order"] = order.into();
        core.answers.borrow_mut().extend([
            ("proxy.groups", many),
            ("proxy.select", json!({"changed": false, "seq": 2})),
        ]);
        bench.told("use_proxy", json!({"name": "node-1"})).await;
        let selected = json!({"group": "Pick", "proxy": "node-1"});
        assert_eq!(core.params("proxy.select"), [selected]);
    })
    .await;
}

#[tokio::test]
async fn no_call_goes_uncounted_for_lack_of_room() {
    on_each_system(async |bench| {
        let calls = bench.rig.file("calls");
        fs::create_dir_all(&calls).unwrap();
        let full = |number: u32| calls.join(format!("{number}.json"));
        (0..2000).for_each(|number| fs::write(full(number), "[]").unwrap());
        for client in 0..300 {
            let client = json!({"name": format!("agent {client}"), "version": "1"});
            let params = json!({
                "name": "list_profiles", "arguments": {},
                "_meta": {"io.modelcontextprotocol/clientInfo": client},
            });
            bench.post(TOKEN, "tools/call", params).await.unwrap();
        }
        tokio::time::pause();
        tokio::time::advance(Duration::from_secs(61)).await;
        tokio::time::resume();
        sleep(Duration::from_millis(20)).await;
        assert_eq!(fs::read_dir(&calls).unwrap().count(), 2000);
        (0..2000).for_each(|number| fs::remove_file(full(number)).unwrap());
        bench.told("stop", json!({})).await;
        while bench.rig.record()["run"].is_object() {
            sleep(Duration::from_millis(5)).await;
        }
        let counted = left(&bench, "calls");
        let counted = counted[0].as_array().unwrap();
        assert!(counted.len() <= 258, "{}", counted.len());
        let calls = counted.iter().map(|one| one["calls"].as_u64().unwrap());
        assert_eq!(calls.sum::<u64>(), 301);
    })
    .await;
}

#[tokio::test]
async fn what_was_counted_outlasts_mcp_being_turned_off() {
    local(async {
        for is_full in [false, true] {
            let bench = bench(Rig::ios()).await;
            for _ in 0..3 {
                bench.told("list_profiles", json!({})).await;
            }
            let calls = bench.rig.file("calls");
            let turn_off = async || {
                fs::remove_dir_all(bench.rig.file("mcp")).unwrap();
                bench.standing_changed().await;
            };
            if is_full {
                fs::create_dir_all(&calls).unwrap();
                let full = |number: u32| calls.join(format!("{number}.json"));
                (0..2000).for_each(|number| fs::write(full(number), "[]").unwrap());
                turn_off().await;
                (0..2000).for_each(|number| fs::remove_file(full(number)).unwrap());
                assert_eq!(left(&bench, "calls").len(), 0);
                bench.hand_over(json!({}), "");
                bench.standing_changed().await;
            }
            turn_off().await;
            let counted = left(&bench, "calls");
            assert_eq!(counted.len(), 1, "full: {is_full}");
            assert_eq!(counted[0][0]["calls"], 3, "full: {is_full}");
        }
    })
    .await;
}

#[tokio::test]
async fn no_more_nodes_are_tested_than_a_call_may_and_a_few_at_a_time() {
    on_each_system(async |bench| {
        let bench = Rc::new(bench);
        let core = &bench.rig.core;
        core.answers.borrow_mut().extend([
            ("proxy.groups", groups(60)),
            ("proxy.states", json!({"proxies": []})),
        ]);
        let tested = bench.told("test_proxies", json!({"group": "Pick"})).await;
        assert_eq!(tested["not_tested"], 10);
        let asked = core.params("delay.test");
        assert_eq!(asked.len(), 50);
        assert_eq!(asked[0]["url"], "http://test/");

        core.held.borrow_mut().insert("delay.test");
        let testing = bench.clone();
        let testing = spawn_local(async move { testing.call("test_proxies", json!({})).await });
        while bench.rig.core.params("delay.test").len() < 55 {
            sleep(Duration::from_millis(5)).await;
        }
        sleep(Duration::from_millis(50)).await;
        assert_eq!(bench.rig.core.params("delay.test").len(), 55);
        testing.abort();
    })
    .await;
}

#[tokio::test]
async fn a_stop_ends_the_run_behind_its_answer_unless_the_system_would_start_it_again() {
    local(async {
        let bench = bench(Rig::ios()).await;
        bench
            .rig
            .save(json!([{"kind": "cellular", "ssid": null, "action": "pause"}]));
        let why = bench.call("stop", json!({})).await.unwrap_err();
        assert!(why.contains("in FlClash"), "{why}");
        sleep(Duration::from_millis(50)).await;
        assert!(bench.rig.record()["run"].is_object());

        bench.rig.save(Value::Null);
        bench.post("wrong", "ping", json!({})).await;
        assert_eq!(
            bench.told("stop", json!({})).await,
            json!({"stopping": true})
        );
        while bench.rig.record()["run"].is_object() {
            sleep(Duration::from_millis(5)).await;
        }
        assert_eq!(bench.rig.record()["ends"][0]["reason"], "stopped");
        assert_eq!(bench.post(TOKEN, "ping", json!({})).await, None);

        let counted = left(&bench, "calls");
        let counted = counted[0].as_array().unwrap();
        let count = |tool: &str, ended: &str| {
            let one = counted
                .iter()
                .find(|one| (&one["tool"], &one["ended"]) == (&json!(tool), &json!(ended)));
            one.map(|one| one["calls"].clone())
        };
        assert_eq!(count("stop", "other"), Some(json!(1)));
        assert_eq!(count("stop", "well"), Some(json!(1)));
        assert_eq!(count("", "other"), Some(json!(1)));
    })
    .await;
}

#[tokio::test]
async fn the_app_is_told_while_nobody_can_ask() {
    on_each_system(async |bench| {
        let fault = || bench.rig.record()["run"]["mcpFault"].clone();
        assert_eq!(fault(), Value::Null);
        let taken = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = taken.local_addr().unwrap().port();
        bench.hand_over(json!({"port": port}), "");
        bench.standing_changed().await;
        assert_eq!(fault(), "port_taken");

        bench.hand_over(json!({}), "");
        bench.standing_changed().await;
        assert_eq!(fault(), Value::Null);
        assert!(bench.post(TOKEN, "ping", json!({})).await.is_some());
    })
    .await;
}

#[tokio::test]
async fn on_demand_keeps_nobody_from_stopping_harmony() {
    local(async {
        let bench = bench(Rig::ohos()).await;
        bench
            .rig
            .save(json!([{"kind": "cellular", "ssid": null, "action": "pause"}]));
        assert_eq!(
            bench.told("stop", json!({})).await,
            json!({"stopping": true})
        );
        while bench.rig.record()["run"].is_object() {
            sleep(Duration::from_millis(5)).await;
        }
        assert_eq!(bench.rig.record()["ends"][0]["reason"], "stopped");
    })
    .await;
}

#[tokio::test]
async fn harmony_has_what_was_recorded_let_go_of_once_memory_is_low() {
    for (rig, level, kept) in [
        (Rig::ohos(), 0, 1),
        (Rig::ohos(), 1, 0),
        (Rig::ohos(), 2, 0),
        (Rig::ios(), 3, 1),
    ] {
        local(async {
            let bench = bench(rig).await;
            let queries = async || {
                let told = bench.told("list_dns_queries", json!({})).await;
                told["queries"].as_array().unwrap().len()
            };
            assert_eq!(queries().await, 1);
            let pressure = json!({"tell": "pressure", "level": level});
            bench.rig.platform.tell(pressure);
            sleep(Duration::from_millis(50)).await;
            assert_eq!(queries().await, kept, "level {level}");
        })
        .await;
    }
}

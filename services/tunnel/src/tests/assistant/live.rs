//! What it finds and does by itself for who may not see all of it.

use mcp::tools::PAGE;

use super::*;

const LINKED: &str = "sub https://n.test/?token=hush";
const SHORTENED: &str = "sub https://n.test/…";

/// One that is picked by hand, of whose nodes `more` are not told.
fn work(names: &[&str], more: usize) -> Value {
    let kinds = names.iter().map(|name| json!({"name": name, "type": "ss"}));
    let kinds: Vec<_> = kinds.collect();
    let mut group = json!({
        "name": "Work", "type": "Selector", "now": names[0], "all": names, "testUrl": "",
        "hidden": false, "icon": "", "emptyFallback": "",
    });
    if more > 0 {
        group["more"] = more.into();
    }
    json!({"order": ["Work"], "groups": [group], "nodes": kinds})
}

fn exchange() -> Value {
    json!({
        "id": 7, "start": "2026-01-01T00:00:00Z", "duration": 5, "method": "GET",
        "url": "https://h.test/a?token=hush", "host": "h.test", "path": "/a?token=hush",
        "status": 200, "status-class": "2xx", "kind": "text", "request-size": 0,
        "response-size": 4, "proto": "HTTP/1.1", "ttfb": 1, "request-header": {},
        "response-header": {"Content-Type": ["text/plain"]}, "actions": [],
    })
}

#[tokio::test]
async fn what_is_hidden_is_not_found_by_a_search() {
    for more in [0, 2500] {
        on_each_system(async |bench| {
            let core = &bench.rig.core;
            let payload = "https://r.test/?token=hush";
            let rule = json!({"index": 0, "type": "DOMAIN", "payload": payload, "target": "Work"});
            core.answers.borrow_mut().extend([
                ("rule.list", json!({"rules": [rule], "more": more})),
                ("proxy.groups", work(&[LINKED, "HK-01"], more)),
                ("proxy.states", json!({"proxies": []})),
                ("proxy.select", json!({"changed": false, "seq": 2})),
            ]);
            let tools = [
                ("search_rules", "search"),
                ("list_proxies", "name"),
                ("use_proxy", "name"),
                ("test_proxies", "name"),
            ];
            for (tool, field) in tools {
                let said = async |sought: &str| {
                    let mut given = json!({});
                    given[field] = sought.into();
                    let said = bench.call(tool, given).await;
                    said.map(|texts| texts.concat().replace(sought, ""))
                        .map_err(|why| why.replace(sought, ""))
                };
                let (there, not_there) = (said("hush").await, said("hash").await);
                assert_eq!(there, not_there, "{tool}, more: {more}");
            }
            let sent = core.sent.borrow().concat();
            assert!(!sent.contains("hush") && !sent.contains("hash"), "{sent}");
            assert!(core.params("proxy.select").is_empty());

            let listed = async |given: Value| bench.told("list_proxies", given).await;
            let name = |listed: &Value| listed["groups"][0]["nodes"][0]["name"].clone();
            let found = listed(json!({"name": "n.test"})).await;
            assert_eq!(name(&found), SHORTENED);
            assert_eq!(found["more"] == true, more > 0);
            let found = bench
                .told("search_rules", json!({"search": "r.test"}))
                .await;
            assert_eq!(found["rules"][0]["payload"], "https://r.test/…");
            assert_eq!(
                (&found["total"], found["more"] == true),
                (&json!(1), more > 0)
            );

            bench.hand_over(json!({"trusted": true}), "");
            bench.standing_changed().await;
            assert_eq!(name(&listed(json!({})).await), LINKED);
            let found = bench.told("search_rules", json!({"search": "hush"})).await;
            assert_eq!(found["rules"][0]["payload"], payload);
        })
        .await;
    }
}

#[tokio::test]
async fn of_nodes_not_all_seen_only_a_whole_name_acts() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        let mut names: Vec<_> = (0..1999).map(|number| format!("node-{number}")).collect();
        names.push("HK-01".into());
        let names: Vec<_> = names.iter().map(String::as_str).collect();
        let exit = json!({
            "url": "https://api.country.is", "body": r#"{"ip":"192.0.2.9","country":"HK"}"#,
            "delay": 5, "chains": ["HK-01"], "epoch": 1, "version": 1,
        });
        core.answers.borrow_mut().extend([
            ("proxy.groups", work(&names, 1)),
            ("proxy.states", json!({"proxies": []})),
            ("proxy.select", json!({"changed": false, "seq": 2})),
            ("probe.outboundIp", exit),
        ]);
        let acts = ["proxy.select", "delay.test", "probe.outboundIp"];
        for (node, done) in [("HK", 0), ("HK-01", 1)] {
            for (tool, given) in [
                ("use_proxy", json!({"group": "Work", "name": node})),
                ("test_proxies", json!({"group": "Work", "name": node})),
                (
                    "diagnose",
                    json!({"check": "exit_ip", "group": "Work", "node": node}),
                ),
            ] {
                let said = bench.call(tool, given).await;
                assert_eq!(said.is_ok(), done == 1, "{tool} {node}: {said:?}");
                if let Err(why) = said {
                    assert!(why.contains("Only the first 2,000"), "{tool}: {why}");
                }
            }
            for act in acts {
                assert_eq!(core.params(act).len(), done, "{act} {node}");
            }
        }
        for act in acts {
            assert_eq!(core.params(act)[0]["proxy"], "HK-01", "{act}");
        }
    })
    .await;
}

#[tokio::test]
async fn trust_is_read_from_disk_at_each_call() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        core.answers.borrow_mut().extend([
            (
                "mitm.query",
                json!({
                    "capturing": true, "version": 1, "oldest": 7, "held": 1, "matched": 1,
                    "exchanges": [exchange()],
                }),
            ),
            ("mitm.exchange", json!({"result": exchange()})),
            ("mitm.body", json!({"result": {"data": "dGV4dA=="}})),
        ]);
        let needing_trust = async || {
            let read = json!({"id": 7, "part": "response"});
            let search = json!({"search": "hush"});
            [
                bench.call("read_capture", read).await,
                bench.call("list_captures", search).await,
            ]
        };
        let asked = || {
            (
                core.params("mitm.exchange").len(),
                core.params("mitm.query").len(),
            )
        };
        for refused in needing_trust().await {
            assert!(refused.unwrap_err().starts_with("Editing is off"));
        }
        assert_eq!(asked(), (0, 0));
        let listed = bench
            .call("list_captures", json!({}))
            .await
            .unwrap()
            .concat();
        assert!(
            listed.contains("h.test") && !listed.contains("hush"),
            "{listed}"
        );

        bench.hand_over(json!({"trusted": true}), "");
        bench.standing_changed().await;
        let [read, listed] = needing_trust().await;
        assert_eq!(read.unwrap()[1], "text");
        assert!(listed.unwrap().concat().contains("token=hush"));
        let before = asked();

        bench.hand_over(json!({}), "");
        for refused in needing_trust().await {
            assert!(refused.unwrap_err().starts_with("Editing is off"));
        }
        assert_eq!(asked(), before);
    })
    .await;
}

#[tokio::test]
async fn of_a_captured_body_the_core_is_asked_for_the_page_alone() {
    on_each_system(async |bench| {
        bench.hand_over(json!({"trusted": true}), "");
        bench.standing_changed().await;
        let core = &bench.rig.core;
        let answer = |body: Value| {
            let answers = [
                ("mitm.exchange", json!({"result": exchange()})),
                ("mitm.body", body),
            ];
            core.answers.borrow_mut().extend(answers);
        };
        let read = async || {
            let from = json!({"id": 7, "part": "response", "offset": 10});
            bench.call("read_capture", from).await
        };

        let three = "eHh4";
        let page = three.repeat((PAGE + 4) / 3);
        answer(json!({"result": {"data": page, "size": 3 * PAGE}}));
        let texts = read().await.unwrap();
        let head: Value = serde_json::from_str(&texts[0]).unwrap();
        assert_eq!(
            (&head["size"], &head["next_offset"]),
            (&json!(3 * PAGE), &json!(10 + PAGE))
        );
        assert_eq!(texts[1], "x".repeat(PAGE));
        let asked = json!({"id": 7, "response": true, "offset": 10, "length": PAGE + 4});
        assert_eq!(core.params("mitm.body"), [asked]);

        let kind = json!({"kind": "conflict"});
        answer(json!({"error": {"code": -32000, "message": "memory_short", "data": kind}}));
        let told = read().await.unwrap_err();
        assert!(told.starts_with("FlClash is short of memory"), "{told}");
    })
    .await;
}

#[tokio::test]
async fn closing_connections_tells_those_that_are_not_open() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        core.answers
            .borrow_mut()
            .insert("connection.close", json!({}));
        let open = |more: usize| {
            let rows = [row(5, "one.test"), row(6, "two.test")];
            let mut listed = json!({ "connections": rows });
            if more > 0 {
                listed["more"] = more.into();
            }
            let told = json!({"sub": 0, "snapshot": listed});
            core.answers.borrow_mut().insert("connection.watch", told);
        };
        let close = async |ids: Value| bench.call("close_connections", json!({"ids": ids})).await;
        let told = async |ids: Value| {
            let texts = close(ids).await.unwrap();
            serde_json::from_str::<Value>(&texts[0]).unwrap()
        };

        open(0);
        let one = json!({"asked": 1, "closed": 1, "not_open": []});
        assert_eq!(told(json!([5])).await, one);
        let some = json!({"asked": 2, "closed": 1, "not_open": [9]});
        assert_eq!(told(json!([6, 9])).await, some);
        let asked = core.params("connection.close");
        assert_eq!(asked, [json!({"ids": [5]}), json!({"ids": [6, 9]})]);
        let why = close(json!([1, 9])).await.unwrap_err();
        assert!(why.contains("None of these connections is open"), "{why}");
        assert_eq!(core.params("connection.close").len(), 2);

        open(30);
        let unseen = json!({"asked": 1, "not_open": []});
        assert_eq!(told(json!([1])).await, unseen);
        assert_eq!(core.params("connection.close").len(), 3);
        assert!(close(json!([9])).await.is_err());
        assert_eq!(core.params("connection.close").len(), 3);
    })
    .await;
}

#[tokio::test]
async fn a_blocked_connection_is_told_without_an_error() {
    on_each_system(async |bench| {
        let core = &bench.rig.core;
        let mut blocked = row(3, "ads.test");
        blocked["chains"] = json!(["REJECT"]);
        let ended = json!({
            "opened": [blocked], "closed": [3],
            "ended": [{"id": 3, "reason": "error", "endedAt": 1600, "message": "unexpected end of file"}],
        });
        let told = json!({"sub": 0, "data": [ended]});
        core.events.borrow_mut().insert("connection.watch", told);
        bench.hand_over(json!({"coreLogs": true}), "");
        bench.standing_changed().await;
        let requests = bench.told("list_requests", json!({"search": "ads"})).await;
        let row = &requests["connections"][0];
        assert_eq!(
            (&row["blocked"], &row["closed_at"], &row["error"]),
            (&json!(true), &json!(1600), &Value::Null)
        );
    })
    .await;
}

use std::future::Future;
use std::path::{Path, PathBuf};

use mcp::errand::{receive, send, Done, Errand};
use mcp::Ended;
use tokio::net::UnixStream;

use super::*;

fn rule() -> Value {
    json!({"scope": "profile", "rule": "DOMAIN,a.test,DIRECT", "version": "v1"})
}

async fn on_each_trusting(test: impl AsyncFn(Bench)) {
    on_each_system(async |bench| {
        let refused = bench.call("add_rule", rule()).await;
        assert!(refused.unwrap_err().starts_with("Editing is off"));
        bench.hand_over(json!({"trusted": true}), "");
        bench.standing_changed().await;
        test(bench).await;
    })
    .await;
}

async fn app(bench: &Bench) -> UnixStream {
    let connecting = async {
        loop {
            match UnixStream::connect(bench.rig.file("../m.sock")).await {
                Ok(app) => return app,
                Err(_) => sleep(Duration::from_millis(5)).await,
            }
        }
    };
    soon(connecting).await
}

async fn soon<T>(what: impl Future<Output = T>) -> T {
    let limit = Duration::from_secs(10);
    timeout(limit, what).await.expect("the extension answers")
}

/// Takes one and is told to begin.
async fn begun(app: &mut UnixStream) -> Errand {
    let errand = soon(receive::<Errand>(app)).await.unwrap();
    send(app, &()).await.unwrap();
    soon(receive::<()>(app)).await.unwrap();
    errand
}

async fn end(app: &mut UnixStream, said: &str) {
    let done = Done {
        ended: Ended::Well,
        said: Ok(vec![said.into()]),
    };
    send(app, &done).await.unwrap();
}

#[tokio::test]
async fn the_app_gets_the_token_a_client_was_let_in_with() {
    on_each_trusting(async |bench| {
        let mut app = app(&bench).await;
        let params = json!({"name": "add_rule", "arguments": rule()});
        let body = json!({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": params});
        let body = body.to_string();
        let head = format!(
            "POST /mcp HTTP/1.1\r\nHost: phone\r\nAuthorization: Bearer {TOKEN}\r\n\
             Expect: 100-continue\r\nContent-Length: {}\r\n\r\n",
            body.len()
        );
        let mut client = TcpStream::connect(("127.0.0.1", bench.port)).await.unwrap();
        client.write_all(head.as_bytes()).await.unwrap();
        let mut let_in = [0; "HTTP/1.1 100 Continue\r\n\r\n".len()];
        soon(client.read_exact(&mut let_in)).await.unwrap();

        bench.hand_over(json!({"trusted": true, "token": "another"}), "");
        bench.standing_changed().await;
        let (status, _) = bench.post(TOKEN, "ping", json!({})).await.unwrap();
        assert_eq!(status, 401);
        client.write_all(body.as_bytes()).await.unwrap();
        let errand = begun(&mut app).await;
        assert_eq!((&*errand.token, &*errand.tool), (TOKEN, "add_rule"));
        assert_eq!(Value::Object(errand.given), rule());
        end(&mut app, "as the app says").await;
        let mut answer = String::new();
        soon(client.read_to_string(&mut answer)).await.unwrap();
        assert!(answer.contains("as the app says"), "{answer}");
    })
    .await;
}

#[tokio::test]
async fn an_app_that_is_not_in_front_is_never_told_to_begin() {
    on_each_trusting(async |bench| {
        let why = bench.call("add_rule", rule()).await.unwrap_err();
        assert!(why.starts_with("Nothing was read or changed"), "{why}");

        let mut suspended = app(&bench).await;
        let why = bench.call("add_rule", rule()).await.unwrap_err();
        assert!(why.starts_with("Nothing was read or changed"), "{why}");
        soon(receive::<Errand>(&mut suspended)).await.unwrap();
        let _ = send(&mut suspended, &()).await;
        assert!(soon(receive::<()>(&mut suspended)).await.is_err());

        let mut opened = app(&bench).await;
        let named = json!({"name": "Work"});
        let (read, errand) = tokio::join!(bench.call("read_profile", named), async {
            let errand = begun(&mut opened).await;
            end(&mut opened, "its text").await;
            errand
        });
        assert_eq!(read.unwrap(), ["its text"]);
        assert_eq!(errand.tool, "read_profile");
    })
    .await;
}

#[tokio::test]
async fn one_is_done_at_a_time_and_none_is_sent_again() {
    on_each_trusting(async |bench| {
        let mut left = app(&bench).await;
        let (lost, ()) = tokio::join!(bench.call("add_rule", rule()), async {
            begun(&mut left).await;
            let busy = soon(bench.call("list_modules", json!({}))).await;
            let busy = busy.unwrap_err();
            assert!(busy.starts_with("FlClash is still busy"), "{busy}");
            drop(left);
        });
        let lost = lost.unwrap_err();
        assert!(lost.contains("may have been changed or not"), "{lost}");

        let mut back = app(&bench).await;
        let (_, next) = tokio::join!(bench.call("list_modules", json!({})), async {
            let next = begun(&mut back).await;
            end(&mut back, "[]").await;
            next
        });
        assert_eq!(next.tool, "list_modules");
    })
    .await;
}

fn files(at: &Path) -> Vec<PathBuf> {
    let entries = fs::read_dir(at).unwrap().map(|entry| entry.unwrap().path());
    let all = entries.flat_map(|path| match path.is_dir() {
        true => files(&path),
        false => vec![path],
    });
    let mut all: Vec<_> = all.collect();
    all.sort();
    all
}

#[tokio::test]
async fn what_the_app_does_is_not_done_while_it_is_closed() {
    on_each_trusting(async |bench| {
        let there = || (bench.rig.core.methods(), files(&bench.rig.file("")));
        let before = there();
        let asked = [
            ("set_mode", json!({"mode": "global"})),
            ("switch_capture", json!({"enabled": true})),
            ("list_items", json!({"kind": "script"})),
        ];
        for (tool, given) in &asked {
            let why = bench.call(tool, given.clone()).await.unwrap_err();
            assert!(why.contains("app is not open"), "{tool}: {why}");
        }
        assert_eq!(there(), before);

        let mut opened = app(&bench).await;
        for (tool, given) in &asked {
            let (said, errand) = tokio::join!(bench.call(tool, given.clone()), async {
                let errand = begun(&mut opened).await;
                end(&mut opened, "{}").await;
                errand
            });
            assert_eq!(said.unwrap(), ["{}"]);
            assert_eq!((&*errand.tool, &json!(errand.given)), (*tool, given));
        }
        assert_eq!(there(), before);
    })
    .await;
}

#[tokio::test]
async fn a_switch_nobody_answered_is_unknown_and_not_sent_again() {
    on_each_trusting(async |bench| {
        for (tool, given) in [
            ("use_profile", json!({"name": "Work"})),
            ("update_profiles", json!({})),
        ] {
            let mut left = app(&bench).await;
            let (said, ()) = tokio::join!(bench.call(tool, given), async {
                assert_eq!(begun(&mut left).await.tool, tool);
                drop(left);
            });
            let why = said.unwrap_err();
            assert!(
                why.contains("may have been changed or not"),
                "{tool}: {why}"
            );
            let mut back = app(&bench).await;
            let again = receive::<Errand>(&mut back);
            let again = timeout(Duration::from_millis(200), again).await;
            assert!(again.is_err(), "{tool}");
        }
    })
    .await;
}

#[tokio::test]
async fn nothing_is_answered_while_what_the_user_allows_cannot_be_read() {
    on_each_trusting(async |bench| {
        let mut opened = app(&bench).await;
        let given = bench.rig.file("mcp/mcp.json");
        let damage: [&dyn Fn(); 2] = [&|| fs::write(&given, "{").unwrap(), &|| {
            fs::remove_file(&given).unwrap()
        }];
        for damage in damage {
            damage();
            for (tool, given) in [
                ("read_profile", json!({"name": "Work"})),
                ("list_profiles", json!({})),
            ] {
                let why = soon(bench.call(tool, given)).await.unwrap_err();
                assert_eq!(why, "MCP is off", "{tool}");
            }
        }
        let errand = receive::<Errand>(&mut opened);
        let errand = timeout(Duration::from_millis(200), errand).await;
        assert!(errand.is_err(), "the app is asked nothing");
    })
    .await;
}

#[tokio::test]
async fn a_read_withheld_since_it_was_asked_is_counted_as_not_allowed() {
    on_each_trusting(async |bench| {
        let mut opened = app(&bench).await;
        let named = json!({"name": "Work"});
        let (read, ()) = tokio::join!(bench.call("read_profile", named), async {
            begun(&mut opened).await;
            bench.hand_over(json!({"trusted": false}), "");
            end(&mut opened, "its text").await;
        });
        let why = read.unwrap_err();
        assert!(why.starts_with("The permission has just changed"), "{why}");

        fs::remove_dir_all(bench.rig.file("mcp")).unwrap();
        bench.standing_changed().await;
        let counted = left(&bench, "calls");
        let mut counted = counted.iter().flat_map(|file| file.as_array().unwrap());
        let read = counted.find(|one| one["tool"] == "read_profile").unwrap();
        assert_eq!((&read["ended"], &read["calls"]), (&json!("off"), &json!(1)));
    })
    .await;
}

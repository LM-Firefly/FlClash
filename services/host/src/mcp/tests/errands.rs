use std::future::Future;

use mcp::errand::{receive, send, Done, Errand};
use mcp::Ended;
use tokio::net::{UnixListener, UnixStream};

use super::*;
use crate::engine::tests::handed::{self, bench};
use crate::engine::tests::tunnel::{Door, TOKENS};
use crate::run::status::now;

/// The extension's end, with the app in front of the user.
struct Phone {
    bench: handed::Bench,
    listener: UnixListener,
}

async fn soon<T>(what: impl Future<Output = T>) -> T {
    let limit = Duration::from_secs(10);
    timeout(limit, what).await.expect("the app answers")
}

impl Phone {
    async fn new() -> Self {
        let mut bench = bench(SIMPLE).await;
        let door = Door::open(bench.home.path());
        bench.app.result("run.begin", json!({})).await;
        bench.app.result("run.observed", door.up(TOKENS[0])).await;
        door.answer(TOKENS[0]).await;
        let shared = bench.home.path().join("shared");
        fs::create_dir_all(&shared).unwrap();
        let listener = UnixListener::bind(shared.join("m.sock")).unwrap();
        let mut phone = Self { bench, listener };
        phone.bench.set("/mcp/enable", true).await;
        phone.bench.set("/mcp/allowEditing", true).await;
        phone.show(true).await;
        phone
    }

    async fn show(&mut self, shown: bool) {
        let shown = json!({"shown": shown});
        self.bench.app.result("ui.shown", shown).await;
    }

    async fn app(&self) -> UnixStream {
        soon(self.listener.accept()).await.unwrap().0
    }

    fn errand(&self, tool: &str, given: Json) -> Errand {
        let engine = self.bench.host.engine.get().unwrap();
        let (settings, _) = engine.sources.shown().unwrap();
        Errand {
            token: settings.mcp().text("token").to_owned(),
            tool: tool.into(),
            given: given.as_object().unwrap().clone(),
            save_until: now() + 60_000,
        }
    }

    /// With the version of what is there.
    async fn edit(&self, app: &mut UnixStream) -> Errand {
        let version = self.listed(app).await["version"].take();
        let given = json!({"scope": "profile", "rule": "DOMAIN,a.test,DIRECT", "version": version});
        self.errand("add_rule", given)
    }

    async fn rules(&self, app: &mut UnixStream) -> Json {
        self.listed(app).await["count"].take()
    }

    async fn listed(&self, app: &mut UnixStream) -> Json {
        let list = self.errand("list_added_rules", json!({"scope": "profile"}));
        let listed = done(app, &list).await.said.unwrap();
        serde_json::from_str(&listed[0]).unwrap()
    }
}

async fn done(app: &mut UnixStream, errand: &Errand) -> Done {
    send(app, errand).await.unwrap();
    soon(receive::<()>(app)).await.unwrap();
    send(app, &()).await.unwrap();
    soon(receive::<Done>(app)).await.unwrap()
}

#[tokio::test]
async fn what_the_app_was_not_told_to_begin_is_never_done() {
    let phone = Phone::new().await;
    let mut app = phone.app().await;
    let edit = phone.edit(&mut app).await;
    send(&mut app, &edit).await.unwrap();
    soon(receive::<()>(&mut app)).await.unwrap();
    drop(app);

    let mut app = phone.app().await;
    assert_eq!(phone.rules(&mut app).await, 0);
    let edited = done(&mut app, &edit).await;
    assert_eq!(edited.ended, Ended::Well, "{:?}", edited.said);
    assert_eq!(phone.rules(&mut app).await, 1);
}

#[tokio::test]
async fn the_app_goes_by_its_own_token_and_trust() {
    let mut phone = Phone::new().await;
    let mut app = phone.app().await;
    let old = phone.edit(&mut app).await;
    phone.bench.set("/mcp/token", "").await;
    let refused = done(&mut app, &old).await;
    assert_eq!(refused.ended, Ended::Refused);
    assert!(refused.said.unwrap_err().starts_with("Nothing was read"));
    let nobody = Errand {
        token: String::new(),
        ..phone.edit(&mut app).await
    };
    assert_eq!(done(&mut app, &nobody).await.ended, Ended::Refused);
    let start = phone.errand("start", json!({}));
    assert!(done(&mut app, &start).await.said.is_err());

    let edit = phone.edit(&mut app).await;
    phone.bench.set("/mcp/allowEditing", false).await;
    let refused = done(&mut app, &edit).await;
    assert_eq!(refused.ended, Ended::Off);
    assert_eq!(phone.rules(&mut app).await, 0);
}

#[tokio::test]
async fn nothing_is_saved_once_it_is_too_late() {
    let phone = Phone::new().await;
    let mut app = phone.app().await;
    let late = Errand {
        save_until: now() - 1,
        ..phone.edit(&mut app).await
    };
    let refused = done(&mut app, &late).await;
    assert_eq!(refused.ended, Ended::Late);
    assert!(refused.said.unwrap_err().contains("nothing was saved"));
    assert_eq!(phone.rules(&mut app).await, 0);
}

#[tokio::test]
async fn the_app_is_there_for_as_long_as_it_is_seen() {
    let mut phone = Phone::new().await;
    let mut app = phone.app().await;
    phone.show(false).await;
    assert!(soon(receive::<()>(&mut app)).await.is_err());
    phone.show(true).await;
    let mut app = phone.app().await;
    assert_eq!(phone.rules(&mut app).await, 0);
}

#[tokio::test]
async fn what_the_app_answers_without_trust_shows_no_link_whole() {
    let mut phone = Phone::new().await;
    let link = "https://sub.example.org/s3cr3t?token=s3cr3t";
    let named = json!({"id": 1, "set": {"label": link}});
    phone.bench.app.result("profiles.update", named).await;
    phone.bench.set("/mcp/allowEditing", false).await;
    let mut app = phone.app().await;
    let other = json!({"name": format!("{link}2")});
    for (given, holds) in [(json!({}), "https://sub.example.org"), (other, "")] {
        let read = done(&mut app, &phone.errand("read_profile", given)).await;
        let said = match read.said {
            Ok(texts) => texts.concat(),
            Err(why) => why,
        };
        assert!(said.contains(holds) && !said.contains("s3cr3t"), "{said}");
    }
}

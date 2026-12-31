//! The same service in the background program of a computer.

use mcp::Assistant;

use super::*;
use crate::desktop::tests::{places, Fake};
use crate::engine::tests::host::device;
use crate::mcp::tools::{Tools, TOOLS as OFFERED};
use crate::tests::at;
use crate::tests::host::App;
use crate::{Home, Host, Own, SettingsStore};

struct Computer {
    host: std::sync::Arc<Host>,
    app: App,
    port: u16,
}

async fn computer(home: &Home) -> Computer {
    let store = SettingsStore::from(Own::File(home.data.join("settings.json")));
    let (host, core) = Host::start(home, "1", store, Box::new(|_| ()), None).unwrap();
    host.run_core(device("linux"), core, places(&home.data), Fake::default());
    let app = App::greeted(&host).await;
    let port = free_port();
    let mut computer = Computer { host, app, port };
    computer.set("port", port).await;
    computer
}

impl Computer {
    async fn set(&mut self, name: &str, value: impl Into<Json>) {
        let path = format!("/mcp/{name}");
        let edit = json!({"set": {path: value.into()}});
        self.app.result("settings.edit", edit).await;
    }

    async fn status(&self, token: &str) -> Option<u16> {
        let ping = message("ping", &json!({}));
        let reply = send(self.port, &head(FORMER, token, &[]), &ping).await;
        reply.map(|reply| reply.status)
    }

    fn fault(&self) -> Json {
        let (published, _) = self.host.engine.get().unwrap().topics.watch();
        let mut published: Json = serde_json::from_slice(&published).unwrap();
        published["topics"]["mcp_fault"].take()
    }
}

#[tokio::test]
async fn a_computer_answers_only_when_turned_on_and_only_with_the_token() {
    let home = tempfile::tempdir().unwrap();
    let mut computer = computer(&at(home.path())).await;
    let shown = |computer: &Computer| {
        let engine = computer.host.engine.get().unwrap();
        engine.sources.shown().unwrap().0
    };
    let first = shown(&computer);
    for name in ["enable", "allowLan", "allowTailscale", "allowEditing"] {
        assert_eq!(first.mcp()[name], false, "{name}");
    }
    sleep(Duration::from_millis(100)).await;
    assert_eq!(computer.status("").await, None);

    computer.set("enable", true).await;
    let token = shown(&computer).mcp().text("token").to_owned();
    assert_eq!(token.len(), 32);
    while computer.status(&token).await.is_none() {}
    for (given, status) in [(&*token, 200), ("", 401), ("x", 401)] {
        assert_eq!(computer.status(given).await, Some(status), "{given}");
    }
    assert_eq!(computer.fault(), Json::Null);

    computer.set("enable", false).await;
    sleep(Duration::from_millis(100)).await;
    assert_eq!(computer.status(&token).await, None);
    computer.host.close().await.unwrap();
}

#[cfg(unix)]
#[tokio::test]
async fn where_others_may_read_the_token_a_computer_does_not_answer() {
    let home = tempfile::tempdir().unwrap();
    // Its mode cannot be changed: it leads nowhere, and nothing can be made of it.
    let files = home.path().join("files");
    std::os::unix::fs::symlink(home.path().join("no/where"), &files).unwrap();
    let mut computer = computer(&Home {
        files,
        ..at(home.path())
    })
    .await;
    computer.set("enable", true).await;
    until(|| computer.fault() == "other").await;
    assert_eq!(computer.status("").await, None);
    computer.host.close().await.unwrap();
}

/// An assistant tells the user what it reads here, on a computer as on a phone.
#[test]
fn no_text_for_an_assistant_calls_the_device_a_phone() {
    let tools = OFFERED.iter().map(|(tool, _)| tool.described().to_string());
    for text in tools.chain([Tools::INSTRUCTIONS.to_owned()]) {
        assert!(!text.to_lowercase().contains("phone"), "{text}");
    }
}

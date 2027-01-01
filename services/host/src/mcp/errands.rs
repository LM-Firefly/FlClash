//! Does for the VPN extension of iOS and HarmonyOS what only the app can, by the way in
//! `mcp::errand`. It is there for that while the user sees the app, as the system may suspend one
//! out of sight.

use std::future::pending;
use std::io;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use mcp::errand::{receive, send, Done, Errand, LARGEST, SOCKET};
use mcp::{Ended, Failed};
use query::offered::{tool_on_iphone, Where};
use serde_json::json;
use tokio::net::UnixStream;
use tokio::time::sleep;

use super::is_on;
use super::tools::{Called, Tools, TOOLS};
use crate::engine::control::Engine;
use crate::run::status::Shown;

const AGAIN_AFTER: Duration = Duration::from_secs(1);
const TURNED_AWAY: &str = "Nothing was read or changed: MCP is off in FlClash, or its token is \
    another one now.";
const TOO_LONG: &str = "The answer is too long. Ask for less of it.";

pub(crate) async fn do_errands(engine: Arc<Engine>, shown: Arc<Shown>) {
    let shared = engine.sources.shared.as_deref().and_then(Path::parent);
    let Some(socket) = shared.map(|shared| shared.join(SOCKET)) else {
        return;
    };
    loop {
        is_there(&engine, &shown, true).await;
        if let Ok(extension) = UnixStream::connect(&socket).await {
            if serve(&engine, &shown, extension).await.is_ok() {
                continue;
            }
        }
        sleep(AGAIN_AFTER).await;
    }
}

/// Returns once it is as `wanted`.
async fn is_there(engine: &Engine, shown: &Shown, wanted: bool) {
    let mut app = engine.app.subscribe();
    let mut settings = engine.sources.settings.subscribe();
    let mut core = shown.connected();
    loop {
        let is_seen = app.borrow_and_update().shown;
        let is_asked = is_on(&settings.borrow_and_update());
        let is_up = core.borrow_and_update().is_some();
        if (is_seen && is_asked && is_up) == wanted {
            return;
        }
        tokio::select! {
            Ok(()) = app.changed() => {}
            Ok(()) = settings.changed() => {}
            Ok(()) = core.changed() => {}
            else => pending().await,
        }
    }
}

/// What it has begun it ends before it leaves.
async fn serve(engine: &Arc<Engine>, shown: &Shown, mut extension: UnixStream) -> io::Result<()> {
    loop {
        let errand = tokio::select! {
            biased;
            () = is_there(engine, shown, false) => return Ok(()),
            errand = receive::<Errand>(&mut extension) => errand?,
        };
        send(&mut extension, &()).await?;
        receive::<()>(&mut extension).await?;
        send(&mut extension, &done(engine, errand).await).await?;
    }
}

async fn done(engine: &Arc<Engine>, errand: Errand) -> Done {
    let tools = Tools::until(engine.clone(), errand.save_until);
    let (mut ended, mut said) = match tools.errand(errand).await {
        Ok(texts) => (Ended::Well, Ok(texts)),
        Err(Failed(ended, why)) => (ended, Err(why)),
    };
    if json!(said).to_string().len() > LARGEST {
        (ended, said) = (Ended::Other, Err(TOO_LONG.into()));
    }
    Done { ended, said }
}

impl Tools {
    /// The extension judged the client too, by settings that may have changed since.
    async fn errand(&self, errand: Errand) -> Called {
        let settings = self.settings().ok_or("FlClash is closing")?;
        let mcp = settings.mcp();
        let is_known = !errand.token.is_empty() && mcp.text("token") == errand.token;
        if !settings.mcp_is_on() || !is_known {
            return Err(Failed(Ended::Refused, TURNED_AWAY.into()));
        }
        let is_done_here = |tool| matches!(tool_on_iphone(tool), Where::App | Where::Either);
        let mut stored = TOOLS.iter().filter(|(tool, _)| is_done_here(tool.name));
        let entry = stored.find(|(tool, _)| tool.name == errand.tool);
        let entry = entry.ok_or("FlClash cannot do this here")?;
        self.done(entry, &errand.given.into()).await
    }
}

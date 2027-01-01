//! What only the app can do, asked of it while the user has it open.

use std::fs;
use std::mem::replace;
use std::time::Duration;

use mcp::errand::{receive, send, Done, Errand};
use mcp::tools::{Effect, Tool};
use mcp::{Ended, Failed};
use serde_json::{Map, Value};
use tokio::net::{UnixListener, UnixStream};
use tokio::time::{sleep, timeout};

use super::{Called, Held, ANSWERS_WITHIN, RETRY_AFTER, SHORT};
use crate::run::now;

/// An app the system has suspended keeps its connection and says nothing.
const TAKEN_WITHIN: Duration = Duration::from_secs(2);
const SAVED_WITHIN: Duration = Duration::from_secs(25);

pub(super) const CLOSED: &str =
    "Nothing was read or changed, as the FlClash app is not open. Ask the \
    user to open it, then try again.";
const BUSY: &str = "FlClash is still busy with another request, and nothing was changed by this \
    one. Try again in a while.";
const UNREAD: &str = "FlClash took too long or was left. Try again while it is open.";
const UNKNOWN: &str = "FlClash took too long or was left, so this may have been changed or not. \
    Read what is there now before you decide whether to try again.";

/// The last app that came is the one to ask.
pub(super) async fn admit(held: &Held) {
    let mut is_told = false;
    let listener = loop {
        let _ = fs::remove_file(&held.socket);
        match UnixListener::bind(&held.socket) {
            Ok(listener) => break listener,
            Err(_) if replace(&mut is_told, true) => {}
            Err(error) => held.asks.log(&format!("MCP cannot reach the app: {error}")),
        }
        sleep(RETRY_AFTER).await;
    };
    loop {
        match listener.accept().await {
            Ok((app, _)) => *held.app.lock().await = Some(app),
            Err(_) => sleep(RETRY_AFTER).await,
        }
    }
}

async fn taken(app: Option<UnixStream>, errand: &Errand) -> Option<UnixStream> {
    let mut app = app?;
    let taking = async {
        send(&mut app, errand).await?;
        receive::<()>(&mut app).await
    };
    let is_taken = matches!(timeout(TAKEN_WITHIN, taking).await, Ok(Ok(())));
    is_taken.then_some(app)
}

impl Held {
    /// None where no app took it. Never sent twice.
    pub(super) async fn errand(
        &self,
        tool: &Tool,
        given: Map<String, Value>,
        token: String,
    ) -> Called<Option<Vec<String>>> {
        if self.is_short() {
            return Err(SHORT.into());
        }
        let Ok(mut app) = self.app.try_lock() else {
            return Err(BUSY.into());
        };
        let errand = Errand {
            token,
            tool: tool.name.to_owned(),
            given,
            save_until: now() + SAVED_WITHIN.as_millis() as u64,
        };
        let Some(mut asked) = taken(app.take(), &errand).await else {
            return Ok(None);
        };
        drop(errand);
        let doing = async {
            send(&mut asked, &()).await?;
            receive::<Done>(&mut asked).await
        };
        match timeout(ANSWERS_WITHIN, doing).await {
            Ok(Ok(Done { ended, said })) => {
                *app = Some(asked);
                said.map(Some).map_err(|why| Failed(ended, why))
            }
            _ if matches!(tool.effect, Effect::Reads) => Err(Failed(Ended::Late, UNREAD.into())),
            _ => Err(Failed(Ended::Late, UNKNOWN.into())),
        }
    }
}

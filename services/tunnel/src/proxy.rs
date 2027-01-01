//! The system's proxy settings name the Core's port, which the app or a
//! dashboard can move.

use std::rc::Rc;

use serde::Deserialize;
use serde_json::json;
use serde_json::value::RawValue;

use crate::error::Result;
use crate::platform::{Ask, Asks};
use crate::session::{Events, Session};

#[derive(Deserialize)]
struct Event {
    change: Option<Change>,
}

#[derive(Deserialize)]
struct Change {
    #[serde(rename = "type")]
    kind: String,
}

pub(crate) async fn follow(
    session: Rc<Session>,
    asks: Rc<Asks>,
    network: Box<RawValue>,
    mut port: u32,
) {
    loop {
        let params = json!({ "state": true });
        let mut events = match session.watch("events.watch", params).await {
            Ok(events) => events,
            Err(error) => return asks.log(&format!("Watching the port: {}", error.message)),
        };
        loop {
            if let Err(error) = move_to(&session, &asks, &network, &mut port).await {
                asks.log(&format!("Following the port: {}", error.message));
            }
            if !changed(&mut events).await {
                break;
            }
        }
    }
}

async fn move_to(session: &Session, asks: &Asks, network: &RawValue, port: &mut u32) -> Result<()> {
    let moved = session.general().await?.mixed_port;
    if moved != *port {
        let reproxy = Ask::Reproxy {
            network,
            port: moved,
        };
        asks.ask(reproxy).await?;
        *port = moved;
    }
    Ok(())
}

/// False when the stream ended.
async fn changed(events: &mut Events) -> bool {
    while let Some(event) = events.recv().await {
        let event = serde_json::from_str::<Event>(event.get()).ok();
        let change = event.and_then(|event| event.change);
        if change.is_some_and(|change| change.kind != "selected") {
            return true;
        }
    }
    false
}

//! Streams of what happens, of which a client hears nothing from before it listened.

use std::future::pending;
use std::sync::Arc;
use std::time::Duration;

use concord_message::Encoded;
use concord_proto::ApiError;
use futures_util::stream::{self, BoxStream, StreamExt};
use serde::Serialize;
use tokio::sync::mpsc::{unbounded_channel, UnboundedSender};
use tokio::sync::watch;

use super::app::REQUESTS;
use super::control::Engine;
use super::delays::CHANGES;
use crate::api::Stream;

const DELAYS: &str = CHANGES.name;
/// Open for as long as the user records a hotkey, which none may act on.
const RECORDING: &str = "hotkeys.recording";
pub(crate) const ASKED: &str = REQUESTS.name;
const RECORDS: &str = "records.watch";
pub(crate) const STREAMS: [&str; 4] = [DELAYS, RECORDING, ASKED, RECORDS];

/// For a stream of the Core's.
pub(super) const REOPEN_AFTER: Duration = Duration::from_millis(500);

pub(crate) type Opened = (Option<Vec<u8>>, BoxStream<'static, Encoded>);

#[derive(Default)]
pub(crate) struct Feed(Vec<UnboundedSender<Vec<u8>>>);

impl Feed {
    pub fn tell<S: Serialize, E: Serialize>(&mut self, stream: &Stream<S, E>, event: &E) {
        let event = stream.event(event);
        self.0.retain(|client| client.send(event.clone()).is_ok());
    }

    pub fn open(&mut self) -> BoxStream<'static, Encoded> {
        let (client, events) = unbounded_channel();
        self.0.push(client);
        let events = stream::unfold(events, |mut events| async {
            let data = events.recv().await?;
            Some((Encoded::Event { data, dropped: 0 }, events))
        });
        events.boxed()
    }
}

struct Recording(Arc<watch::Sender<usize>>);

impl Drop for Recording {
    fn drop(&mut self) {
        self.0.send_modify(|open| *open -= 1);
    }
}

impl Engine {
    pub fn open(self: &Arc<Self>, stream: &str) -> Result<Opened, ApiError> {
        Ok(match stream {
            DELAYS => {
                let (snapshot, changes) = self.delays.watch()?;
                (Some(snapshot), changes)
            }
            RECORDING => {
                self.recordings.send_modify(|open| *open += 1);
                let recording = Recording(self.recordings.clone());
                let until_dropped = stream::once(async move {
                    let _recording = recording;
                    pending().await
                });
                (None, until_dropped.boxed())
            }
            ASKED => (None, self.listen()),
            RECORDS => {
                let (snapshot, changes) = self.records().watch()?;
                (Some(snapshot), changes)
            }
            _ => return Err(ApiError::unsupported_method(stream)),
        })
    }
}

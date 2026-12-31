//! The app says that it takes an errand and begins only once told to: one given up on is never done.

use std::io;

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value as Json};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::Ended;

pub const SOCKET: &str = "m.sock";
pub const LARGEST: usize = 256 * 1024;

#[derive(Serialize, Deserialize)]
pub struct Errand {
    pub token: String,
    pub tool: String,
    pub given: Map<String, Json>,
    /// Unix milliseconds, as a timer stands still while the phone sleeps.
    pub save_until: u64,
}

#[derive(Serialize, Deserialize)]
pub struct Done {
    pub ended: Ended,
    pub said: Result<Vec<String>, String>,
}

pub async fn send(to: &mut (impl AsyncWrite + Unpin), message: &impl Serialize) -> io::Result<()> {
    let message = serde_json::to_vec(message)?;
    to.write_u32(message.len() as u32).await?;
    to.write_all(&message).await
}

pub async fn receive<T: DeserializeOwned>(from: &mut (impl AsyncRead + Unpin)) -> io::Result<T> {
    let length = from.read_u32().await? as usize;
    if length > LARGEST + 4096 {
        return Err(io::ErrorKind::InvalidData.into());
    }
    let mut message = vec![0; length];
    from.read_exact(&mut message).await?;
    Ok(serde_json::from_slice(&message)?)
}

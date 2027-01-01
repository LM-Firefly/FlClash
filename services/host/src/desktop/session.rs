use std::io;
use std::sync::Arc;

use concord_ipc::{respond, AuthError, FramedChannel, Token};
use futures_util::stream::{FuturesUnordered, StreamExt};
use rand::RngExt;

use super::platform::Platform;

pub(crate) fn token() -> String {
    format!("{:032x}", rand::rng().random::<u128>())
}

pub(super) struct Peer<P: Platform> {
    pub channel: FramedChannel<P::Stream>,
    pub pid: Option<u32>,
}

/// The first peer to prove it holds `token`. Any other is dropped, and a slow
/// one does not hold up the next.
pub(super) async fn accept<P: Platform>(
    platform: Arc<P>,
    mut listener: P::Listener,
    token: Token,
) -> io::Result<Peer<P>> {
    let mut proving = FuturesUnordered::new();
    loop {
        tokio::select! {
            peer = P::accept(&mut listener) => {
                let (stream, pid) = peer?;
                proving.push(prove::<P>(stream, pid, &token));
            }
            Some(proved) = proving.next() => match proved {
                Ok(peer) => return Ok(peer),
                Err(error) => platform.log(&format!("a peer is not the Core: {error}")),
            },
        }
    }
}

async fn prove<P: Platform>(
    mut stream: P::Stream,
    pid: Option<u32>,
    token: &Token,
) -> Result<Peer<P>, AuthError> {
    respond(&mut stream, token).await?;
    let channel = FramedChannel::host(stream);
    Ok(Peer { channel, pid })
}

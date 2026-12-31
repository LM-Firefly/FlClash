//! Keeps hold of a Core that listens in a VPN extension, which comes and goes
//! without the app.

use std::io;
use std::time::Duration;

use concord_ipc::{dial, initiate, FramedChannel, Token};
use tokio::sync::watch;
use tokio::time::{sleep, timeout, Instant};

use super::control::Endpoint;
use crate::relay::{greet, CorePort};

const FIRST_REDIAL: Duration = Duration::from_millis(100);
const SLOWEST_REDIAL: Duration = Duration::from_secs(5);
const GREET_WITHIN: Duration = Duration::from_secs(10);

/// Anything sent has it dial at once where it is not connected. Only another
/// endpoint, or none, ends a connection.
pub(crate) async fn dial_each(
    mut endpoint: watch::Receiver<Option<Endpoint>>,
    mut port: CorePort,
    hello: String,
    log: impl Fn(&str) + Send,
) {
    let mut wait = FIRST_REDIAL;
    loop {
        let Some(at) = endpoint.borrow_and_update().clone() else {
            wait = FIRST_REDIAL;
            if endpoint.changed().await.is_err() {
                return;
            }
            continue;
        };
        let started = Instant::now();
        let left = async {
            let left = endpoint.wait_for(|now| now.as_ref() != Some(&at));
            left.await.is_ok()
        };
        let ended = tokio::select! {
            ended = serve(&at, &mut port, &hello) => ended,
            open = left => {
                if !open {
                    return;
                }
                wait = FIRST_REDIAL;
                continue;
            }
        };
        match ended {
            Ok(()) => log("the tunnel's Core ended the connection"),
            Err(error) => log(&format!("the tunnel's Core: {error}")),
        }
        if started.elapsed() > SLOWEST_REDIAL {
            wait = FIRST_REDIAL;
        }
        tokio::select! {
            () = sleep(wait) => wait = (wait * 2).min(SLOWEST_REDIAL),
            sent = endpoint.changed() => {
                if sent.is_err() {
                    return;
                }
                wait = FIRST_REDIAL;
            }
        }
    }
}

async fn serve(at: &Endpoint, port: &mut CorePort, hello: &str) -> io::Result<()> {
    let token = Token::parse(&at.token).map_err(io::Error::other)?;
    let mut socket = dial(&at.address).await?;
    let proven = initiate(&mut socket, &token).await;
    proven.map_err(io::Error::other)?;
    let greeted = greet(FramedChannel::host(socket), hello);
    let greeted = timeout(GREET_WITHIN, greeted).await??;
    port.attach(greeted).await
}

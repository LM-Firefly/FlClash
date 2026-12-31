use std::future::poll_fn;
use std::io;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::task::Poll;
use std::time::Duration;

use serde::Serialize;
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::Notify;
use tokio::task::JoinSet;
use tokio::time::sleep;

const RETRY_AFTER: Duration = Duration::from_secs(5);
const REST: Duration = Duration::from_millis(200);

#[derive(Clone, Copy, Serialize)]
#[cfg_attr(
    feature = "schema",
    derive(schemars::JsonSchema),
    schemars(rename = "McpFault")
)]
#[serde(rename_all = "snake_case")]
pub enum Fault {
    PortTaken,
    Other,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct At {
    pub port: u16,
    /// Whether other devices may connect too.
    pub allow_lan: bool,
    /// Whether the Core connects for tailnet peers, to `[::1]` for those that came by IPv6.
    pub allow_tailscale: bool,
}

/// For other devices of both families, or of IPv4 alone where the system has no IPv6.
async fn bind(at: At) -> io::Result<Vec<TcpListener>> {
    let port = at.port;
    // Darwin and Windows would let another app keep this address beside our wildcard, and answer
    // there.
    let mut bound = vec![TcpListener::bind((Ipv4Addr::LOCALHOST, port)).await?];
    if at.allow_tailscale {
        bound.extend(TcpListener::bind((Ipv6Addr::LOCALHOST, port)).await);
    }
    if at.allow_lan {
        // The IPv6 one takes no IPv4 there, and what the user hears of is IPv4.
        if cfg!(windows) {
            bound.push(TcpListener::bind((Ipv4Addr::UNSPECIFIED, port)).await?);
            bound.extend(TcpListener::bind((Ipv6Addr::UNSPECIFIED, port)).await);
            return Ok(bound);
        }
        // Elsewhere not even its holder may listen on the wildcard too.
        if !cfg!(target_vendor = "apple") {
            bound.clear();
        }
        let all = match TcpListener::bind((Ipv6Addr::UNSPECIFIED, port)).await {
            Err(error) if error.kind() != io::ErrorKind::AddrInUse => {
                TcpListener::bind((Ipv4Addr::UNSPECIFIED, port)).await
            }
            all => all,
        };
        bound.push(all?);
    }
    Ok(bound)
}

async fn accept(listeners: &[TcpListener]) -> io::Result<(TcpStream, SocketAddr)> {
    poll_fn(|context| {
        let mut polled = listeners.iter().map(|one| one.poll_accept(context));
        polled.find(Poll::is_ready).unwrap_or(Poll::Pending)
    })
    .await
}

/// Dropped, it ends every connection too. `take` starts the work of one, as only the caller knows
/// whether that may move between threads.
pub async fn listen(
    at: At,
    most: usize,
    again: &Notify,
    show: impl Fn(Option<Fault>),
    log: impl Fn(&str),
    take: impl Fn(&mut JoinSet<()>, TcpStream, IpAddr),
) {
    let mut open = JoinSet::new();
    loop {
        let listeners = bound(at, &show, &log).await;
        let serving = async {
            loop {
                while open.try_join_next().is_some() {}
                if open.len() == most {
                    open.join_next().await;
                }
                match accept(&listeners).await {
                    Ok((stream, from)) => take(&mut open, stream, from.ip().to_canonical()),
                    Err(_) => sleep(REST).await,
                }
            }
        };
        tokio::select! {
            () = again.notified() => {}
            () = serving => {}
        }
    }
}

async fn bound(at: At, show: &impl Fn(Option<Fault>), log: &impl Fn(&str)) -> Vec<TcpListener> {
    let mut told = String::new();
    loop {
        match bind(at).await {
            Ok(listeners) => {
                show(None);
                return listeners;
            }
            Err(error) => {
                show(Some(match error.kind() {
                    io::ErrorKind::AddrInUse => Fault::PortTaken,
                    _ => Fault::Other,
                }));
                let error = format!("MCP cannot listen on port {}: {error}", at.port);
                if told != error {
                    log(&error);
                }
                told = error;
                sleep(RETRY_AFTER).await;
            }
        }
    }
}

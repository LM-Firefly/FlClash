use std::io;
use std::net::{IpAddr, SocketAddr};
use std::time::Duration;

use concord_common::basic;
use concord_proto::ApiError;
use futures_util::stream::{FuturesUnordered, StreamExt};
use http_body_util::Empty;
use hyper::body::Bytes;
use hyper::client::conn::http1;
use hyper::header::{HOST, PROXY_AUTHORIZATION};
use hyper::{Request, StatusCode};
use hyper_util::rt::TokioIo;
use rustls::pki_types::ServerName;
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::net::{lookup_host, TcpStream};
use tokio::task::JoinSet;
use tokio::time::sleep;
use tokio_rustls::TlsConnector;
use url::{Host, Url};

use super::tls::{self, Tls};
use super::{failed, unanswered, Answer, Proxy};

/// RFC 8305's delay before the next address is tried beside the last.
const STAGGER: Duration = Duration::from_millis(250);

pub(super) trait Stream: AsyncRead + AsyncWrite + Send + Unpin {}

impl<S: AsyncRead + AsyncWrite + Send + Unpin> Stream for S {}

/// To the URL's host, or to the proxy for a request it is to forward.
pub(super) async fn open(
    url: &Url,
    proxy: Option<&Proxy>,
    tls: &Tls,
    checks_certificates: bool,
    connections: &mut JoinSet<()>,
) -> Answer<Box<dyn Stream>> {
    let (Some(host), Some(port)) = (url.host(), url.port_or_known_default()) else {
        return Err(failed("request_error", "a URL without a host"));
    };
    let is_secure = url.scheme() == "https";
    let stream: Box<dyn Stream> = match proxy {
        Some(proxy) if is_secure => {
            Box::new(tunnel(proxy, &format!("{host}:{port}"), connections).await?)
        }
        Some(proxy) => Box::new(reach(proxy).await?),
        None => Box::new(direct(&host, port).await?),
    };
    if !is_secure {
        return Ok(stream);
    }
    let name = match host {
        Host::Domain(name) => ServerName::try_from(name.to_owned())
            .map_err(|error| failed("request_tls", format!("{name}: {error}")))?,
        Host::Ipv4(ip) => ServerName::from(IpAddr::from(ip)),
        Host::Ipv6(ip) => ServerName::from(IpAddr::from(ip)),
    };
    let config = tls.config(checks_certificates)?;
    let stream = TlsConnector::from(config).connect(name, stream).await;
    let stream = stream.map_err(|error| {
        let inner = error.get_ref().and_then(|inner| inner.downcast_ref());
        let reason = inner.map_or("request_connection", tls::reason);
        failed(reason, format!("{host}: {error}"))
    })?;
    Ok(Box::new(stream))
}

async fn reach(proxy: &Proxy) -> Answer<TcpStream> {
    let stream = connected(TcpStream::connect(proxy.address).await);
    stream.map_err(|error| failed("request_connection", format!("the Core's port: {error}")))
}

async fn tunnel(
    proxy: &Proxy,
    authority: &str,
    connections: &mut JoinSet<()>,
) -> Answer<impl Stream> {
    let stream = TokioIo::new(reach(proxy).await?);
    let (mut sender, connection) = http1::handshake(stream).await.map_err(unanswered)?;
    connections.spawn(async { drop(connection.with_upgrades().await) });
    let request = Request::connect(authority)
        .header(HOST, authority)
        .header(PROXY_AUTHORIZATION, basic::encode(&proxy.credential))
        .body(Empty::<Bytes>::new())
        .map_err(|error| failed("request_error", error))?;
    let answer = sender.send_request(request).await.map_err(unanswered)?;
    if !answer.status().is_success() {
        return Err(refused(answer.status(), authority));
    }
    let stream = hyper::upgrade::on(answer).await.map_err(unanswered)?;
    Ok(TokioIo::new(stream))
}

pub(super) fn refused(status: StatusCode, host: &str) -> ApiError {
    let reason = format!("the Core answered {status} for {host}");
    failed("request_connection", reason)
}

async fn direct(host: &Host<&str>, port: u16) -> Answer<TcpStream> {
    let addresses = match host {
        Host::Domain(name) => {
            let found = lookup_host((*name, port)).await;
            let found = found.map_err(|error| failed("request_dns", format!("{name}: {error}")))?;
            found.collect()
        }
        Host::Ipv4(ip) => vec![SocketAddr::from((*ip, port))],
        Host::Ipv6(ip) => vec![SocketAddr::from((*ip, port))],
    };
    if addresses.is_empty() {
        return Err(failed("request_dns", format!("{host} has no address")));
    }
    let stream = connected(race(addresses).await);
    stream.map_err(|error| failed("request_connection", format!("{host}: {error}")))
}

fn connected(stream: io::Result<TcpStream>) -> io::Result<TcpStream> {
    let stream = stream?;
    stream.set_nodelay(true)?;
    Ok(stream)
}

async fn race(mut addresses: Vec<SocketAddr>) -> io::Result<TcpStream> {
    let mut of_family = [0; 2];
    addresses.sort_by_cached_key(|address| {
        let rank = &mut of_family[usize::from(address.is_ipv4())];
        *rank += 1;
        *rank
    });
    let mut waiting = addresses.into_iter();
    let mut attempts = FuturesUnordered::new();
    let mut failure = io::Error::from(io::ErrorKind::AddrNotAvailable);
    loop {
        attempts.extend(waiting.next().map(TcpStream::connect));
        if attempts.is_empty() {
            return Err(failure);
        }
        tokio::select! {
            Some(done) = attempts.next() => match done {
                Ok(stream) => return Ok(stream),
                Err(error) => failure = error,
            },
            () = sleep(STAGGER), if waiting.len() > 0 => {}
        }
    }
}

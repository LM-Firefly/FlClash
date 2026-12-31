use std::convert::Infallible;
use std::net::IpAddr;
use std::time::Duration;

use http_body_util::{BodyExt, Full, LengthLimitError, Limited};
use hyper::body::{Bytes, Incoming};
use hyper::header::{ALLOW, AUTHORIZATION, CACHE_CONTROL, CONTENT_TYPE, ORIGIN, WWW_AUTHENTICATE};
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Method, Request, Response, StatusCode};
use hyper_util::rt::{TokioIo, TokioTimer};
use sha2::{Digest, Sha256};
use tokio::net::TcpStream;
use tokio::time::timeout;

use super::protocol::{self, Reply};
use crate::{Assistant, Client};

const PATH: &str = "/mcp";
const READ_WITHIN: Duration = Duration::from_secs(10);

pub async fn converse(stream: TcpStream, ip: IpAddr, tools: impl Assistant) {
    let service = service_fn(|request| {
        let tools = tools.clone();
        // Before the first wait, as hyper drops the rest once the client has gone.
        let admitted = admit(&request, ip, &tools);
        async move {
            Ok::<_, Infallible>(match admitted {
                Err(refused) => *refused,
                Ok(client) => answer(request, client, &tools).await,
            })
        }
    });
    let mut http = http1::Builder::new();
    http.timer(TokioTimer::new())
        .header_read_timeout(READ_WITHIN)
        .keep_alive(false);
    // A client that goes in the middle has nobody to tell.
    let _ = http.serve_connection(TokioIo::new(stream), service).await;
    // Not in the request, the only one without keep-alive, as that ends once its client goes.
    tools.ended().await;
}

fn plain(status: StatusCode) -> Response<Full<Bytes>> {
    let mut response = Response::new(Full::default());
    *response.status_mut() = status;
    response
}

/// By their digests, so that the time it takes tells nothing of the token.
fn is_allowed(request: &Request<Incoming>, token: &str) -> bool {
    let given = request.headers().get(AUTHORIZATION);
    let given = given.and_then(|value| value.to_str().ok()?.split_once(' '));
    let given = given.filter(|(scheme, _)| scheme.eq_ignore_ascii_case("bearer"));
    given.is_some_and(|(_, given)| {
        !token.is_empty() && Sha256::digest(given.trim()) == Sha256::digest(token)
    })
}

fn admit(
    request: &Request<Incoming>,
    ip: IpAddr,
    tools: &impl Assistant,
) -> Result<Client, Box<Response<Full<Bytes>>>> {
    // Only a browser says where a request comes from, and no page is to reach this.
    if request.headers().contains_key(ORIGIN) {
        return Err(plain(StatusCode::FORBIDDEN).into());
    }
    if request.uri().path() != PATH {
        return Err(plain(StatusCode::NOT_FOUND).into());
    }
    let token = tools.token();
    if !is_allowed(request, &token) {
        tools.turned_away(ip);
        let mut refused = plain(StatusCode::UNAUTHORIZED);
        let scheme = "Bearer".parse().expect("a header");
        refused.headers_mut().insert(WWW_AUTHENTICATE, scheme);
        return Err(refused.into());
    }
    if request.method() != Method::POST {
        let mut refused = plain(StatusCode::METHOD_NOT_ALLOWED);
        let allowed = "POST".parse().expect("a header");
        refused.headers_mut().insert(ALLOW, allowed);
        return Err(refused.into());
    }
    let name = String::new();
    Ok(Client { name, ip, token })
}

async fn answer<T: Assistant>(
    request: Request<Incoming>,
    client: Client,
    tools: &T,
) -> Response<Full<Bytes>> {
    let (head, body) = request.into_parts();
    let body = match timeout(READ_WITHIN, Limited::new(body, T::LARGEST_BODY).collect()).await {
        Ok(Ok(body)) => body.to_bytes(),
        Ok(Err(error)) if error.is::<LengthLimitError>() => {
            return plain(StatusCode::PAYLOAD_TOO_LARGE)
        }
        Ok(Err(_)) => return plain(StatusCode::BAD_REQUEST),
        Err(_) => return plain(StatusCode::REQUEST_TIMEOUT),
    };
    let reply = protocol::answer(&head.headers, &body, client, tools).await;
    let Reply {
        status,
        body,
        session,
    } = reply;
    let mut response = plain(status);
    if let Some(session) = session {
        let session = session.parse().expect("a header");
        response.headers_mut().insert(protocol::SESSION, session);
    }
    if let Some(body) = body {
        *response.body_mut() = Full::from(body.to_string());
        let headers = response.headers_mut();
        headers.insert(CONTENT_TYPE, "application/json".parse().expect("a header"));
        headers.insert(CACHE_CONTROL, "no-store".parse().expect("a header"));
    }
    response
}

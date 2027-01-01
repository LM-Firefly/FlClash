//! The app's own requests: through the Core's port while it routes this
//! device's traffic, and direct otherwise.

mod connect;
mod login;
#[cfg(test)]
mod tests;
mod tls;
mod upload;

use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use concord_common::basic;
use concord_common::redirect::{
    is_redirect_status, strip_cross_origin, RedirectOrigin, MAX_REDIRECTS,
};
use concord_proto::{ApiError, ErrorData};
use flate2::write::MultiGzDecoder;
use http_body_util::BodyExt;
use hyper::body::{Body, Incoming};
use hyper::client::conn::http1;
use hyper::header::{
    HeaderMap, HeaderName, HeaderValue, CONTENT_ENCODING, HOST, LOCATION, PROXY_AUTHORIZATION,
};
use hyper::{Method, Response, StatusCode};
use hyper_util::rt::TokioIo;
use percent_encoding::percent_decode_str;
use serde::Serialize;
use tokio::runtime::{Builder, Runtime};
use tokio::sync::watch;
use tokio::task::JoinSet;
use tokio::time::{sleep, timeout};
use url::{Position, Url};

use crate::Error;
pub(crate) use login::Login;
use tls::Tls;
use upload::Upload;

pub(crate) const BROWSER: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

type Answer<T> = Result<T, ApiError>;

#[derive(Clone)]
pub(crate) struct Proxy {
    pub address: SocketAddr,
    /// `user:password`, which the Core knows the app by.
    pub credential: String,
}

/// What a request goes by from its start to its end.
pub(crate) struct Terms {
    /// None goes direct. An error is for a Core that is to take the request and
    /// cannot: it never goes direct instead.
    pub proxy: Answer<Option<Proxy>>,
    pub user_agent: String,
    pub checks_certificates: bool,
}

pub(crate) trait Site: Send + Sync {
    fn terms(&self) -> Answer<Terms>;
    fn log(&self, line: &str);
}

pub(crate) struct Request {
    pub method: Method,
    pub url: String,
    /// They replace the defaults of the same name.
    pub headers: Vec<(String, String)>,
    /// Only for the URL's own origin.
    pub login: Option<Arc<Login>>,
    /// The file that is sent.
    pub body: Option<PathBuf>,
    pub timeout: Timeout,
    /// Told what has moved of the body sent, then of the one received.
    pub moved: watch::Sender<Moved>,
    pub goes_direct: bool,
    /// Otherwise a redirect is the answer.
    pub follows: bool,
    /// Checks certificates whatever the user set, and never goes on in the clear.
    pub strict: bool,
}

impl Request {
    pub fn new(method: Method, url: impl Into<String>, timeout: Timeout) -> Self {
        Request {
            method,
            url: url.into(),
            headers: vec![],
            login: None,
            body: None,
            timeout,
            moved: watch::Sender::default(),
            goes_direct: false,
            follows: true,
            strict: false,
        }
    }

    /// As a browser would ask, of nobody but who the certificate names.
    pub fn strict(method: Method, url: String, timeout: Timeout) -> Self {
        Request {
            headers: vec![("User-Agent".to_owned(), BROWSER.to_owned())],
            strict: true,
            ..Request::new(method, url, timeout)
        }
    }
}

#[derive(Clone, Copy)]
pub(crate) enum Timeout {
    Whole(Duration),
    /// To connect, and then without anything moving.
    Idle {
        connect: Duration,
        idle: Duration,
    },
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "TransferProgress")
)]
pub(crate) struct Moved {
    pub done: u64,
    pub total: Option<u64>,
}

#[derive(Debug)]
pub(crate) struct Reply {
    pub status: StatusCode,
    pub headers: HeaderMap,
    /// Only of what was to be read, and not left in a file.
    pub body: Vec<u8>,
}

impl Reply {
    pub fn refused(&self) -> ApiError {
        refused("request_bad_response", self.status, self.status.as_str())
    }
}

pub(crate) fn refused(reason: &str, answered: StatusCode, message: impl Into<String>) -> ApiError {
    let mut error = ApiError::rejected_because(reason, message);
    if let ErrorData::Rejected { status, .. } = &mut error.data {
        *status = Some(answered.as_u16());
    }
    error
}

#[derive(Clone)]
pub(crate) struct Net {
    site: Arc<dyn Site>,
    /// In PEM, trusted beside the system's.
    roots: Arc<[u8]>,
    tls: Arc<OnceLock<Tls>>,
    going: watch::Sender<()>,
}

impl Net {
    pub fn new(site: Arc<dyn Site>, roots: Arc<[u8]>) -> Self {
        Net {
            site,
            roots,
            tls: Arc::default(),
            going: watch::Sender::new(()),
        }
    }

    /// Leaves the body in `file` if the status is a success, and no file
    /// otherwise or once dropped. Another into `file` must wait for that.
    /// `max_bytes` are of the body, both as sent and as inflated.
    pub async fn download(&self, request: Request, file: &Path, max_bytes: u64) -> Answer<Reply> {
        let file = Some(file.to_owned());
        self.exchange(request, Some(Target { file, max_bytes }))
            .await
    }

    pub async fn read(&self, request: Request, max_bytes: u64) -> Answer<Reply> {
        let file = None;
        self.exchange(request, Some(Target { file, max_bytes }))
            .await
    }

    /// Leaves the body of the answer unread.
    pub async fn send(&self, request: Request) -> Answer<Reply> {
        self.exchange(request, None).await
    }

    async fn exchange(&self, request: Request, target: Option<Target>) -> Answer<Reply> {
        let url = web(Url::parse(&request.url))?;
        let mut terms = self.site.terms()?;
        if request.goes_direct {
            terms.proxy = Ok(None);
        }
        terms.checks_certificates |= request.strict;
        let (headers, inflates) = headers(&url, request.headers, &terms.user_agent);
        let limit = request.timeout;
        let mut moving = request.moved.subscribe();
        let exchange = Exchange {
            method: request.method,
            url,
            headers,
            login: request.login,
            body: request.body,
            inflates,
            connect: match limit {
                Timeout::Whole(_) => None,
                Timeout::Idle { connect, .. } => Some(connect),
            },
            moved: request.moved,
            follows: request.follows,
            strict: request.strict,
            terms,
        };
        let (site, roots, tls) = (self.site.clone(), self.roots.clone(), self.tls.clone());
        let going = self.going.subscribe();
        let exchange = async move {
            let _going = going;
            let exchange = async {
                let tls = tls.get_or_init(|| Tls::new(&roots, &site));
                exchange.run(tls, target).await
            };
            let late = async {
                match limit {
                    Timeout::Whole(whole) => sleep(whole).await,
                    Timeout::Idle { idle, .. } => {
                        while let Ok(Ok(())) = timeout(idle, moving.changed()).await {}
                    }
                }
            };
            tokio::select! {
                biased;
                done = exchange => done,
                () = late => Err(failed("request_timeout", "no whole answer in time")),
            }
        };
        let mut task = JoinSet::new();
        task.spawn_on(exchange, runtime()?.handle());
        let done = task.join_next().await.expect("one was spawned");
        done.map_err(|error| ApiError::internal(error.to_string()))?
    }

    pub async fn ended(&self) {
        self.going.closed().await;
    }
}

/// Apart from the host's thread, which a system's check of a certificate would
/// hold up while it asks the network.
fn runtime() -> Answer<&'static Runtime> {
    static RUNTIME: OnceLock<io::Result<Runtime>> = OnceLock::new();
    let start = || {
        let mut builder = Builder::new_multi_thread();
        builder.worker_threads(2).thread_name("host-net");
        builder.enable_all().build()
    };
    let runtime = RUNTIME.get_or_init(start).as_ref();
    runtime.map_err(|error| ApiError::internal(error.to_string()))
}

struct Target {
    /// None for the memory.
    file: Option<PathBuf>,
    max_bytes: u64,
}

struct Exchange {
    method: Method,
    url: Url,
    headers: Vec<(String, String)>,
    login: Option<Arc<Login>>,
    body: Option<PathBuf>,
    inflates: bool,
    connect: Option<Duration>,
    moved: watch::Sender<Moved>,
    follows: bool,
    strict: bool,
    terms: Terms,
}

impl Exchange {
    async fn run(mut self, tls: &Tls, target: Option<Target>) -> Answer<Reply> {
        let mut challenged = false;
        for _ in 0..MAX_REDIRECTS {
            let mut connections = JoinSet::new();
            let answer = self.ask(tls, &mut connections).await?;
            let status = answer.status();
            if status == StatusCode::UNAUTHORIZED && !challenged {
                challenged = true;
                let mut login = self.login.iter();
                if login.any(|login| login.adopt(answer.headers())) {
                    continue;
                }
            }
            let location = single(answer.headers(), LOCATION);
            let location = location.filter(|_| self.follows && is_redirect_status(status.as_u16()));
            if let Some(location) = location {
                let next = String::from_utf8_lossy(location.as_bytes());
                let next = web(self.url.join(&next))?;
                if self.strict && self.url.scheme() == "https" && next.scheme() != "https" {
                    return Err(failed("request_error", "redirected to one in the clear"));
                }
                let (from, to) = (origin(&self.url), origin(&next));
                strip_cross_origin(&mut self.headers, &from, &to);
                self.login = self.login.filter(|_| from == to);
                self.url = next;
                continue;
            }
            let headers = answer.headers().clone();
            let mut body = vec![];
            if let Some(Target { file, max_bytes }) = target.filter(|_| status.is_success()) {
                match file {
                    None => self.copy(answer, &mut body, max_bytes).await?,
                    Some(path) => {
                        let (mut partial, file) = Partial::create(path)?;
                        self.copy(answer, file, max_bytes).await?;
                        partial.is_whole = true;
                    }
                }
            }
            return Ok(Reply {
                status,
                headers,
                body,
            });
        }
        let reason = format!("stopped after {MAX_REDIRECTS} redirects");
        Err(failed("request_error", reason))
    }

    async fn ask(&self, tls: &Tls, connections: &mut JoinSet<()>) -> Answer<Response<Incoming>> {
        let is_this_device = self.url.host_str() == Some("127.0.0.1");
        let proxy = match is_this_device {
            true => None,
            false => self.terms.proxy.clone()?,
        };
        let checks = self.terms.checks_certificates;
        let stream = connect::open(&self.url, proxy.as_ref(), tls, checks, connections);
        let stream = match self.connect {
            None => stream.await?,
            Some(limit) => {
                let late = |_| failed("request_timeout", "no connection in time");
                timeout(limit, stream).await.map_err(late)??
            }
        };
        let (mut sender, connection) = http1::Builder::new()
            .title_case_headers(true)
            .handshake(TokioIo::new(stream))
            .await
            .map_err(unanswered)?;
        connections.spawn(async { drop(connection.await) });

        let path = &self.url[Position::BeforePath..Position::AfterQuery];
        let host = &self.url[Position::BeforeHost..Position::AfterPort];
        let forwards = proxy.as_ref().filter(|_| self.url.scheme() == "http");
        let target = match forwards {
            Some(_) => format!("http://{host}{path}"),
            None => path.to_owned(),
        };
        let mut request = hyper::Request::builder().method(&self.method).uri(target);
        if !names(&self.headers, "host") {
            request = request.header(HOST, host);
        }
        if let Some(proxy) = forwards {
            request = request.header(PROXY_AUTHORIZATION, basic::encode(&proxy.credential));
        }
        let login = self.login.as_ref();
        let login = login.map(|login| login.header(&self.method, &self.url));
        let login = login.transpose()?;
        let login = login.map(|login| ("authorization".to_owned(), login));
        for (name, value) in self.headers.iter().chain(&login) {
            let name = HeaderName::from_bytes(name.as_bytes());
            let value = HeaderValue::from_bytes(value.as_bytes());
            let (Ok(name), Ok(value)) = (name, value) else {
                return Err(failed("request_error", "a header cannot be sent"));
            };
            request = request.header(name, value);
        }
        let request = request.body(Upload::open(self.body.as_deref(), &self.moved)?);
        let request = request.map_err(|error| failed("request_error", error))?;
        let answer = sender.send_request(request).await.map_err(unanswered)?;
        match answer.status() {
            status @ StatusCode::PROXY_AUTHENTICATION_REQUIRED if forwards.is_some() => {
                Err(connect::refused(status, host))
            }
            _ => Ok(answer),
        }
    }

    async fn copy(
        &self,
        answer: Response<Incoming>,
        into: impl Write + Send,
        max_bytes: u64,
    ) -> Answer<()> {
        let encoding = answer.headers().get(CONTENT_ENCODING);
        let is_gzip = encoding.is_some_and(|name| name.as_bytes().eq_ignore_ascii_case(b"gzip"));
        let mut body = answer.into_body();
        let mut left = max_bytes;
        if body.size_hint().lower() > left {
            return Err(ApiError::payload_too_large(max_bytes));
        }
        let capped = Capped { into, left };
        let mut sink: Box<dyn Sink + '_> = match self.inflates && is_gzip {
            true => Box::new(MultiGzDecoder::new(capped)),
            false => Box::new(capped),
        };
        let unwritten = |error: io::Error| match error.kind() {
            io::ErrorKind::FileTooLarge => ApiError::payload_too_large(max_bytes),
            io::ErrorKind::InvalidInput
            | io::ErrorKind::InvalidData
            | io::ErrorKind::UnexpectedEof => failed("request_error", error),
            _ => ApiError::unavailable("storage", error.to_string()),
        };
        let total = body.size_hint().exact();
        self.moved.send_replace(Moved { done: 0, total });
        while let Some(frame) = body.frame().await {
            let Ok(piece) = frame.map_err(unanswered)?.into_data() else {
                continue;
            };
            let after = left.checked_sub(piece.len() as u64);
            left = after.ok_or_else(|| ApiError::payload_too_large(max_bytes))?;
            sink.write_all(&piece).map_err(unwritten)?;
            self.moved
                .send_modify(|moved| moved.done += piece.len() as u64);
        }
        sink.end().map_err(unwritten)
    }
}

/// Only its owner may read it, and it goes with this unless it is whole.
struct Partial {
    path: PathBuf,
    is_whole: bool,
}

impl Partial {
    fn create(path: PathBuf) -> Answer<(Self, File)> {
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
        crate::files::remove(&path)?;
        let file = options.open(&path).map_err(Error::io(&path))?;
        let is_whole = false;
        Ok((Partial { path, is_whole }, file))
    }
}

impl Drop for Partial {
    fn drop(&mut self) {
        if !self.is_whole {
            let _ = fs::remove_file(&self.path);
        }
    }
}

trait Sink: Write + Send {
    fn end(self: Box<Self>) -> io::Result<()>;
}

struct Capped<W> {
    into: W,
    left: u64,
}

impl<W: Write> Write for Capped<W> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let left = self.left.checked_sub(bytes.len() as u64);
        self.left = left.ok_or(io::ErrorKind::FileTooLarge)?;
        self.into.write_all(bytes)?;
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        self.into.flush()
    }
}

impl<W: Write + Send> Sink for Capped<W> {
    fn end(self: Box<Self>) -> io::Result<()> {
        Ok(())
    }
}

impl<W: Write + Send> Sink for MultiGzDecoder<Capped<W>> {
    fn end(self: Box<Self>) -> io::Result<()> {
        self.finish().map(drop)
    }
}

/// With the user and password of the URL, and whether the body is this side's
/// to inflate: not where the caller asks for an encoding itself.
fn headers(url: &Url, own: Vec<(String, String)>, agent: &str) -> (Vec<(String, String)>, bool) {
    let inflates = !names(&own, "accept-encoding");
    let mut headers = own;
    if !url.username().is_empty() || url.password().is_some() {
        let [user, password] = [url.username(), url.password().unwrap_or_default()]
            .map(|part| percent_decode_str(part).decode_utf8_lossy());
        headers.retain(|(name, _)| !name.eq_ignore_ascii_case("authorization"));
        let credential = basic::encode(format!("{user}:{password}"));
        headers.push(("authorization".to_owned(), credential));
    }
    for (name, value) in [
        ("user-agent", agent),
        ("accept", "*/*"),
        ("accept-encoding", "gzip"),
    ] {
        if !names(&headers, name) {
            headers.push((name.to_owned(), value.to_owned()));
        }
    }
    (headers, inflates)
}

/// None where there are several, for who sent them may have meant any.
pub(crate) fn single(headers: &HeaderMap, name: HeaderName) -> Option<&HeaderValue> {
    let mut values = headers.get_all(name).iter();
    values.next().filter(|_| values.next().is_none())
}

fn names(headers: &[(String, String)], wanted: &str) -> bool {
    let mut names = headers.iter().map(|(name, _)| name);
    names.any(|name| name.eq_ignore_ascii_case(wanted))
}

pub(crate) fn web(url: Result<Url, url::ParseError>) -> Answer<Url> {
    let url = url.map_err(|error| failed("request_error", error))?;
    match url.scheme() {
        "http" | "https" => Ok(url),
        scheme => Err(failed("request_error", format!("no {scheme} URL"))),
    }
}

fn origin(url: &Url) -> RedirectOrigin {
    let port = url.port_or_known_default().unwrap_or_default();
    RedirectOrigin::new(url.scheme(), url.host_str().unwrap_or_default(), port)
}

fn unanswered(error: hyper::Error) -> ApiError {
    failed("request_connection", error)
}

fn failed(reason: &str, message: impl ToString) -> ApiError {
    ApiError::rejected_because(reason, message.to_string())
}

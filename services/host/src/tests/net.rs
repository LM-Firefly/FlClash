use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::{Ipv4Addr, TcpListener as Listener};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use base64::{engine::general_purpose::STANDARD, Engine};
use concord_common::sync::lock;
use concord_proto::ApiError;
use hyper::Method;
use rustls::pki_types::pem::PemObject;
use rustls::pki_types::{CertificateDer, PrivateKeyDer};
use rustls::ServerConfig;
use tempfile::TempDir;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio_rustls::TlsAcceptor;

use crate::net::{Net, Proxy, Reply, Request, Site, Terms, Timeout};

pub(crate) const OK: &str = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok";

/// A server on this device that keeps what it is sent, and each connection open.
pub(crate) struct Web {
    pub port: u16,
    seen: Arc<Mutex<Vec<String>>>,
}

impl Web {
    pub async fn serving(answer: impl FnMut(&str) -> String + Send + 'static) -> Self {
        Self::start(None, answer).await
    }

    /// With a certificate that no system trusts.
    pub async fn secure(answer: impl FnMut(&str) -> String + Send + 'static) -> Self {
        let test = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../concord/vendor/boring/test"
        );
        let certificate = CertificateDer::from_pem_file(format!("{test}/cert.pem")).unwrap();
        let key = PrivateKeyDer::from_pem_file(format!("{test}/key.pem")).unwrap();
        #[expect(deprecated, reason = "the one the requests use")]
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let config = ServerConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![certificate], key);
        let acceptor = TlsAcceptor::from(Arc::new(config.unwrap()));
        Self::start(Some(acceptor), answer).await
    }

    async fn start(
        tls: Option<TlsAcceptor>,
        mut answer: impl FnMut(&str) -> String + Send + 'static,
    ) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let seen = Arc::<Mutex<Vec<String>>>::default();
        let keeps = seen.clone();
        tokio::spawn(async move {
            let mut open = vec![];
            loop {
                let (stream, _) = listener.accept().await.unwrap();
                let mut stream: Box<dyn Stream> = match &tls {
                    None => Box::new(stream),
                    Some(tls) => match tls.accept(stream).await {
                        Ok(stream) => Box::new(stream),
                        Err(_) => continue,
                    },
                };
                let mut asked = vec![];
                while !asked.ends_with(b"\r\n\r\n") {
                    match stream.read_u8().await {
                        Ok(byte) => asked.push(byte),
                        Err(_) => break,
                    }
                }
                let asked = String::from_utf8(asked).unwrap();
                let answer = answer(&asked);
                lock(&keeps).push(asked);
                let _ = stream.write_all(answer.as_bytes()).await;
                let _ = stream.flush().await;
                open.push(stream);
            }
        });
        Web { port, seen }
    }

    pub fn seen(&self) -> Vec<String> {
        lock(&self.seen).clone()
    }
}

trait Stream: AsyncRead + AsyncWrite + Send + Unpin {}

impl<S: AsyncRead + AsyncWrite + Send + Unpin> Stream for S {}

struct Fake {
    proxy: Result<Option<u16>, ApiError>,
    checks_certificates: AtomicBool,
}

impl Site for Fake {
    fn terms(&self) -> Result<Terms, ApiError> {
        let proxy = self.proxy.clone().map(|port| {
            port.map(|port| Proxy {
                address: (Ipv4Addr::LOCALHOST, port).into(),
                credential: "app:credential".into(),
            })
        });
        Ok(Terms {
            proxy,
            user_agent: "FlClash/v0".into(),
            checks_certificates: self.checks_certificates.load(Ordering::Relaxed),
        })
    }

    fn log(&self, line: &str) {
        assert!(!line.contains("secret"), "{line}");
    }
}

/// Answers each request at the port it returns with what `answer` gives for its
/// URL and the credential of the proxy it takes this for; closes on None.
pub(crate) fn serve(answer: impl Fn(&str, &str) -> Option<Vec<u8>> + Send + Sync + 'static) -> u16 {
    serve_heads(move |url, head| {
        let credential = field(head, "proxy-authorization").trim_start_matches("Basic ");
        let credential = String::from_utf8(STANDARD.decode(credential).unwrap()).unwrap();
        answer(url, &credential)
    })
}

/// What the request's head names `name`, or nothing.
pub(crate) fn field<'a>(head: &'a [String], name: &str) -> &'a str {
    let fields = head.iter().filter_map(|line| line.split_once(": "));
    let mut named = fields.filter(|(field, _)| field.eq_ignore_ascii_case(name));
    named.next().map_or("", |(_, value)| value)
}

pub(crate) fn serve_heads(
    answer: impl Fn(&str, &[String]) -> Option<Vec<u8>> + Send + Sync + 'static,
) -> u16 {
    let listener = Listener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();
    let answer = Arc::new(answer);
    thread::spawn(move || {
        for stream in listener.incoming() {
            let (answer, mut stream) = (answer.clone(), stream.unwrap());
            thread::spawn(move || {
                let lines = BufReader::new(stream.try_clone().unwrap()).lines();
                let head = lines.map_while(Result::ok);
                let head: Vec<_> = head.take_while(|line| !line.is_empty()).collect();
                let Some(target) = head.first().and_then(|line| line.split(' ').nth(1)) else {
                    return;
                };
                let url = match target.starts_with('/') {
                    true => format!("http://{}{target}", field(&head, "host")),
                    false => target.to_owned(),
                };
                if let Some(answer) = answer(&url, &head) {
                    let _ = stream.write_all(&answer);
                }
            });
        }
    });
    port
}

pub(crate) fn page(headers: &[(&str, &str)], body: &[u8]) -> Vec<u8> {
    let headers = headers
        .iter()
        .map(|(name, value)| format!("{name}: {value}\r\n"));
    let headers: String = headers.collect();
    let length = body.len();
    let head = format!("HTTP/1.1 200 OK\r\n{headers}Content-Length: {length}\r\n\r\n");
    [head.as_bytes(), body].concat()
}

pub(crate) fn net_through(port: u16) -> Net {
    net_by(Ok(Some(port)))
}

pub(crate) fn net_by(proxy: Result<Option<u16>, ApiError>) -> Net {
    let site = Fake {
        proxy,
        checks_certificates: true.into(),
    };
    Net::new(Arc::new(site), Arc::default())
}

pub(crate) struct Bench {
    pub home: TempDir,
    site: Arc<Fake>,
    pub net: Net,
}

pub(crate) fn bench(proxy: Result<Option<u16>, ApiError>) -> Bench {
    let site = Arc::new(Fake {
        proxy,
        checks_certificates: true.into(),
    });
    Bench {
        home: tempfile::tempdir().unwrap(),
        net: Net::new(site.clone(), Arc::default()),
        site,
    }
}

impl Bench {
    async fn get(&self, url: &str, headers: &[(&str, &str)]) -> Result<Reply, ApiError> {
        let headers = headers.iter();
        let limit = Timeout::Whole(Duration::from_secs(5));
        let mut request = Request::new(Method::GET, url, limit);
        request.headers = headers
            .map(|(name, value)| (name.to_string(), value.to_string()))
            .collect();
        self.net
            .download(request, &self.home.path().join("got"), 1000)
            .await
    }

    async fn reason(&self, url: &str) -> String {
        let error = self.get(url, &[]).await.unwrap_err();
        assert!(!format!("{error:?}").contains("secret"), "{error:?}");
        assert_eq!(fs::read_dir(self.home.path()).unwrap().count(), 0);
        let error = serde_json::to_value(error.data).unwrap();
        let reason = error["reason"].as_str().or(error["state"].as_str());
        reason.unwrap().to_owned()
    }
}

#[tokio::test]
async fn a_request_for_the_core_never_goes_direct_instead() {
    let web = Web::serving(|_| OK.into()).await;
    let refusing = Web::serving(|_| {
        "HTTP/1.1 407 Proxy Authentication Required\r\nContent-Length: 0\r\n\r\n".into()
    })
    .await;
    let closed = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = closed.local_addr().unwrap().port();
    drop(closed);
    let no_rules = ApiError::conflict("no_rules", "the Core runs no config");
    for (proxy, reason) in [
        (Ok(Some(port)), "request_connection"),
        (Ok(Some(refusing.port)), "request_connection"),
        (Err(no_rules), "no_rules"),
    ] {
        let bench = bench(proxy);
        for scheme in ["http", "https"] {
            let url = format!("{scheme}://localhost:{}/secret?token=secret", web.port);
            assert_eq!(bench.reason(&url).await, reason, "{scheme}");
        }
    }
    assert_eq!(refusing.seen().len(), 2);
    assert_eq!(web.seen(), Vec::<String>::new());
    let url = format!("http://localhost:{}/", web.port);
    bench(Ok(None)).get(&url, &[]).await.unwrap();
    assert_eq!(web.seen().len(), 1);
}

#[tokio::test]
async fn one_that_goes_direct_asks_no_proxy_and_reads_no_more_than_it_may() {
    let web = Web::serving(|_| OK.into()).await;
    let net = net_by(Err(ApiError::conflict(
        "no_rules",
        "the Core runs no config",
    )));
    let read = |max_bytes| {
        let url = format!("http://localhost:{}/", web.port);
        let limit = Timeout::Whole(Duration::from_secs(5));
        let mut request = Request::new(Method::GET, url, limit);
        request.goes_direct = true;
        net.read(request, max_bytes)
    };
    assert_eq!(read(2).await.unwrap().body, b"ok");
    let refused = read(1).await.unwrap_err();
    assert_eq!(refused.data.kind(), "payload_too_large");
}

#[tokio::test]
async fn a_login_goes_to_no_other_server() {
    let other = Web::serving(|_| OK.into()).await;
    let to = format!("http://127.0.0.1:{}/", other.port);
    let web = Web::serving(move |_| {
        format!("HTTP/1.1 302 Found\r\nLocation: {to}\r\nContent-Length: 0\r\n\r\n")
    })
    .await;
    let bench = bench(Ok(None));
    let url = format!("http://me:secret@127.0.0.1:{}/", web.port);
    bench.get(&url, &[("X-Token", "secret")]).await.unwrap();
    let [first, second] = [web.seen(), other.seen()].map(|seen| seen[0].to_lowercase());
    for header in ["authorization:", "x-token:"] {
        assert!(first.contains(header), "{first}");
        assert!(!second.contains(header), "{second}");
    }
    assert!(second.contains("user-agent: flclash/v0"), "{second}");
}

#[tokio::test]
async fn a_server_let_through_unchecked_is_checked_again() {
    let web = Web::secure(|_| OK.into()).await;
    let bench = bench(Ok(None));
    let url = format!("https://localhost:{}/?token=secret", web.port);
    bench
        .site
        .checks_certificates
        .store(false, Ordering::Relaxed);
    bench.get(&url, &[]).await.unwrap();
    let limit = Timeout::Whole(Duration::from_secs(5));
    let strict = Request::strict(Method::GET, url.clone(), limit);
    let refused = bench.net.read(strict, 1000).await.unwrap_err();
    let refused = serde_json::to_value(refused.data).unwrap();
    assert_eq!(refused["reason"], "request_tls");
    fs::remove_file(bench.home.path().join("got")).unwrap();
    bench
        .site
        .checks_certificates
        .store(true, Ordering::Relaxed);
    assert_eq!(bench.reason(&url).await, "request_tls");
    assert_eq!(web.seen().len(), 1);
}

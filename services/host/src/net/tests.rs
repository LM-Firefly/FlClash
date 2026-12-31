use std::path::Path;

use hyper::{Method, StatusCode};
use tokio::sync::watch;
use url::Url;

use super::tls::Tls;
use super::{Exchange, Moved, Target, Terms};
use crate::tests::net::{net_by, Web, OK};

/// Its certificates go unchecked, for no server here has one that the system trusts.
async fn asks(url: String, strict: bool, into: &Path) -> Result<StatusCode, String> {
    let tls = Tls::new(&[], &net_by(Ok(None)).site);
    let exchange = Exchange {
        method: Method::GET,
        url: Url::parse(&url).unwrap(),
        headers: vec![],
        login: None,
        body: None,
        inflates: false,
        connect: None,
        moved: watch::Sender::new(Moved::default()),
        follows: true,
        strict,
        terms: Terms {
            proxy: Ok(None),
            user_agent: String::new(),
            checks_certificates: false,
        },
    };
    let target = Target {
        file: Some(into.to_owned()),
        max_bytes: 100,
    };
    let reply = exchange.run(&tls, Some(target)).await;
    reply
        .map(|reply| reply.status)
        .map_err(|error| error.to_string())
}

#[tokio::test]
async fn a_strict_request_never_leaves_https_once_it_is_there() {
    let home = tempfile::tempdir().unwrap();
    let file = home.path().join("got");
    let redirect =
        |to: String| format!("HTTP/1.1 302 Found\r\nLocation: {to}\r\nContent-Length: 0\r\n\r\n");
    let clear = Web::serving(|_| OK.into()).await;
    let to = redirect(format!("http://127.0.0.1:{}/", clear.port));
    let leaves = Web::secure(move |_| to.clone()).await;
    let url = format!("https://127.0.0.1:{}/", leaves.port);
    let refused = asks(url.clone(), true, &file).await.unwrap_err();
    assert!(refused.contains("in the clear"), "{refused}");
    assert!(clear.seen().is_empty() && !file.exists());
    assert_eq!(asks(url, false, &file).await, Ok(StatusCode::OK));
    assert_eq!(clear.seen().len(), 1);

    let secure = Web::secure(|_| OK.into()).await;
    let to = redirect(format!("https://127.0.0.1:{}/", secure.port));
    let stays = Web::secure(move |_| to.clone()).await;
    let url = format!("https://127.0.0.1:{}/", stays.port);
    assert_eq!(asks(url, true, &file).await, Ok(StatusCode::OK));
    assert_eq!(secure.seen().len(), 1);
}

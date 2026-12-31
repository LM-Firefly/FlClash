//! The address this device leaves by, looked up as a Core would where none runs. The one inside
//! the app cannot: it has no route before its first config.

use std::time::{Duration, Instant};

use concord_common::addr::mentions_public_ip;
use concord_proto::types::OutboundIp;
use futures_util::stream::{FuturesUnordered, StreamExt};
use hyper::{Method, StatusCode};
use tokio::time::{interval, timeout};

use crate::net::{Net, Request, Timeout, BROWSER};

const STAGGER: Duration = Duration::from_millis(800);
const LARGEST: u64 = 4096;

pub(super) async fn look_up(net: &Net, urls: &[String], limit: Duration) -> OutboundIp {
    let failed = |why: &str| OutboundIp {
        error: Some(why.to_owned()),
        ..answer(String::new(), String::new(), 0)
    };
    match timeout(limit, first(net, urls)).await {
        Ok(found) => found.unwrap_or_else(|| failed("failed")),
        Err(_) => failed("timeout"),
    }
}

async fn first(net: &Net, urls: &[String]) -> Option<OutboundIp> {
    let mut left = urls.iter();
    let mut running = FuturesUnordered::new();
    let mut stagger = interval(STAGGER);
    loop {
        tokio::select! {
            Some(found) = running.next() => {
                if let Some(found) = found {
                    return Some(found);
                }
            }
            _ = stagger.tick() => {}
        }
        match left.next() {
            Some(url) => running.push(ask(net, url)),
            None if running.is_empty() => return None,
            None => {}
        }
    }
}

/// Only the whole lookup has a limit: one here would end with it and tell of a failure instead.
async fn ask(net: &Net, url: &str) -> Option<OutboundIp> {
    let mut request = Request::new(Method::GET, url, Timeout::Whole(Duration::MAX));
    request.headers = vec![("User-Agent".to_owned(), BROWSER.to_owned())];
    request.goes_direct = true;
    let asked = Instant::now();
    let reply = net.read(request, LARGEST).await.ok()?;
    let body = String::from_utf8_lossy(&reply.body).into_owned();
    // A page that limits the rate or asks for a captcha can answer 200 too.
    let is_usable = reply.status == StatusCode::OK && mentions_public_ip(&body);
    let delay = i64::try_from(asked.elapsed().as_millis()).ok()?;
    is_usable.then(|| answer(url.to_owned(), body, delay))
}

fn answer(url: String, body: String, delay: i64) -> OutboundIp {
    OutboundIp {
        url,
        body,
        delay,
        chains: vec![],
        error: None,
        epoch: 0,
        version: 0,
        route: None,
        reused: false,
    }
}

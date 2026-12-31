use std::sync::Mutex;
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::ApiError;
use hyper::{HeaderMap, StatusCode};
use serde_json::{json, Value as Json};
use tokio::sync::oneshot::Sender;

use super::{pass, App};
use crate::engine::probes::quality::{look_up, Failure, Why};
use crate::engine::probes::{Checked, REFRESH, WATCH};
use crate::ip_qualities::{IpQuality, IpType, Source};
use crate::net::Reply;
use crate::run::tests::quiet;

const IP: &str = "203.0.113.9";
const LASTS: Duration = Duration::from_secs(3600);

enum Says {
    Json(Json),
    Status(u16),
    Late,
}

/// Answers by host, and any other with 503. With what was asked, in order.
async fn ask(replies: &[(&str, Says)]) -> (Result<IpQuality, Vec<Failure>>, Vec<String>) {
    let asked = Mutex::new(vec![]);
    let read = |url: String| {
        let host = url.split('/').nth(2).unwrap().to_owned();
        lock(&asked).push(url);
        let says = replies.iter().find(|(name, _)| *name == host);
        let (status, body) = match says {
            Some((_, Says::Json(json))) => (200, json.to_string()),
            Some((_, Says::Status(status))) => (*status, String::new()),
            Some((_, Says::Late)) => (0, String::new()),
            None => (503, String::new()),
        };
        async move {
            match status {
                0 => Err(ApiError::rejected_because("request_timeout", "late")),
                status => Ok(Reply {
                    status: StatusCode::from_u16(status).unwrap(),
                    body: body.into(),
                    headers: HeaderMap::new(),
                }),
            }
        }
    };
    let found = look_up(IP, read).await;
    (found, asked.into_inner().unwrap())
}

#[tokio::test]
async fn each_source_is_read_for_the_type_and_the_flags() {
    let samples = [
        (
            "ident.me",
            json!({"ip": IP, "aso": "Example Broadband", "asn": 64500, "type": "isp", "cc": "GB"}),
            json!({"type": "residential", "organization": "Example Broadband", "asn": 64500,
                "report": ["identMe", null, null, null, null]}),
        ),
        (
            "ip-api.com",
            json!({"status": "success", "isp": "Example Hosting", "org": "Example Cloud",
                "as": "AS64501 Example Hosting", "mobile": false, "proxy": true, "hosting": true}),
            json!({"type": "hosting", "organization": "Example Cloud", "asn": 64501,
                "report": ["ipApiCom", null, true, null, null]}),
        ),
        (
            "api.ipquery.io",
            json!({"ip": IP,
                "isp": {"asn": "AS64502", "org": "Example Mobile", "isp": "Example"},
                "risk": {"is_mobile": true, "is_vpn": false, "is_tor": true, "is_proxy": false,
                    "is_datacenter": false, "risk_score": 0}}),
            json!({"type": "mobile", "organization": "Example Mobile", "asn": 64502,
                "report": ["ipQuery", false, false, true, null]}),
        ),
        (
            "iplocate.io",
            json!({"ip": IP,
                "asn": {"asn": "AS64503", "name": "Example Broadband", "type": "isp"},
                "privacy": {"is_abuser": false, "is_hosting": true, "is_proxy": false,
                    "is_tor": false, "is_vpn": false},
                "company": {"name": "Example Leasing", "type": "hosting"}}),
            json!({"type": "hosting", "organization": "Example Leasing", "asn": 64503,
                "report": ["ipLocate", false, false, false, false]}),
        ),
        (
            "proxycheck.io",
            json!({"status": "ok", IP: {
                "network": {"asn": "AS64504", "organisation": "Example Business",
                    "type": "Business"},
                "detections": {"proxy": false, "vpn": true, "tor": false, "hosting": false,
                    "compromised": false, "scraper": true, "risk": 0}}}),
            json!({"type": "business", "organization": "Example Business", "asn": 64504,
                "report": ["proxyCheck", true, false, false, true]}),
        ),
        (
            "api.ipapi.is",
            json!({"ip": IP, "is_datacenter": true, "is_mobile": false, "is_vpn": false,
                "is_proxy": false, "is_tor": true, "is_abuser": true,
                "company": {"name": "VPS ACE", "type": "business"},
                "asn": {"asn": 36352, "org": "HostPapa", "type": "hosting"}}),
            json!({"type": "hosting", "organization": "VPS ACE", "asn": 36352,
                "report": ["ipApiIs", false, false, true, true]}),
        ),
    ];
    for (host, body, told) in samples {
        let (found, _) = ask(&[(host, Says::Json(body))]).await;
        let of = &told["report"];
        let expected = json!({
            "ip": IP,
            "type": told["type"],
            "organization": told["organization"],
            "asn": told["asn"],
            "reports": [{"source": of[0], "vpn": of[1], "proxy": of[2], "tor": of[3],
                "abuser": of[4]}],
        });
        assert_eq!(json!(found.unwrap()), expected, "{host}");
    }
}

#[tokio::test]
async fn the_sources_are_asked_about_the_address_in_two_waves() {
    let (found, asked) = ask(&[]).await;
    assert_eq!(found.unwrap_err().len(), 6);
    assert_eq!(
        asked,
        [
            &format!("https://iplocate.io/api/lookup/{IP}"),
            &format!("https://api.ipquery.io/{IP}?format=json"),
            &format!("https://proxycheck.io/v3/{IP}"),
            "https://ident.me/json",
            &format!("http://ip-api.com/json/{IP}?fields=status,isp,org,as,mobile,proxy,hosting"),
            &format!("https://api.ipapi.is/?q={IP}"),
        ]
    );
    let typed = json!({"ip": IP, "type": "business"});
    let (found, asked) = ask(&[("ident.me", Says::Json(typed))]).await;
    assert_eq!(found.unwrap().kind, IpType::Business);
    assert_eq!(asked.len(), 6);
}

#[tokio::test]
async fn what_a_wave_says_is_judged_together() {
    let query = json!({
        "isp": {"org": "Example Query", "asn": "AS64510"},
        "risk": {"is_datacenter": false, "is_vpn": true},
    });
    let locate = json!({
        "company": {"name": "Example Leasing", "type": "business"},
        "privacy": {"is_vpn": false},
    });
    let check = json!({"status": "ok", IP: {"detections": {"hosting": true}}});
    let (found, asked) = ask(&[
        ("api.ipquery.io", Says::Json(query)),
        ("iplocate.io", Says::Json(locate)),
        ("proxycheck.io", Says::Json(check)),
    ])
    .await;
    let found = found.unwrap();
    assert_eq!(found.kind, IpType::Hosting);
    assert_eq!(found.organization.as_deref(), Some("Example Leasing"));
    assert_eq!(found.asn, Some(64510));
    let sources: Vec<_> = found.reports.iter().map(|report| report.source).collect();
    let first = [Source::IpLocate, Source::IpQuery, Source::ProxyCheck];
    assert_eq!(sources, first);
    assert_eq!(asked.len(), 3, "the second wave is not needed");

    let silent = json!({"risk": {"is_datacenter": false, "is_mobile": false}});
    let (found, _) = ask(&[("api.ipquery.io", Says::Json(silent))]).await;
    assert_eq!(found.unwrap().kind, IpType::Residential);
}

#[tokio::test]
async fn each_source_says_why_it_told_no_type() {
    let (found, _) = ask(&[
        (
            "ident.me",
            Says::Json(json!({"ip": "198.51.100.1", "type": "isp"})),
        ),
        ("ip-api.com", Says::Json(json!({"status": "fail"}))),
        ("api.ipquery.io", Says::Status(429)),
        (
            "iplocate.io",
            Says::Json(json!({"company": {"name": "Example Leasing"}})),
        ),
        ("proxycheck.io", Says::Json(json!({"status": "denied"}))),
        ("api.ipapi.is", Says::Late),
    ])
    .await;
    let failures = found.unwrap_err().into_iter();
    let failures: Vec<_> = failures.map(|one| (one.source, one.status)).collect();
    assert_eq!(
        failures,
        [
            (Source::IdentMe, Why::IpMismatch),
            (Source::IpApiCom, Why::Failed),
            (Source::IpQuery, Why::RateLimited),
            (Source::IpLocate, Why::NoType),
            (Source::ProxyCheck, Why::RateLimited),
            (Source::IpApiIs, Why::Timeout),
        ]
    );
}

#[tokio::test]
async fn only_a_public_address_is_put_into_a_url() {
    for ip in ["", "example.com/x", "192.168.1.1", "100.64.0.1", "::1"] {
        let read = |url: String| async move { panic!("{url}") };
        assert!(look_up(ip, read).await.unwrap_err().is_empty(), "{ip}");
    }
}

fn hosting() -> IpQuality {
    IpQuality {
        ip: IP.to_owned(),
        kind: IpType::Hosting,
        reports: vec![],
        organization: None,
        asn: None,
    }
}

impl App {
    fn shows_quality(&self, is_watched: bool) {
        let ips: &[&str] = if is_watched { &[IP] } else { &[] };
        self.call(1, WATCH, &json!({"shown": true, "qualities": ips}));
    }

    /// The one lookup there is, and whether it was to pass over what is stored.
    async fn lookup(&self) -> (bool, Sender<Checked>) {
        quiet().await;
        let mut asked = std::mem::take(&mut lock(&self.core).qualities);
        assert_eq!(asked.len(), 1);
        let (ip, skips_stored, reply) = asked.remove(0);
        assert_eq!(ip, IP);
        (skips_stored, reply)
    }

    async fn looks_nothing_up(&self) -> bool {
        quiet().await;
        lock(&self.core).qualities.is_empty()
    }

    fn quality(&self) -> Json {
        let shown: Json = serde_json::from_slice(&self.topics.watch().0).unwrap();
        shown["topics"]["probes"]["qualities"][IP].clone()
    }
}

#[tokio::test(start_paused = true)]
async fn a_quality_is_kept_until_it_runs_out_and_then_asked_again() {
    let app = App::at(None);
    app.shows_quality(true);
    let (skips_stored, reply) = app.lookup().await;
    assert!(!skips_stored);
    assert_eq!(app.quality(), json!({"state": "asking", "quality": null}));
    reply.send(Ok((hosting(), LASTS))).ok().unwrap();
    quiet().await;
    let found = json!({"state": "found", "quality": hosting()});
    assert_eq!(app.quality(), found);
    app.shows_quality(false);
    pass(1000).await;
    app.shows_quality(true);
    assert!(app.looks_nothing_up().await);
    assert_eq!(app.quality(), found);

    pass(LASTS.as_millis() as u64).await;
    let (skips_stored, reply) = app.lookup().await;
    assert!(skips_stored);
    assert_eq!(app.quality()["quality"], json!(hosting()));
    app.shows_quality(false);
    quiet().await;
    assert!(reply.is_closed(), "nobody waits for it");
    assert_eq!(app.quality(), Json::Null);
}

#[tokio::test(start_paused = true)]
async fn a_failed_quality_is_not_asked_again_for_five_minutes() {
    let app = App::at(None);
    app.shows_quality(true);
    let failure = || Failure {
        source: Source::IpQuery,
        status: Why::Failed,
    };
    let (_, reply) = app.lookup().await;
    reply.send(Err(vec![failure()])).ok().unwrap();
    pass(200_000).await;
    app.shows_quality(false);
    quiet().await;
    app.shows_quality(true);
    assert!(app.looks_nothing_up().await);
    assert_eq!(app.quality()["failures"], json!([failure()]));
    pass(200_000).await;
    assert!(app.looks_nothing_up().await, "one on show stays");
    app.shows_quality(false);
    quiet().await;
    app.shows_quality(true);
    app.lookup().await;
}

#[tokio::test(start_paused = true)]
async fn a_quality_that_cannot_be_refreshed_stays_beside_the_failure() {
    let app = App::at(None);
    app.shows_quality(true);
    let (_, reply) = app.lookup().await;
    reply.send(Ok((hosting(), LASTS))).ok().unwrap();
    quiet().await;
    let refresh = json!({"qualities": [IP]});
    app.call(1, REFRESH, &refresh);
    let (skips_stored, reply) = app.lookup().await;
    assert!(skips_stored);
    app.call(1, REFRESH, &refresh);
    assert!(app.looks_nothing_up().await, "one is out");
    reply.send(Err(vec![])).ok().unwrap();
    quiet().await;
    let kept = json!({"state": "failed", "quality": hosting(), "failures": []});
    assert_eq!(app.quality(), kept);
}

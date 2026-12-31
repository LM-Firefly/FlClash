//! What public sources say of an address.

use std::future::Future;
use std::net::IpAddr;
use std::time::Duration;

use concord_common::addr::is_public;
use concord_proto::{ApiError, ErrorData};
use futures_util::future::join_all;
use hyper::{Method, StatusCode};
use serde::Serialize;
use serde_json::Value as Json;

use crate::ip_qualities::{IpQuality, IpType, Report, Source};
use crate::net::{Net, Reply, Request, Timeout};

const WITHIN: Duration = Duration::from_secs(8);
const LARGEST: u64 = 64 << 10;

/// The second is only asked where the first tells no type. The name and the
/// number of the network are of the first in this order that has them.
const WAVES: [[Source; 3]; 2] = [
    [Source::IpLocate, Source::IpQuery, Source::ProxyCheck],
    [Source::IdentMe, Source::IpApiCom, Source::IpApiIs],
];

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "IpQualitySourceStatus")
)]
#[serde(rename_all = "camelCase")]
pub(super) enum Why {
    NoType,
    Timeout,
    RateLimited,
    Failed,
    IpMismatch,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "IpQualityFailure")
)]
pub(super) struct Failure {
    pub source: Source,
    pub status: Why,
}

struct Told {
    report: Report,
    kind: Option<IpType>,
    /// It only knows hosting and mobile, so that neither stands for a home
    /// where no source tells a type.
    assumes_residential: bool,
    organization: Option<String>,
    asn: Option<i64>,
}

pub(super) async fn read(net: &Net, url: String) -> Result<Reply, ApiError> {
    let request = Request::strict(Method::GET, url, Timeout::Whole(WITHIN));
    net.read(request, LARGEST).await
}

/// Waits for every source of a wave, so that an address is judged the same
/// whichever of them is fastest.
pub(super) async fn look_up<R>(
    ip: &str,
    read: impl Fn(String) -> R,
) -> Result<IpQuality, Vec<Failure>>
where
    R: Future<Output = Result<Reply, ApiError>>,
{
    if !ip.parse().is_ok_and(|ip: IpAddr| is_public(ip)) {
        return Err(vec![]);
    }
    let (mut told, mut failures) = (vec![], vec![]);
    for wave in WAVES {
        let asked = wave.map(|source| {
            let reply = read(url(source, ip));
            async move { (source, reply.await) }
        });
        for (source, reply) in join_all(asked).await {
            match reply_of(source, ip, reply) {
                Ok(one) => told.push(one),
                Err(status) => failures.push(Failure { source, status }),
            }
        }
        if let Some(quality) = merge(ip, &told) {
            return Ok(quality);
        }
    }
    failures.sort_by_key(|failure| failure.source);
    Err(failures)
}

fn merge(ip: &str, told: &[Told]) -> Option<IpQuality> {
    let stated = || told.iter().filter_map(|one| one.kind);
    let kind = [IpType::Hosting, IpType::Mobile]
        .into_iter()
        .find(|kind| stated().any(|one| one == *kind))
        .or_else(|| stated().next())
        .or_else(|| {
            let assumed = told.iter().any(|one| one.assumes_residential);
            assumed.then_some(IpType::Residential)
        })?;
    Some(IpQuality {
        ip: ip.to_owned(),
        kind,
        reports: told.iter().map(|one| one.report.clone()).collect(),
        organization: told.iter().find_map(|one| one.organization.clone()),
        asn: told.iter().find_map(|one| one.asn),
    })
}

fn url(source: Source, ip: &str) -> String {
    match source {
        Source::IdentMe => "https://ident.me/json".to_owned(),
        // It serves HTTPS only on its paid plan.
        Source::IpApiCom => {
            format!("http://ip-api.com/json/{ip}?fields=status,isp,org,as,mobile,proxy,hosting")
        }
        Source::IpQuery => format!("https://api.ipquery.io/{ip}?format=json"),
        Source::IpLocate => format!("https://iplocate.io/api/lookup/{ip}"),
        Source::ProxyCheck => format!("https://proxycheck.io/v3/{ip}"),
        Source::IpApiIs => format!("https://api.ipapi.is/?q={ip}"),
    }
}

fn reply_of(source: Source, ip: &str, reply: Result<Reply, ApiError>) -> Result<Told, Why> {
    let reply = reply.map_err(|error| match error.data {
        ErrorData::Rejected {
            reason: Some(why), ..
        } if why == "request_timeout" => Why::Timeout,
        _ => Why::Failed,
    })?;
    match reply.status {
        StatusCode::OK => {}
        StatusCode::TOO_MANY_REQUESTS => return Err(Why::RateLimited),
        _ => return Err(Why::Failed),
    }
    let json: Json = serde_json::from_slice(&reply.body).map_err(|_| Why::Failed)?;
    let told = keys(source).read(source, about(source, ip, &json)?);
    let says_nothing = told.kind.is_none() && !told.assumes_residential && {
        let Report {
            vpn,
            proxy,
            tor,
            abuser,
            ..
        } = told.report;
        [vpn, proxy, tor, abuser] == [None; 4]
    };
    match says_nothing {
        true => Err(Why::NoType),
        false => Ok(told),
    }
}

/// The part of an answer that is about the address.
fn about<'a>(source: Source, ip: &str, json: &'a Json) -> Result<&'a Json, Why> {
    let status = json["status"].as_str();
    let about = match source {
        Source::IdentMe if json["ip"] != ip => return Err(Why::IpMismatch),
        Source::ProxyCheck if status == Some("denied") => return Err(Why::RateLimited),
        Source::ProxyCheck => json
            .get(ip)
            .filter(|_| matches!(status, Some("ok" | "warning"))),
        Source::IpApiCom => (status == Some("success")).then_some(json),
        Source::IpQuery => Some(json).filter(|json| json["risk"].is_object()),
        _ => Some(json),
    };
    about.filter(|json| json.is_object()).ok_or(Why::Failed)
}

/// Where each source has what, as JSON pointers. The first that is there counts.
struct Keys {
    vpn: &'static str,
    proxy: &'static str,
    tor: &'static str,
    /// Either will do.
    abuser: &'static [&'static str],
    hosting: &'static str,
    mobile: &'static str,
    kind: &'static [&'static str],
    organization: &'static [&'static str],
    asn: &'static str,
    assumes_residential: bool,
}

/// An empty pointer is the whole answer, which is no value of any of these.
const NOWHERE: Keys = Keys {
    vpn: "",
    proxy: "",
    tor: "",
    abuser: &[],
    hosting: "",
    mobile: "",
    kind: &[],
    organization: &[],
    asn: "",
    assumes_residential: false,
};

fn keys(source: Source) -> Keys {
    match source {
        Source::IdentMe => Keys {
            kind: &["/type"],
            organization: &["/aso"],
            asn: "/asn",
            ..NOWHERE
        },
        Source::IpApiCom => Keys {
            proxy: "/proxy",
            hosting: "/hosting",
            mobile: "/mobile",
            organization: &["/org", "/isp"],
            asn: "/as",
            assumes_residential: true,
            ..NOWHERE
        },
        Source::IpQuery => Keys {
            vpn: "/risk/is_vpn",
            proxy: "/risk/is_proxy",
            tor: "/risk/is_tor",
            hosting: "/risk/is_datacenter",
            mobile: "/risk/is_mobile",
            organization: &["/isp/org", "/isp/isp"],
            asn: "/isp/asn",
            assumes_residential: true,
            ..NOWHERE
        },
        Source::IpLocate => Keys {
            vpn: "/privacy/is_vpn",
            proxy: "/privacy/is_proxy",
            tor: "/privacy/is_tor",
            abuser: &["/privacy/is_abuser"],
            hosting: "/privacy/is_hosting",
            kind: &["/company/type", "/asn/type"],
            organization: &["/company/name", "/asn/name"],
            asn: "/asn/asn",
            ..NOWHERE
        },
        Source::ProxyCheck => Keys {
            vpn: "/detections/vpn",
            proxy: "/detections/proxy",
            tor: "/detections/tor",
            abuser: &["/detections/compromised", "/detections/scraper"],
            hosting: "/detections/hosting",
            kind: &["/network/type"],
            organization: &["/network/organisation"],
            asn: "/network/asn",
            ..NOWHERE
        },
        Source::IpApiIs => Keys {
            vpn: "/is_vpn",
            proxy: "/is_proxy",
            tor: "/is_tor",
            abuser: &["/is_abuser"],
            hosting: "/is_datacenter",
            mobile: "/is_mobile",
            kind: &["/company/type", "/asn/type"],
            organization: &["/company/name", "/asn/org"],
            asn: "/asn/asn",
            ..NOWHERE
        },
    }
}

impl Keys {
    fn read(&self, source: Source, json: &Json) -> Told {
        let flag = |key: &str| json.pointer(key).and_then(Json::as_bool);
        let text = |key: &&str| json.pointer(key).and_then(Json::as_str);
        let declared = self.kind.iter().filter_map(text).find_map(kind_of);
        let kind = match declared {
            _ if flag(self.hosting) == Some(true) => Some(IpType::Hosting),
            Some(IpType::Hosting) => declared,
            _ if flag(self.mobile) == Some(true) => Some(IpType::Mobile),
            _ => declared,
        };
        let abuse = self.abuser.iter().filter_map(|key| flag(key));
        let mut organizations = self.organization.iter().filter_map(text);
        Told {
            report: Report {
                source,
                vpn: flag(self.vpn),
                proxy: flag(self.proxy),
                tor: flag(self.tor),
                abuser: abuse.reduce(|one, other| one || other),
            },
            kind,
            assumes_residential: self.assumes_residential,
            organization: organizations
                .find(|name| !name.is_empty())
                .map(str::to_owned),
            asn: json.pointer(self.asn).and_then(asn_of),
        }
    }
}

fn kind_of(word: &str) -> Option<IpType> {
    match word {
        "isp" | "Residential" => Some(IpType::Residential),
        "Wireless" => Some(IpType::Mobile),
        "business" | "education" | "government" | "banking" | "Business" => Some(IpType::Business),
        "hosting" | "Hosting" => Some(IpType::Hosting),
        _ => None,
    }
}

/// A number, or the first one in a text such as `AS64500 Example`.
fn asn_of(json: &Json) -> Option<i64> {
    let asn = match json {
        Json::String(text) => text
            .split(|ch: char| !ch.is_ascii_digit())
            .find(|digits| !digits.is_empty())
            .and_then(|digits| digits.parse().ok()),
        _ => json.as_i64(),
    };
    asn.filter(|asn| *asn != 0)
}

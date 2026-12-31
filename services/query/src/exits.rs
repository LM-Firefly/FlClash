use std::time::Duration;

use concord_proto::types::{OutboundIp, OutboundIpParams};
use concord_proto::ApiError;
use serde::Serialize;
use serde_json::Value as Json;

/// Who tells the address a request came from, and where in the answer its country is. The
/// first answers with lines, as `ip=…`.
const SOURCES: [(&str, &str); 8] = [
    ("https://www.cloudflare.com/cdn-cgi/trace", ""),
    ("https://api.ip.sb/geoip", "/country_code"),
    ("https://ipinfo.io/json", "/country"),
    ("https://ipwho.is", "/country_code"),
    ("https://get.geojs.io/v1/ip/geo.json", "/country_code"),
    ("https://api.country.is", "/country"),
    (
        "https://api.ipquery.io/?format=json",
        "/location/country_code",
    ),
    ("https://ident.me/json", "/cc"),
];

/// A healthy source answers within a second; past this the outbound is down.
pub const EXIT_WITHIN: Duration = Duration::from_secs(6);

pub fn asked(proxy: String, reuse: Option<String>) -> OutboundIpParams {
    OutboundIpParams {
        proxy,
        urls: SOURCES.map(|(url, _)| url.to_owned()).to_vec(),
        timeout: Some(EXIT_WITHIN.as_millis() as u64),
        reuse,
    }
}

#[derive(Clone, Serialize)]
#[cfg_attr(
    feature = "schema",
    derive(schemars::JsonSchema),
    schemars(rename = "IpInfo")
)]
#[serde(rename_all = "camelCase")]
pub struct Exit {
    pub ip: String,
    pub country_code: String,
}

#[derive(Serialize)]
pub struct Found {
    pub ip: String,
    pub country: String,
    /// The one it left through, none where that is not known.
    pub node: Option<String>,
    pub delay: i64,
    pub source: String,
}

pub fn exit_of(url: &str, body: &str) -> Option<Exit> {
    let (_, country) = SOURCES.iter().find(|(source, _)| *source == url)?;
    if country.is_empty() {
        let of = |key: &str| {
            let mut fields = body.lines().filter_map(|line| line.split_once('='));
            let field = fields.find(|(name, _)| *name == key);
            field.map(|(_, value)| value.to_owned())
        };
        return Some(Exit {
            ip: of("ip")?,
            country_code: of("loc")?,
        });
    }
    let json: Json = serde_json::from_str(body).ok()?;
    let of = |key: &str| json.pointer(key)?.as_str().map(str::to_owned);
    Some(Exit {
        ip: of("/ip")?,
        country_code: of(country)?,
    })
}

impl Found {
    pub fn of(told: OutboundIp) -> Result<Self, ApiError> {
        let refused = |why: &str| {
            let why = match why {
                "timeout" => "None of the services that tell the address answered in time",
                _ => "None of the services that tell the address could be reached",
            };
            ApiError::rejected_because("refused", why)
        };
        if let Some(why) = &told.error {
            return Err(refused(why));
        }
        let exit = exit_of(&told.url, &told.body).ok_or_else(|| refused("failed"))?;
        Ok(Found {
            ip: exit.ip,
            country: exit.country_code,
            node: told.chains.into_iter().next(),
            delay: told.delay,
            source: told.url,
        })
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::{exit_of, SOURCES};

    #[test]
    fn an_exit_is_read_from_every_source() {
        for (url, country) in SOURCES {
            let body = match country {
                "" => "fl=1\nip=1.1.1.1\nloc=US\n".to_owned(),
                "/location/country_code" => {
                    json!({"ip": "1.1.1.1", "location": {"country_code": "US"}}).to_string()
                }
                field => json!({"ip": "1.1.1.1", &field[1..]: "US"}).to_string(),
            };
            let exit = exit_of(url, &body).unwrap();
            assert_eq!((&*exit.ip, &*exit.country_code), ("1.1.1.1", "US"), "{url}");
            for body in ["", "{}", "ip=1.1.1.1", r#"{"ip": "1.1.1.1"}"#] {
                assert!(exit_of(url, body).is_none(), "{url} {body}");
            }
        }
    }
}

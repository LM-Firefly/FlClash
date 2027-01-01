//! What a subscription's server says about it.

use std::sync::LazyLock;

use concord_config::subscription::SubscriptionInfo;
use hyper::header::CONTENT_DISPOSITION;
use hyper::HeaderMap;
use percent_encoding::percent_decode_str;
use regex::Regex;
use serde_json::{json, Value as Json};

pub(crate) const USERINFO: &str = "subscription-userinfo";

/// The counts of a `subscription-userinfo` header, as the Core reads them; without one each is 0.
pub(super) fn subscription_info(headers: &HeaderMap) -> Json {
    let given = headers.get(USERINFO);
    let info = given.and_then(|given| SubscriptionInfo::read(given.as_bytes()));
    let info = info.unwrap_or_default();
    json!({
        "upload": info.upload,
        "download": info.download,
        "total": info.total,
        "expire": info.expire,
    })
}

/// What a `content-disposition` header names; the encoded name wins.
pub(super) fn file_name(headers: &HeaderMap) -> Option<String> {
    let given = headers.get(CONTENT_DISPOSITION)?.as_bytes();
    let given: String = given.iter().copied().map(char::from).collect();
    let (mut plain, mut encoded) = (None, None);
    for (name, value) in parameters(&given)? {
        match name.as_str() {
            "filename" => plain = value,
            "filename*" => encoded = value,
            _ => {}
        }
    }
    let encoded = encoded
        .as_deref()
        .and_then(|value| value.split("''").nth(1));
    encoded.and_then(decoded).or(plain)
}

/// None for a header that is not whole parameters to its end.
fn parameters(header: &str) -> Option<Vec<(String, Option<String>)>> {
    static KIND: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"^[ \t]*[^ \t;]*[ \t]*;?").expect("a pattern"));
    static PARAMETER: LazyLock<Regex> = LazyLock::new(|| {
        let value = r#""((?:[^"\\]|\\.)*)"|([^ \t;"][^ \t;]*|)"#;
        let parameter =
            format!(r"(?s)^[ \t]*([^ \t=;]*)[ \t]*(?:=[ \t]*(?:{value}))?[ \t]*(?:;|$)");
        Regex::new(&parameter).expect("a pattern")
    });
    static ESCAPE: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"(?s)\\(.)").expect("a pattern"));
    let mut rest = &header[KIND.find(header)?.end()..];
    let mut parameters = vec![];
    while !rest.is_empty() {
        let found = PARAMETER.captures(rest)?;
        let quoted = found
            .get(2)
            .map(|text| ESCAPE.replace_all(text.as_str(), "$1"));
        let value = quoted.or_else(|| Some(found.get(3)?.as_str().into()));
        let name = found[1].to_ascii_lowercase();
        parameters.push((name, value.map(|value| value.into_owned())));
        rest = &rest[found[0].len()..];
    }
    Some(parameters)
}

fn decoded(text: &str) -> Option<String> {
    let mut escapes = text.split('%').skip(1);
    let is_escaped = escapes.all(|rest| {
        let digits = rest.as_bytes().get(..2);
        digits.is_some_and(|digits| digits.iter().all(u8::is_ascii_hexdigit))
    });
    let decoded = percent_decode_str(text).decode_utf8().ok()?;
    (is_escaped && text.is_ascii()).then(|| decoded.into_owned())
}

#[cfg(test)]
mod tests {
    use hyper::header::{HeaderName, HeaderValue};

    use super::*;

    fn headers(name: &'static str, value: &str) -> HeaderMap {
        HeaderMap::from_iter([(
            HeaderName::from_static(name),
            HeaderValue::from_bytes(value.as_bytes()).unwrap(),
        )])
    }

    #[test]
    fn a_file_name_is_read_whole_or_not_at_all() {
        for (given, expected) in [
            (
                r#"attachment; filename="a \"b\".yaml""#,
                Some(r#"a "b".yaml"#),
            ),
            ("attachment; FileName = a.yaml ; size=1", Some("a.yaml")),
            (
                "attachment; filename=\"b\"; filename*=UTF-8''%E9%85%8D%E7%BD%AE.yaml",
                Some("配置.yaml"),
            ),
            ("attachment; filename*=broken; filename=b", Some("b")),
            (
                "attachment; filename*=UTF-8''100%.yaml; filename=b",
                Some("b"),
            ),
            ("attachment; filename*=UTF-8''a%FF.yaml", None),
            ("attachment; filename*=UTF-8''; filename=b", Some("")),
            ("attachment; filename=Clash subscription.yaml", None),
            ("attachment; filename=\"open", None),
            ("attachment; filename", None),
            ("attachment", None),
            ("filename=a.yaml", None),
            ("attachment; filename=é", Some("Ã©")),
        ] {
            let found = file_name(&headers("content-disposition", given));
            assert_eq!(found.as_deref(), expected, "{given}");
        }
        assert_eq!(file_name(&HeaderMap::new()), None);
    }

    #[test]
    fn traffic_counts_are_the_ones_the_core_reads() {
        for (given, expected) in [
            (
                "upload=10; download=20; total=100; expire=200",
                [10, 20, 100, 200],
            ),
            (
                "upload=bad; download=20; total=; expire=Infinity",
                [0, 20, 0, 0],
            ),
            (
                "upload=10;; download; =5; total=100; other=1",
                [10, 0, 100, 0],
            ),
            (
                "Upload=1.5; download=2.4e3; total=1.073741824E10",
                [1, 2400, 10737418240, 0],
            ),
            ("total=99999999999999999999", [0, 0, i64::MAX, 0]),
        ] {
            let [upload, download, total, expire] = expected;
            let expected = json!({
                "upload": upload, "download": download, "total": total, "expire": expire,
            });
            let found = subscription_info(&headers(USERINFO, given));
            assert_eq!(found, expected, "{given}");
        }
    }
}

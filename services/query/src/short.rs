use concord_proto::{ApiError, ErrorData};
use serde_json::{json, Value as Json};

/// Its links as `https://host/…`, for the rest of one can hold a password or a token. Of a scheme
/// that is not the web's even what stands for the host can.
pub fn short(text: &str) -> String {
    let mut shown = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find("://") {
        let (before, link) = (&rest[..at], &rest[at + 3..]);
        let ends = |c: char| c.is_whitespace() || "\"<>`".contains(c);
        let (link, after) = link.split_at(link.find(ends).unwrap_or(link.len()));
        let is_part = |c: char| c.is_ascii_alphanumeric() || "+-.".contains(c);
        let scheme = before.rsplit(|c| !is_part(c)).next().unwrap_or_default();
        shown += before;
        shown += "://";
        shown += &match scheme.to_ascii_lowercase().as_str() {
            "" => link.to_owned(),
            "http" | "https" | "ws" | "wss" | "h3" | "quic" | "tcp" | "tls" | "udp" => place(link),
            _ => "…".to_owned(),
        };
        rest = after;
    }
    shown + rest
}

fn place(link: &str) -> String {
    let end = link.find(['/', '?', '#']).unwrap_or(link.len());
    let host = link[..end].rsplit('@').next().unwrap_or_default();
    match host.len() == link.trim_end_matches('/').len() {
        true => host.to_owned(),
        false => format!("{host}/…"),
    }
}

pub fn shorten(error: ApiError) -> ApiError {
    let data = in_all(json!(error.data));
    ApiError {
        message: short(&error.message),
        data: serde_json::from_value(data).unwrap_or(ErrorData::Internal),
    }
}

pub fn in_all(json: Json) -> Json {
    match json {
        Json::String(text) => short(&text).into(),
        Json::Array(items) => items.into_iter().map(in_all).collect(),
        Json::Object(fields) => {
            let fields = fields.into_iter();
            fields.map(|(name, value)| (name, in_all(value))).collect()
        }
        other => other,
    }
}

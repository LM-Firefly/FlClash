//! The WebDAV password as it is stored, `v1.<nonce>.<text>`. That keeps it from
//! showing in a file someone opens and from no one who means to read it.

use base64::engine::general_purpose::URL_SAFE;
use base64::Engine;
use serde_json::Value as Json;

const MASK: [u8; 16] = [
    0x9d, 0x42, 0xe7, 0x1b, 0x68, 0xb4, 0x35, 0xca, 0x7f, 0x20, 0xd1, 0x56, 0x83, 0xfa, 0x0c, 0xa9,
];

pub(super) fn hidden(value: &Json) -> Option<Json> {
    let text = value.as_str()?;
    let hidden = match parts(text) {
        Some(parts) if revealed(parts).is_some() => text.to_owned(),
        Some(_) => String::new(),
        None => hide(text),
    };
    Some(hidden.into())
}

/// Of a password as the user typed it, which may itself look like a stored one.
pub(crate) fn hide(typed: &str) -> String {
    if typed.is_empty() {
        return String::new();
    }
    let nonce: [u8; 16] = rand::random();
    let masked = masked(typed.as_bytes(), &nonce);
    format!("v1.{}.{}", URL_SAFE.encode(nonce), URL_SAFE.encode(masked))
}

pub(crate) fn shown(stored: &str) -> String {
    match parts(stored) {
        Some(parts) => revealed(parts).unwrap_or_default(),
        None => stored.to_owned(),
    }
}

fn parts(text: &str) -> Option<[&str; 2]> {
    let mut parts = text.strip_prefix("v1.")?.split('.');
    let found = [parts.next()?, parts.next()?];
    parts.next().is_none().then_some(found)
}

fn revealed([nonce, text]: [&str; 2]) -> Option<String> {
    let nonce: [u8; 16] = URL_SAFE.decode(nonce).ok()?.try_into().ok()?;
    let text = URL_SAFE.decode(text).ok()?;
    String::from_utf8(masked(&text, &nonce)).ok()
}

fn masked(text: &[u8], nonce: &[u8; 16]) -> Vec<u8> {
    let mask = nonce.iter().zip(MASK).cycle();
    let masked = text.iter().zip(mask);
    masked
        .map(|(byte, (nonce, mask))| byte ^ nonce ^ mask)
        .collect()
}

use base64::prelude::{Engine, BASE64_STANDARD};
use query::captures::{body, Part, Read};
use serde_json::{from_value, json};

/// A page from `offset`, of a body of `size` bytes where the Core says how many.
fn page(bytes: &[u8], offset: usize, size: impl Into<Option<usize>>, truncated: bool) -> Read {
    let exchange = json!({
        "id": 7, "start": "2026-01-01T00:00:00Z", "duration": 5, "method": "GET",
        "url": "https://h.test/a", "host": "h.test", "path": "/a", "status": 200,
        "status-class": "2xx", "kind": "text", "request-size": 0, "response-size": 4,
        "proto": "HTTP/1.1", "ttfb": 1, "request-header": {}, "response-header": {},
        "actions": [],
    });
    let kept = json!({
        "data": BASE64_STANDARD.encode(bytes), "size": size.into(), "truncated": truncated,
    });
    let (exchange, kept) = (from_value(exchange).unwrap(), from_value(kept).unwrap());
    body(Part::Response, &exchange, kept, offset, false)
}

#[test]
fn only_a_page_that_more_follows_may_end_within_a_character() {
    let cut = "ab\u{4e2d}".as_bytes()[..4].to_vec();
    assert_eq!(page(&cut, 10, 100, false).text.unwrap(), "ab");
    assert_eq!(page(&cut, 10, 14, true).text.unwrap(), "ab");

    let last = page(&cut, 10, 14, false);
    assert!(last.text.is_none() && last.head["binary"] == true);
    assert_eq!(last.head["size"], 14);
}

#[test]
fn a_body_cleared_since_its_first_page_is_not_as_long_as_that() {
    let cleared = page(b"", 40_000, None, true);
    assert_eq!(cleared.head["size"], 0);
    assert_eq!(cleared.head["cut_by_capture"], true);
    assert!(cleared.text.is_none());
    assert_eq!(page(b"text", 0, None, false).head["size"], 4);
}

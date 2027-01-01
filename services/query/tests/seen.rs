use query::seen::{Connection, Connections, Line, Logs, Lookup, Lookups, Rule};
use query::View;
use serde_json::{json, Value as Json};

const LINK: &str = "https://one.test/s3cr3t";

fn connections(search: &str, view: View) -> (usize, Json) {
    let one = Connection {
        id: 1,
        started_at: 1,
        closed_at: None,
        network: "tcp".into(),
        process: None,
        source: "127.0.0.1:1".into(),
        host: Some("two.test".into()),
        ip: None,
        port: 443,
        rule: Some(Rule {
            index: Some(0),
            kind: "RuleSet".into(),
            payload: LINK.into(),
        }),
        chain: vec![LINK.into()],
        upload: 0,
        download: 0,
        error: None,
        blocked: false,
    };
    let of = Connections::of(vec![one], Some(search), None, view);
    (of.total, json!(of.connections))
}

fn lookups(search: &str, view: View) -> (usize, Json) {
    let one = Lookup {
        id: 1,
        time: 1,
        domain: "two.test".into(),
        kind: "TXT".into(),
        initiator: "app".into(),
        upstream: None,
        cached: false,
        answers: vec![LINK.into()],
        delay: 1,
        error: None,
    };
    let of = Lookups::of([one], Some(search), None, view);
    (of.total, json!(of.queries))
}

fn logs(search: &str, view: View) -> (usize, Json) {
    let one = Line {
        level: "info".into(),
        time: 1,
        text: format!("asked {LINK}"),
    };
    let of = Logs::of(true, [one], Some(search), None, view);
    (of.total, json!(of.lines))
}

#[test]
fn what_is_hidden_is_not_found_by_a_search() {
    for (what, found) in [
        ("connections", connections as fn(&str, View) -> _),
        ("lookups", lookups),
        ("logs", logs),
    ] {
        assert_eq!(found("s3cr3t", View::Masked), (0, json!([])), "{what}");
        let (count, shown) = found("one.test", View::Masked);
        assert_eq!(count, 1, "{what}");
        assert!(!shown.to_string().contains("s3cr3t"), "{what}: {shown}");
        let (count, shown) = found("s3cr3t", View::Whole);
        assert_eq!(count, 1, "{what}");
        assert!(shown.to_string().contains(LINK), "{what}: {shown}");
    }
}

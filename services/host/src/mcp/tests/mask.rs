use std::sync::mpsc::channel;
use std::thread::spawn;
use std::time::Duration;

use concord_config::keys::GROUP_T0;
use concord_config::read_document;
use serde_json::Value as Json;

use crate::mask::{masked, section, SHOWN};

const PROFILE: &str = include_str!("../../../tests/mcp_profile.yaml");
const SECRET: &str = "s3cr3t";

const NODES: &str = r#"
profile:
  store-selected: true
  wg: &wg {type: wireguard, ip: 10.0.0.2, public-key: s3cr3t, pre-shared-key: s3cr3t}
  ovpn: &ovpn
    key: |
      s3cr3t
    tls-crypt: s3cr3t
  peers: &peers [{server: a.example, port: 1, pre-shared-key: s3cr3t}]
  opts: &opts {public-key: s3cr3t, short-id: s3cr3t}
  whole: &whole {name: whole, type: snell, server: a.example, port: 1, psk: s3cr3t}
  list: &list [{name: listed, type: sudoku, server: a.example, port: 1, key: s3cr3t}]
template: &ssr {type: ssr, obfs: s3cr3t}
proxies:
  - {name: wg, <<: *wg, server: a.example, port: 1, peers: *peers}
  - {name: ovpn, type: openvpn, <<: [*wg, *ovpn]}
  - {name: hy, <<: *ssr, type: hysteria, server: a.example, port: 1}
  - {name: hy2, <<: {<<: *ssr}, type: hysteria, server: a.example, port: 1}
  - {name: hy3, <<: {type: ssr, obfs: s3cr3t}, type: hysteria, server: a.example, port: 1}
  - {name: vless, type: vless, server: a.example, port: 1, reality-opts: *opts}
  - *whole
proxy-providers:
  sub: {type: inline, payload: *list}
"#;

const LISTENERS: &str = r#"
profile:
  name: &name s3cr3t
  tuic: &tuic {type: tuic, port: 1, users: {s3cr3t: s3cr3t}, ech-key: s3cr3t}
  whole: &whole {name: whole, type: snell, port: 1, psk: s3cr3t}
proxies:
  - {name: n, type: direct, unheard-of: &users {s3cr3t: s3cr3t}}
listeners:
  - {name: tuic, <<: *tuic, listen: 0.0.0.0}
  - {name: named, type: tuic, port: 2, users: {*name : s3cr3t}}
  - {name: users, type: tuic, port: 3, users: *users}
  - *whole
"#;

const PROVIDERS: &str = r#"
profile:
  header: &header header
  sub: &sub {type: http, url: "https://a.example", payload: [{name: n, type: snell, psk: s3cr3t}]}
  all: &all {sub: *sub}
proxy-providers: *all
rule-providers:
  corp: {type: http, behavior: domain, url: "https://a.example", *header : {X-Key: [s3cr3t]}}
"#;

/// Of which more is hidden than has to be.
const UNHEARD_OF: &str = r#"
profile:
  hysteria: &hysteria {type: hysteria, server: a.example, port: 1}
  base: &base
    listeners: [{name: tuic, type: tuic, port: 1, users: {s3cr3t: s3cr3t}}]
    tuic-server: {enable: true, users: {s3cr3t: s3cr3t}}
<<: *base
template: {listeners: [{name: ss, type: shadowsocks, port: 2, users: {s3cr3t: s3cr3t}}]}
proxies:
  - {name: hy, Type: ssr, <<: *hysteria, obfs: s3cr3t}
"#;

const SECTIONS: &str = r#"
global-ua: &secret s3cr3t
profile:
  users: &users ["admin:s3cr3t"]
  tls: &tls {certificate: s3cr3t, private-key: s3cr3t}
  name: &name secret
secret: *secret
authentication: *users
tls: *tls
unheard-of: {<<: *tls, *name : s3cr3t}
"#;

fn read(text: &str) -> Json {
    Json::Object(read_document(text.as_bytes()).unwrap().root)
}

fn schema() -> Json {
    let schema = include_str!("../../../../../concord/schema/config-schema.json");
    serde_json::from_str(schema).unwrap()
}

/// Where the two differ, though the first holds no secret there, or not, though it does.
fn unlike(path: &str, own: &Json, shown: &Json) -> Vec<String> {
    let each = |name: &str, own, shown| unlike(&format!("{path}/{name}"), own, shown);
    match (own, shown) {
        (Json::Object(own), Json::Object(shown)) if own.len() == shown.len() => {
            let pairs = own.iter().zip(shown.values());
            let found = pairs.map(|((name, own), shown)| each(name, own, shown));
            found.flatten().collect()
        }
        (Json::Array(own), Json::Array(shown)) if own.len() == shown.len() => {
            let pairs = own.iter().zip(shown).enumerate();
            let found = pairs.map(|(at, (own, shown))| each(&at.to_string(), own, shown));
            found.flatten().collect()
        }
        _ if (own != shown) == own.to_string().contains(SECRET) => vec![],
        _ => vec![format!("{path}: {own} as {shown}")],
    }
}

#[test]
fn no_secret_of_any_kind_of_node_is_shown_and_nothing_else_is_hidden() {
    let own = read(PROFILE);
    let kinds: Vec<_> = own["proxies"].as_array().unwrap().iter().collect();
    for tier in ["t0", "t1", "t2"] {
        for kind in schema()["proxy-types"][tier].as_array().unwrap() {
            let has = kinds.iter().any(|node| node["type"] == *kind);
            assert!(has, "add a node of {kind} to tests/mcp_profile.yaml");
        }
    }
    for text in [PROFILE.to_owned(), PROFILE.replace('\n', "\r\n")] {
        let shown = masked(&text).unwrap();
        assert!(!shown.contains(SECRET), "{shown}");
        assert_eq!(unlike("", &own, &read(&shown)), [""; 0]);
    }
}

/// A name that no part of the Core reads is a slip.
#[test]
fn what_may_be_shown_are_names_the_core_knows() {
    let sources = [
        include_str!("../../../../../concord/crates/config/src/keys.rs"),
        include_str!("../../../../../concord/crates/config/src/provider.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse/naive.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse/transport.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse/tls.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse/wireguard.rs"),
        include_str!("../../../../../concord/crates/config/src/proxy/parse/trusttunnel.rs"),
        include_str!("../../../../../concord/crates/config/src/listener/parse.rs"),
    ];
    let is_known = |name: &&str| {
        let quoted = format!("\"{name}\"");
        GROUP_T0.contains(name) || sources.iter().any(|source| source.contains(&quoted))
    };
    let unknown: Vec<_> = SHOWN.split(' ').filter(|name| !is_known(name)).collect();
    assert_eq!(unknown, [""; 0]);
}

#[test]
fn what_cannot_be_read_is_not_given() {
    let deep = format!("a: {}", "[".repeat(257));
    for text in [
        "",
        "a: [",
        "- s3cr3t",
        "s3cr3t",
        "a: 1\n---\nsecret: s3cr3t\n",
        "a: *nowhere",
        "a: &a [*a, s3cr3t]",
        &deep,
    ] {
        let why = masked(text).unwrap_err();
        assert!(!why.contains(SECRET), "{text}: {why}");
    }
}

#[test]
fn a_secret_behind_an_alias_is_hidden_where_it_is_written() {
    let text = "dns: {x: &a s3cr3t}\nproxies: [{name: n, type: ss, password: *a}]\n";
    let shown = masked(text).unwrap();
    assert_eq!(shown, text.replace(SECRET, "\"***\""));
    for text in [NODES, LISTENERS, PROVIDERS, SECTIONS] {
        let shown = masked(text).unwrap();
        assert!(!shown.contains(SECRET), "{shown}");
        assert_eq!(unlike("", &read(text), &read(&shown)), [""; 0]);
    }
    read(UNHEARD_OF);
    let shown = masked(UNHEARD_OF).unwrap();
    assert!(!shown.contains(SECRET), "{shown}");
}

#[test]
fn what_merges_one_thing_over_and_over_is_read_soon() {
    for name in ["proxies", "dns", "unheard-of"] {
        let again = |at| format!("  a{at}: &a{at} {{<<: [*a{0}, *a{0}]}}\n", at - 1);
        let merges: String = (1..=50).map(again).collect();
        let text = format!("profile:\n  a0: &a0 {{x: 1}}\n{merges}{name}: [{{<<: *a50}}]\n");
        let (done, waits) = channel();
        spawn(move || done.send(masked(&text)));
        let shown = waits.recv_timeout(Duration::from_secs(20));
        assert!(shown.expect("it takes too long").is_ok());
    }
}

#[test]
fn no_comment_beside_a_block_of_text_is_shown() {
    for head in ["|", ">", "|-", "|+", ">+", "|2"] {
        for body in [
            "",
            "\n",
            "\n\n",
            "\n  text",
            "\n  text\n",
            "\n\n  | text\n\n",
        ] {
            for tail in ["", "# s3cr3t", "mode: rule # s3cr3t"] {
                if !tail.is_empty() && !body.ends_with('\n') {
                    continue;
                }
                let text = format!("global-ua: {head} # s3cr3t{body}{tail}");
                let shown = masked(&text).unwrap();
                assert!(!shown.contains(SECRET), "{text:?} as {shown:?}");
                assert_eq!(read(&shown), read(&text), "{text:?} as {shown:?}");
                let hidden = masked(&text.replace("global-ua", "secret")).unwrap();
                assert!(
                    !hidden.contains("text") && !hidden.contains(SECRET),
                    "{hidden:?}"
                );
                read(&hidden);
            }
        }
    }
}

#[test]
fn nothing_is_left_of_a_link_but_its_host() {
    for (link, shown) in [
        (
            "https://a.example/x?name=HK 01&token=s3cr3t",
            "https://a.example/…",
        ),
        ("https://a.example/<s3cr3t>`s3cr3t", "https://a.example/…"),
        (" https://a.example/x s3cr3t", " https://a.example/…"),
        (
            "https://user:pass s3cr3t@a.example/x",
            "https://a.example/…",
        ),
        ("https://a.example/dns-query#s3cr3t", "https://a.example/…"),
        ("https://a.example/dns-query", "https://a.example/dns-query"),
        ("ss://s3 s3cr3t@a.example:1", "ss://…"),
        (
            "DOMAIN,a.example,https://a.example/s3cr3t b",
            "DOMAIN,a.example,https://a.example/… b",
        ),
    ] {
        let shown_whole = masked(&format!("global-ua: '{link}'")).unwrap();
        assert_eq!(read(&shown_whole)["global-ua"], shown);
    }
}

#[test]
fn a_section_goes_up_to_the_next_one() {
    let text = "a: 1\ndns:\n  enable: true\n\nrules: [MATCH]\n";
    assert_eq!(section(text, "dns").unwrap(), "dns:\n  enable: true\n\n");
    assert_eq!(section(text, "rules").unwrap(), "rules: [MATCH]\n");
    let why = section(text, "tun").unwrap_err();
    assert!(why.contains("a, dns, rules"), "{why}");
    assert_eq!(section(text, "a").unwrap(), "a: 1\n");
    let text = "a: &dns dns\n*dns : {}\nb: 2\n";
    assert_eq!(section(text, "b").unwrap(), "b: 2\n");
}

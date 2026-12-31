use std::sync::Mutex;

use concord_config::{load, read_document, LoadOptions, Profile};
use serde_json::{json, Map, Value as Json};

use super::chain::link;
use super::{config, landings, Landing, LandingFault};
use crate::files::{profile_entries, resolve};
use crate::recipe::{looping, Members, Setup};
use crate::settings::Settings;
use crate::state::State;
use crate::tests::fetch::{profile, App};

struct Made {
    text: Vec<u8>,
    root: Map<String, Json>,
    rules: Vec<String>,
    /// As the Core reads it.
    profile: Profile,
    faults: Vec<[Option<LandingFault>; 2]>,
}

impl Made {
    async fn of(source: &str, own: &Json, links: Json) -> Made {
        let mut row = profile("https://a.example/");
        row["overrides"] = links;
        let app = App::new(&json!({"profiles": [row], "custom_proxies": own}));
        let settings = Settings::read(&json!({}));
        let read = |state: &mut State| Ok(Setup::read(&state.database.conn, settings, Some(1))?);
        let setup = app.state.run(read).await.unwrap();
        let [entry, _] = profile_entries(1);
        let file = resolve(app.home.path(), &entry);
        std::fs::create_dir_all(file.parent().unwrap()).unwrap();
        std::fs::write(file, source).unwrap();
        let recipe = setup.recipe(&app.host, false, setup.source(&app.host, None).unwrap());
        let links = landings(&app.host, &recipe).1.unwrap();
        let last = Mutex::default();
        let text = config(&app.host, &recipe, &last, |files, _| files.text()).1;
        let text = text.unwrap();
        let document = read_document(&text).unwrap();
        let rules = match &document.rules {
            Some(rules) => rules.iter().map(str::to_owned).collect(),
            None => serde_json::from_value(document.root["rules"].clone()).unwrap(),
        };
        Made {
            root: document.root,
            rules,
            profile: load(&text, &LoadOptions::default()).unwrap(),
            text,
            faults: links.iter().map(faults).collect(),
        }
    }

    fn members(&self, group: &str) -> &[String] {
        let mut groups = self.profile.groups.iter();
        &groups.find(|def| def.name == group).unwrap().proxies
    }

    fn dialer(&self, proxy: &str) -> &str {
        let mut proxies = self.profile.proxies.iter();
        let def = proxies.find(|def| def.name == proxy).unwrap();
        &def.common.dialer_proxy
    }
}

fn faults(landing: &Landing) -> [Option<LandingFault>; 2] {
    [landing.front_fault, landing.exit_fault]
}

fn socks(name: &str) -> String {
    format!("{{name: {name}, type: socks5, server: 192.0.2.1, port: 1}}")
}

#[tokio::test]
async fn an_exit_that_would_leave_by_itself_is_refused() {
    let own = json!([{"id": 11, "definition": {"name": "E", "type": "direct"}}]);
    let cut = [[None, Some(LandingFault::CannotFollow)]];
    for kind in ["direct", "dns", "rematch, target-rematch-name: next"] {
        let source = format!(
            "proxies: [{}, {{name: E, type: {kind}}}]\n\
             proxy-groups: [{{name: G, type: select, proxies: [P, E]}}]\nrules: ['MATCH,G']\n",
            socks("P")
        );
        for to in [json!({"name": "E"}), json!({"proxy": 11, "name": "E"})] {
            let made = Made::of(&source, &own, json!({"landing-proxies": {"G": to}})).await;
            assert_eq!(made.rules, ["MATCH,REJECT"], "{kind}");
            assert_eq!(made.faults, cut, "{kind}");
        }
        let links = json!({"dialer-proxies": {"E": {"name": "P"}}});
        let made = Made::of(&source, &own, links).await;
        let refused = json!({"name": "E", "type": "reject"});
        assert_eq!(made.root["proxies"][1], refused, "{kind}");
        assert_eq!(made.faults, cut, "{kind}");
    }
}

#[tokio::test]
async fn a_link_holds_however_the_profile_spells_the_name_key() {
    let source = format!(
        "proxies:\n  - {}\n  - {{Name: E, name: other, type: socks5, server: 192.0.2.2, port: 1}}\n\
         proxy-groups: [{{Name: G, name: H, type: select, proxies: [P]}}]\nrules: ['MATCH,G']\n",
        socks("P")
    );
    let links = json!({"landing-proxies": {"G": {"name": "E"}}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[None; 2]]);
    assert_eq!(made.rules, ["MATCH,G → E"]);
    assert_eq!(made.dialer("G → E"), "G");

    let links = json!({"dialer-proxies": {"E": {"name": "P"}}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[None; 2]]);
    assert_eq!(made.dialer("E"), "P");
}

#[tokio::test]
async fn what_a_link_adds_is_no_target_of_another() {
    let source = format!(
        "proxies: [{}, {}, {}]\n\
         proxy-groups: [{{name: G, type: select, proxies: [P]}}]\nrules: ['MATCH,D']\n",
        socks("P"),
        socks("E"),
        socks("D"),
    );
    let links = json!({
        "landing-proxies": {"G": {"name": "E"}},
        "dialer-proxies": {"D": {"name": "G → E"}},
    });
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[None; 2], [Some(LandingFault::Gone), None]]);
    assert_eq!(made.dialer("D"), "REJECT");
}

#[tokio::test]
async fn what_a_link_adds_joins_no_group() {
    let source = format!(
        "proxies: [{}, {}]\nproxy-groups:\n  - {{name: G, type: select, proxies: [P]}}\n\
         \x20 - {{name: every, type: select, include-all: true}}\nrules: ['MATCH,G']\n",
        socks("P"),
        socks("E"),
    );
    let own = json!([{"id": 11, "definition": {
        "name": "F", "type": "socks5", "server": "192.0.2.3", "port": 1,
    }}]);
    let links = json!({
        "landing-proxies": {"G": {"name": "E"}},
        "dialer-proxies": {"E": {"proxy": 11, "name": "F"}},
    });
    let plain = Made::of(&source, &own, json!({})).await;
    let linked = Made::of(&source, &own, links).await;
    assert_eq!(linked.faults, [[None; 2]; 2]);
    let added = linked.profile.proxies.len() - plain.profile.proxies.len();
    assert_eq!((added, linked.dialer("G → E")), (2, "G"));
    for group in ["GLOBAL", "G", "every"] {
        assert_eq!(linked.members(group), plain.members(group), "{group}");
    }
}

#[tokio::test]
async fn an_exit_whose_name_ends_with_a_space_is_landed_on() {
    let source = format!(
        "proxies: [{}, {}]\nproxy-groups: [{{name: G, type: select, proxies: [P]}}]\n\
         rules: ['DOMAIN,a.example,G', 'MATCH,G']\n",
        socks("P"),
        socks("'E '"),
    );
    let links = json!({"landing-proxies": {"G": {"name": "E "}}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[None; 2]]);
    assert_eq!(made.rules, ["DOMAIN,a.example,G → E", "MATCH,G → E"]);
    assert_eq!(made.dialer("G → E"), "G");
}

#[tokio::test]
async fn a_profile_without_links_is_made_as_ever() {
    let source = format!("proxies: [{}]\nrules: ['MATCH,P']\n", socks("P"));
    let ever = Made::of(&source, &json!([]), json!({})).await;
    let links = json!({"landing-proxies": {}, "dialer-proxies": {}, "proxy-exits": {}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.text, ever.text);
}

#[tokio::test]
async fn a_link_with_a_broken_end_refuses_and_the_rest_loads() {
    let source = format!(
        "proxies: [{}, {}, {{name: U, type: ss, server: 192.0.2.1, port: 1, cipher: aes-128-gcm, \
         password: p, plugin: kcptun}}]\nproxy-groups: [{{name: G, type: select, proxies: [P]}}]\n\
         rules: ['DOMAIN,a.example,P', 'MATCH,G']\n",
        socks("P"),
        socks("E"),
    );
    let own = json!([{"id": 11, "definition": {"name": "X", "type": "no such"}}]);
    for (to, fault) in [
        (json!({"name": "no more"}), LandingFault::Gone),
        (json!({"proxy": 12, "name": "X"}), LandingFault::Deleted),
        (json!({"proxy": 11, "name": "X"}), LandingFault::Unreadable),
        (json!({"name": "U"}), LandingFault::Unreadable),
    ] {
        let links = json!({"landing-proxies": {"G": to}});
        let made = Made::of(&source, &own, links).await;
        assert_eq!(made.faults, [[None, Some(fault)]]);
        assert_eq!(made.rules, ["DOMAIN,a.example,P", "MATCH,REJECT"]);

        let links = json!({"dialer-proxies": {"E": to}});
        let made = Made::of(&source, &own, links).await;
        assert_eq!(made.faults, [[Some(fault), None]]);
        assert_eq!(made.dialer("E"), "REJECT");
    }

    let links = json!({"dialer-proxies": {"U": {"name": "P"}}});
    let made = Made::of(&source, &own, links).await;
    assert_eq!(made.faults, [[None, Some(LandingFault::Unreadable)]]);

    let links = json!({"proxy-exits": {"U": {"name": "E"}}});
    let made = Made::of(&source, &own, links).await;
    assert_eq!(made.faults, [[Some(LandingFault::Unreadable), None]]);
}

#[test]
fn whatever_leads_to_the_group_is_sent_on() {
    let source = "proxies: [{name: E, type: socks5, server: 192.0.2.1, port: 1}]
proxy-groups: [{name: G, type: select, proxies: [E]}]
rules:
  - DOMAIN,a.example,G
  - IP-CIDR,192.0.2.0/24,G,no-resolve
  - AND,((DOMAIN,G),(NETWORK,TCP)),G
  - SUB-RULE,(NETWORK,UDP),G
  - DOMAIN,b.example,DIRECT
  - MATCH,G
sub-rules: {G: ['MATCH,G']}
mitm: {module-policy: {one: G, two: DIRECT}}
";
    let mut document = read_document(source.as_bytes()).unwrap();
    let links = json!({"landings": {"G": {"name": "E"}}, "dialers": {}});
    link(&mut document, &links);
    let rules: Vec<_> = document.rules.as_ref().unwrap().iter().collect();
    let sent = [
        "DOMAIN,a.example,G → E",
        "IP-CIDR,192.0.2.0/24,G → E,no-resolve",
        "AND,((DOMAIN,G),(NETWORK,TCP)),G → E",
        "SUB-RULE,(NETWORK,UDP),G",
        "DOMAIN,b.example,DIRECT",
        "MATCH,G → E",
    ];
    assert_eq!(rules, sent);
    assert_eq!(document.root["sub-rules"], json!({"G": ["MATCH,G → E"]}));
    let policies = json!({"one": "G → E", "two": "DIRECT"});
    assert_eq!(document.root["mitm"]["module-policy"], policies);
}

#[tokio::test]
async fn an_added_name_is_free_and_splits_no_rule() {
    let source = format!(
        "proxies: [{}, {}]\n\
         proxy-groups: [{{name: G, type: select, proxies: [P]}}, {{name: 'G → a b', type: select, proxies: [P]}}]\n\
         rules: ['MATCH,G']\n",
        socks("P"),
        socks("'a,b'"),
    );
    let links = json!({"landing-proxies": {"G": {"name": "a,b"}}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[None; 2]]);
    assert_eq!(made.rules, ["MATCH,G → a b 2"]);
    assert_eq!(made.dialer("G → a b 2"), "G");
}

#[tokio::test]
async fn a_front_that_leads_back_is_cut() {
    let source = format!(
        "proxies: [{}, {{name: P, type: socks5, server: 192.0.2.2, port: 1, dialer-proxy: G}}]\n\
         proxy-groups: [{{name: G, type: select, proxies: [E]}}]\nrules: ['MATCH,E']\n",
        socks("E")
    );
    let links = json!({"dialer-proxies": {"E": {"name": "P"}}});
    let made = Made::of(&source, &json!([]), links).await;
    assert_eq!(made.faults, [[Some(LandingFault::Loops), None]]);
    assert_eq!(made.dialer("E"), "REJECT");
}

#[test]
fn a_dial_loops_through_a_group_or_another_proxy() {
    let (listed, none) = (json!(["E"]), json!([]));
    for (proxies, takes_every_proxy) in [(&listed, false), (&none, true)] {
        let group = Members {
            name: "G",
            proxies,
            takes_every_proxy,
        };
        let dialers = [("E", "P"), ("P", "G")].into();
        assert!(looping(&[group], &dialers).contains("E"));
    }
    let dialers = [("E", "P"), ("P", "E")].into();
    assert!(looping(&[], &dialers).contains("E"));
}

fn home() -> Json {
    json!([{"id": 11, "definition": {
        "name": "L", "type": "socks5", "server": "192.0.2.9", "port": 9, "dialer-proxy": "C",
    }}])
}

fn exits(front: &str) -> Json {
    json!({"proxy-exits": {front: {"proxy": 11, "name": "L"}}})
}

fn server<'a>(made: &'a Made, proxy: &str) -> &'a Json {
    let mut proxies = made.root["proxies"].as_array().unwrap().iter();
    &proxies.find(|def| def["name"] == proxy).unwrap()["server"]
}

#[tokio::test]
async fn an_exit_takes_the_place_of_its_front_wherever_that_is_used() {
    let source = "\
proxies:
  - {name: A, type: socks5, server: 192.0.2.1, port: 1, dialer-proxy: C}
  - {name: B, type: socks5, server: 192.0.2.2, port: 1, dialer-proxy: A}
  - {name: C, type: socks5, server: 192.0.2.3, port: 1}
proxy-providers:
  one: {type: inline, dialer-proxy: A, payload: [{name: N, type: socks5, server: 192.0.2.4, port: 1}]}
  two: {type: inline, override: {dialer-proxy: A}, payload: [{name: M, type: socks5, server: 192.0.2.5, port: 1}]}
proxy-groups:
  - {name: G, type: select, proxies: [B, A]}
  - {name: named, type: select, include-all-proxies: true, filter: ^A}
dns: {enable: true, nameserver: ['https://192.0.2.53/dns-query#A']}
rules: ['DOMAIN,a.example,A', 'MATCH,G']
";
    let plain = Made::of(source, &home(), json!({})).await;
    let made = Made::of(source, &home(), exits("A")).await;
    assert_eq!(made.faults, [[None; 2]]);
    let proxies = made.root["proxies"].as_array().unwrap();
    let names: Vec<_> = proxies.iter().map(|def| &def["name"]).collect();
    assert_eq!(names, ["A", "B", "C", "A (via)"]);
    assert_eq!(server(&made, "A"), "192.0.2.9");
    assert_eq!(server(&made, "A (via)"), "192.0.2.1");
    for (proxy, dialer) in [
        ("A", "A (via)"),
        ("A (via)", "C"),
        ("B", "A (via)"),
        ("C", ""),
    ] {
        assert_eq!(made.dialer(proxy), dialer, "{proxy}");
    }
    let providers = &made.root["proxy-providers"];
    assert_eq!(providers["one"]["dialer-proxy"], "A (via)");
    assert_eq!(providers["two"]["override"]["dialer-proxy"], "A (via)");
    for group in ["GLOBAL", "G", "named"] {
        assert_eq!(made.members(group), plain.members(group), "{group}");
    }
    assert_eq!(made.members("named"), ["A"]);
    assert_eq!(made.rules, plain.rules);
    assert_eq!(made.root["dns"], plain.root["dns"]);
}

#[tokio::test]
async fn a_front_whose_exit_is_no_more_refuses_and_still_carries_the_rest() {
    let source = "\
proxies:
  - {name: A, type: socks5, server: 192.0.2.1, port: 1}
  - {name: B, type: socks5, server: 192.0.2.2, port: 1, dialer-proxy: A}
rules: ['MATCH,A']
";
    let made = Made::of(source, &json!([]), exits("A")).await;
    assert_eq!(made.faults, [[None, Some(LandingFault::Deleted)]]);
    let refused = json!({"name": "A", "type": "reject"});
    assert_eq!(made.root["proxies"][0], refused);
    assert_eq!(made.dialer("B"), "A (via)");

    let ever = Made::of(source, &home(), json!({})).await;
    let made = Made::of(source, &home(), exits("gone")).await;
    assert_eq!(made.faults, [[Some(LandingFault::Gone), None]]);
    assert_eq!(made.text, ever.text);
}

#[tokio::test]
async fn a_front_moves_to_a_name_that_is_free() {
    let source = format!(
        "proxies: [{}, {}]\nrules: ['MATCH,A']\n",
        socks("A"),
        socks("A (via)")
    );
    let made = Made::of(&source, &home(), exits("A")).await;
    assert_eq!(made.dialer("A"), "A (via) 2");
    assert_eq!(server(&made, "A (via) 2"), "192.0.2.1");
}

#[tokio::test]
async fn a_front_set_for_a_proxy_that_moved_stays_with_it_and_a_loop_is_cut() {
    let source = "\
proxies:
  - {name: A, type: socks5, server: 192.0.2.1, port: 1}
  - {name: B, type: socks5, server: 192.0.2.2, port: 1}
  - {name: P, type: socks5, server: 192.0.2.3, port: 1, dialer-proxy: A}
rules: ['MATCH,A']
";
    let links = |front: &str| {
        let mut links = exits("A");
        links["dialer-proxies"] = json!({"A": {"name": front}});
        links
    };
    let made = Made::of(source, &home(), links("B")).await;
    assert_eq!(made.faults, [[None; 2]; 2]);
    assert_eq!([made.dialer("A"), made.dialer("A (via)")], ["A (via)", "B"]);

    let made = Made::of(source, &home(), links("P")).await;
    assert_eq!(made.faults[0], [Some(LandingFault::Loops), None]);
    assert_eq!(made.dialer("A (via)"), "REJECT");
}

#[tokio::test]
async fn a_replaced_proxy_joins_the_groups_it_joined_before() {
    let own = |standalone: &str| {
        let definition = format!(
            r#"{{"name": "L", "type": "socks5", "server": "192.0.2.9", "port": 9{standalone}}}"#
        );
        let definition: Json = serde_json::from_str(&definition).unwrap();
        json!([{"id": 11, "definition": definition}])
    };
    for (front, own, joins) in [
        (", standalone: true", own(""), false),
        ("", own(r#", "standalone": true"#), true),
        (", standalone: true", json!([]), false),
        ("", json!([]), true),
    ] {
        let source = format!(
            "proxies:\n  - {{name: A, type: socks5, server: 192.0.2.1, port: 1{front}}}\n  - {}\n\
             proxy-groups: [{{name: every, type: select, include-all-proxies: true}}]\nrules: ['MATCH,A']\n",
            socks("B")
        );
        let plain = Made::of(&source, &own, json!({})).await;
        let made = Made::of(&source, &own, exits("A")).await;
        for group in ["GLOBAL", "every"] {
            let members = made.members(group);
            assert_eq!(members, plain.members(group), "{front} {own} {group}");
            assert_eq!(
                members.contains(&"A".to_owned()),
                joins,
                "{front} {own} {group}"
            );
        }
    }
}

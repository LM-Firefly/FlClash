use std::fs;

use serde_json::{json, Value as Json};

use super::fetch::App;

use crate::files::{module_entry, resolve};
use crate::recipe::vpn;
use crate::settings::Settings;

const PRIVATE: [&str; 11] = [
    "0.0.0.0/8",
    "10.0.0.0/8",
    "127.0.0.0/8",
    "169.254.0.0/16",
    "172.16.0.0/12",
    "192.168.0.0/16",
    "224.0.0.0/4",
    "255.255.255.255/32",
    "fc00::/7",
    "fe80::/10",
    "ff00::/8",
];

/// What the app sets, over its defaults.
fn settings(tun: Json, network: Json) -> Settings {
    let mut network = network;
    let private = network.get("bypassPrivateRoute").cloned();
    network["bypassPrivateRoute"] = private.unwrap_or_else(|| false.into());
    let vpn = json!({"enable": true, "systemProxy": true, "ipv6": true});
    Settings::read(&json!({
        "patchClashConfig": {"tun": tun}, "networkProps": network, "vpnProps": vpn,
    }))
}

/// The module that asks for `network`.
fn module(network: &Json) -> String {
    let mut text = "[General]\n".to_owned();
    let list = |of: &Json| {
        let items = of.as_array().into_iter().flatten();
        items
            .filter_map(Json::as_str)
            .collect::<Vec<_>>()
            .join(", ")
    };
    if network["routeAddress"].is_array() {
        text += &format!("tun-included-routes = {}\n", list(&network["routeAddress"]));
    }
    for (name, key) in [
        ("routeExcludeAddress", "tun-excluded-routes"),
        ("bypassDomain", "skip-proxy"),
    ] {
        let edit = &network[name];
        if edit["replace"] == true {
            text += &format!("{key} = {}\n", list(&edit["before"]));
        } else if edit.is_object() {
            text += &format!("{key} = %INSERT% {}\n", list(&edit["before"]));
        }
        if edit.is_object() {
            text += &format!("{key} = %APPEND% {}\n", list(&edit["after"]));
        }
    }
    text
}

/// `networks` are what the enabled modules change.
async fn options(settings: &Settings, networks: &[Json], developer_build: bool) -> Json {
    options_with(settings, networks, &[], developer_build).await
}

async fn options_with(
    settings: &Settings,
    networks: &[Json],
    fake_ip: &[String],
    developer_build: bool,
) -> Json {
    let app = App::new(&json!({}));
    let mut host = app.host.clone();
    host.developer_build = developer_build;
    let mut rows = vec![];
    for (id, network) in networks.iter().enumerate() {
        let file = resolve(app.home.path(), &module_entry(id as i64));
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&file, module(network)).unwrap();
        rows.push(json!({"id": id, "name": "", "enabled": 1, "accepted": 1, "resources": {}}));
    }
    let mut warnings = vec![];
    let made = vpn::options(&host, settings, &rows, fake_ip, &mut warnings);
    assert!(warnings.is_empty(), "{warnings:?}");
    made
}

async fn routes(tun: Json, bypass_private: bool, networks: &[Json]) -> Json {
    let settings = settings(tun, json!({"bypassPrivateRoute": bypass_private}));
    options(&settings, networks, false).await["tunnel"]["routes"].take()
}

#[tokio::test]
async fn the_vpn_takes_what_is_included_and_not_excluded() {
    let but_ten = json!([
        "0.0.0.0/5",
        "8.0.0.0/7",
        "11.0.0.0/8",
        "12.0.0.0/6",
        "16.0.0.0/4",
        "32.0.0.0/3",
        "64.0.0.0/2",
        "128.0.0.0/1",
        "::/0",
    ]);
    let all = json!(["0.0.0.0/0", "::/0"]);
    for (included, excluded, expected) in [
        (json!([]), json!([]), all.clone()),
        (json!([]), json!(["10.0.0.0/8"]), but_ten),
        (json!([]), all, json!([])),
        (json!([]), json!(["0.0.0.0/0"]), json!(["::/0"])),
        (
            json!(["10.0.0.0/8", "bad", "10.1.0.0/16"]),
            json!([]),
            json!(["10.0.0.0/8", "::/0"]),
        ),
        (
            json!(["192.0.2.0/31", "2001:db8::/127"]),
            json!(["192.0.2.0/32", "2001:db8::1/128"]),
            json!(["192.0.2.1/32", "2001:db8::/128"]),
        ),
    ] {
        let tun = json!({"route-address": included, "route-exclude-address": excluded});
        assert_eq!(routes(tun.clone(), false, &[]).await, expected, "{tun}");
    }
}

#[tokio::test]
async fn private_networks_stay_out_of_the_vpn_and_nothing_else_does() {
    let taken = routes(json!({}), true, &[]).await;
    assert_eq!(taken.as_array().unwrap().len(), 82);
    let tun = json!({"route-exclude-address": taken});
    assert_eq!(routes(tun, false, &[]).await, json!(PRIVATE));

    let tun = json!({"route-address": ["192.168.1.0/24"]});
    let taken = routes(tun, true, &[]).await;
    let mut taken = taken.as_array().unwrap().iter();
    assert!(taken.all(|route| route.as_str().unwrap().contains(':')));
}

#[tokio::test]
async fn fake_addresses_go_into_the_vpn_unless_the_user_or_a_module_excludes_them() {
    let routed = async |tun: Json, networks: &[Json], fake_ip: &[&str]| {
        let settings = settings(tun, json!({"bypassPrivateRoute": true}));
        let fake_ip: Vec<_> = fake_ip.iter().map(|range| range.to_string()).collect();
        options_with(&settings, networks, &fake_ip, false).await["tunnel"]["routes"].take()
    };
    let private_but = |edits: &[(&str, &str)]| {
        let edited = PRIVATE.map(|range| {
            let edit = edits.iter().find(|(whole, _)| *whole == range);
            edit.map_or(range, |(_, left)| left)
        });
        json!(edited)
    };
    for (fake_ip, bypassed) in [
        (vec!["198.18.0.1/16", ""], json!(PRIVATE)),
        (
            vec!["198.18.0.1/16", "fc00::1/8"],
            private_but(&[("fc00::/7", "fd00::/8")]),
        ),
        (
            vec!["10.0.0.1/9", "fd00::1/8"],
            private_but(&[("10.0.0.0/8", "10.128.0.0/9"), ("fc00::/7", "fc00::/8")]),
        ),
    ] {
        let taken = routed(json!({}), &[], &fake_ip).await;
        let tun = json!({"route-exclude-address": taken});
        assert_eq!(routes(tun, false, &[]).await, bypassed, "{fake_ip:?}");
    }

    let own = json!({"route-exclude-address": ["fc00::/7"]});
    let replaced = json!({"replace": true, "before": ["fc00::/7"], "after": []});
    let module = [json!({"routeExcludeAddress": replaced})];
    for (tun, networks) in [(own, &[][..]), (json!({}), &module[..])] {
        let whole = routed(tun.clone(), networks, &[]).await;
        assert_eq!(routed(tun, networks, &["fc00::1/8"]).await, whole);
    }
}

#[tokio::test]
async fn a_module_changes_the_routes_and_the_bypassed_domains() {
    let edit = |replace: bool, before: &[&str], after: &[&str]| json!({"replace": replace, "before": before, "after": after});
    let own = json!({"route-exclude-address": ["192.0.2.0/24"]});
    let excluded = |list: &[&str]| json!({"route-exclude-address": list});
    let with_private = |more: &[&str]| excluded(&[&["192.0.2.0/24"], &PRIVATE[..], more].concat());
    for (change, same_as) in [
        (json!(null), with_private(&[])),
        (
            edit(false, &[], &["198.51.100.0/24"]),
            with_private(&["198.51.100.0/24"]),
        ),
        (
            edit(true, &["198.51.100.0/24"], &[]),
            excluded(&["198.51.100.0/24"]),
        ),
        (edit(true, &[], &[]), with_private(&[])),
    ] {
        let module = [json!({"routeExcludeAddress": change})];
        let found = routes(own.clone(), true, &module).await;
        assert_eq!(found, routes(same_as, false, &[]).await, "{change}");
    }

    let more = [json!({"routeAddress": ["172.16.0.0/12"]})];
    let all = json!(["0.0.0.0/0", "::/0"]);
    assert_eq!(routes(json!({}), false, &more).await, all);
    let tun = json!({"route-address": ["192.168.0.0/16"]});
    let both = json!(["172.16.0.0/12", "192.168.0.0/16", "::/0"]);
    assert_eq!(routes(tun, false, &more).await, both);

    let settings = settings(json!({}), json!({"bypassDomain": ["localhost"]}));
    let modules = [
        json!({"bypassDomain": edit(false, &["first.test"], &[])}),
        json!({"bypassDomain": edit(false, &[], &["last.test"])}),
    ];
    let made = options(&settings, &modules, false).await;
    let expected = json!(["first.test", "localhost", "last.test"]);
    assert_eq!(made["bypassDomain"], expected);
}

#[tokio::test]
async fn a_proxy_that_asks_for_a_login_is_not_made_the_systems() {
    for (network, developer_build, vpn, proxy) in [
        (json!({}), false, true, true),
        (json!({}), true, false, false),
        (
            json!({"authentication": {"enable": true, "username": "user", "password": "pass"}}),
            false,
            true,
            false,
        ),
        (
            json!({"authentication": {"enable": false, "username": "user", "password": "pass"}}),
            false,
            true,
            true,
        ),
    ] {
        let made = options(&settings(json!({}), network.clone()), &[], developer_build).await;
        let found = (&made["enable"], &made["systemProxy"]);
        assert_eq!(found, (&json!(vpn), &json!(proxy)), "{network}");
    }
}

/// The Kotlin tests read the same sample.
#[tokio::test]
async fn the_options_are_named_as_the_service_reads_them() {
    let made = options(&settings(json!({}), json!({})), &[], false).await;
    let sample = include_str!("../../../../test/fixtures/vpn_options.json");
    let sample: Json = serde_json::from_str(sample).unwrap();
    let named = |options: &Json| {
        let mut names: Vec<_> = options.as_object().unwrap().keys().cloned().collect();
        names.sort();
        names
    };
    assert_eq!(named(&made), named(&sample));
    assert_eq!(named(&made["tunnel"]), named(&sample["tunnel"]));
}

/// What Dart and Kotlin worked out before the host did. A number is that many blocks.
#[test]
fn the_tunnel_is_what_the_app_and_the_service_made_of_the_settings() {
    let cases = include_str!("../../../../test/fixtures/tunnel_network.json");
    let cases: Vec<Json> = serde_json::from_str(cases).unwrap();
    let written_out = |routes: &Json| -> Vec<String> {
        let routes = routes.as_array().unwrap().iter();
        routes
            .flat_map(|route| match route.as_u64() {
                Some(count) => (0..count)
                    .map(|at| format!("10.{}.{}.0/24", at >> 8, at & 255))
                    .collect(),
                None => vec![route.as_str().unwrap().to_owned()],
            })
            .collect()
    };
    for case in cases {
        let routes = written_out(&case["routes"]);
        // IPv6 that is routed but off is the next test's.
        let is_refused =
            case["vpn"]["ipv6"] != true && routes.iter().any(|route| route.contains(':'));
        let refusing = ["ios", "ohos"].into_iter().filter(|_| !is_refused);
        for os in ["android"].into_iter().chain(refusing) {
            let mut expected = case["tunnel"].clone();
            match case.get("ohos").filter(|_| os == "ohos") {
                Some(own) if own.get("refused").is_some() => expected = own.clone(),
                Some(own) => {
                    let own = own.as_object().unwrap().clone();
                    expected.as_object_mut().unwrap().extend(own);
                }
                None => {}
            }
            if expected.get("routes").is_some() {
                expected["routes"] = written_out(&expected["routes"]).into();
            }
            let made = vpn::tunnel(&case["vpn"], &case["tun"], routes.clone(), os);
            assert_eq!(made, expected, "{} on {os}", case["name"]);
        }
    }
}

#[tokio::test]
async fn an_ios_or_ohos_vpn_without_ipv6_takes_it_to_refuse_it() {
    let whole = json!(["0.0.0.0/0", "::/0"]);
    let v4 = json!(["198.18.0.1/30"]);
    for (os, tun, routes, refuses) in [
        ("ios", json!({}), whole.clone(), true),
        ("ohos", json!({}), whole, true),
        (
            "ohos",
            json!({"route-address": ["192.0.2.0/24"]}),
            json!(["192.0.2.0/24"]),
            false,
        ),
        (
            "ios",
            json!({"route-exclude-address": ["8000::/1"]}),
            json!(["0.0.0.0/0", "::/1"]),
            true,
        ),
        (
            "ios",
            json!({"route-address": ["192.0.2.0/24"]}),
            json!(["192.0.2.0/24"]),
            false,
        ),
        ("android", json!({}), json!(["0.0.0.0/0"]), false),
    ] {
        let settings = Settings::read(&json!({
            "patchClashConfig": {"tun": tun},
            "networkProps": {"bypassPrivateRoute": false},
            "vpnProps": {"enable": true, "ipv6": false, "inet6Address": "unusable"},
        }));
        let mut host = App::new(&json!({})).host.clone();
        host.os = os.into();
        let made = vpn::options(&host, &settings, &[], &[], &mut vec![]);
        let made = &made["tunnel"];
        let mut addresses = v4.clone();
        if refuses {
            let list = addresses.as_array_mut().unwrap();
            list.push("fdfe:dcba:9876::1/126".into());
        }
        assert_eq!(made["routes"], routes, "{os} {tun}");
        assert_eq!(made["addresses"], addresses, "{os} {tun}");
        assert_eq!(made["dns"], json!(["198.18.0.2"]), "{os} {tun}");
        assert_eq!(made["refuseIpv6"] == true, refuses, "{os} {tun}");
    }
}

#[test]
fn an_ohos_vpn_starts_without_ipv6_where_its_routes_are_too_many() {
    for (others, refuses) in [(1022, true), (1023, false), (1024, false)] {
        let mut routes = vec!["192.0.2.0/24".to_owned(); others];
        routes.push("::/0".into());
        let made = vpn::tunnel(&json!({"ipv6": false}), &json!({}), routes, "ohos");
        assert_eq!(made["refused"], Json::Null, "{others}");
        assert_eq!(made["refuseIpv6"] == true, refuses, "{others}");
        let count = others + usize::from(refuses);
        assert_eq!(made["routes"].as_array().unwrap().len(), count);
    }
}

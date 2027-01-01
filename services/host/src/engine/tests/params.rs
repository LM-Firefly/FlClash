use concord_proto::types::{ConfigPatchParams, HostSettings, Options, TailscaleInbound};
use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::{json, Value as Json};

use crate::engine::params::Params;
use crate::settings::{former, Settings};
use crate::tests::golden;

/// As a Core reads it, so a default that one side leaves out is no difference.
fn read<T: DeserializeOwned + Serialize>(sent: impl Serialize) -> Json {
    let sent = serde_json::to_value(sent).unwrap();
    let read = serde_json::from_value::<T>(sent.clone());
    let read = read.unwrap_or_else(|error| panic!("{error}: {sent}"));
    serde_json::to_value(read).unwrap()
}

#[test]
fn the_core_is_told_what_dart_tells_it() {
    for case in golden("params").as_array().unwrap() {
        let name = &case["name"];
        // As stored settings are read when they are opened.
        let stored = case["config"].as_object().unwrap().clone();
        let settings = Settings::read(&former::renamed(stored).into());
        let params = Params {
            settings: &settings,
            credential: "credential",
            developer_build: case["developer_build"] == true,
        };
        let tun_allowed = case["tun_allowed"] == true;
        let expected = &case["params"];
        assert_eq!(
            read::<Options>(params.options()),
            read::<Options>(&expected["options"]),
            "{name}"
        );
        assert_eq!(
            read::<HostSettings>(params.host()),
            read::<HostSettings>(&expected["host"]),
            "{name}"
        );
        assert_eq!(
            read::<TailscaleInbound>(params.tailscale_inbound(&[])),
            read::<TailscaleInbound>(&expected["tailscaleInbound"]),
            "{name}"
        );
        for (found, expected) in [
            (params.patch(tun_allowed), &expected["patch"]),
            (params.unchanged(), &expected["unchanged"]),
        ] {
            let (found, expected) = (
                read::<ConfigPatchParams>(found),
                read::<ConfigPatchParams>(expected),
            );
            assert_eq!(found, expected, "{name}");
        }
    }
}

#[test]
fn a_controller_no_page_may_read_is_told_so() {
    for allowed in [true, false] {
        let config = json!({"patchClashConfig": {"external-controller-cors": allowed}});
        let settings = Settings::read(&config);
        let params = Params {
            settings: &settings,
            credential: "credential",
            developer_build: false,
        };
        let origins = if allowed { json!(["*"]) } else { json!([]) };
        let expected = json!({"allowOrigins": origins, "allowPrivateNetwork": allowed});
        for sent in [json!(params.host()), json!(params.patch(true))] {
            assert_eq!(sent["externalControllerCors"], expected);
        }
    }
}

#[test]
fn peers_reach_mcp_only_while_the_user_lets_them_and_never_twice() {
    let on = json!({
        "tailscale": {"enable": true, "inbound": {"tcp": [22], "udp": [53]}},
        "mcp": {"enable": true, "allowTailscale": true, "port": 9191},
        "patchClashConfig": {"mixed-port": 7890, "secret": "s"},
    });
    let open = "127.0.0.1:9090";
    for (path, value, held, tcp) in [
        ("/mcp/port", json!(9191), 0, json!([22, 9191])),
        ("/mcp/port", json!(9292), 0, json!([22, 9292])),
        ("/mcp/enable", json!(false), 0, json!([22])),
        ("/mcp/allowTailscale", json!(false), 0, json!([22])),
        ("/tailscale/enable", json!(false), 0, json!([])),
        ("/tailscale/inbound/tcp", json!([9191]), 0, json!([9191])),
        ("/patchClashConfig/mixed-port", json!(9191), 0, json!([22])),
        ("/mcp/port", json!(9191), 9191, json!([22])),
        ("/mcp/port", json!(9090), 0, json!([22, 9090])),
        (
            "/patchClashConfig/external-controller",
            json!(open),
            9090,
            json!([22, 9191]),
        ),
    ] {
        let mut config = on.clone();
        let (group, name) = path[1..].split_once('/').unwrap();
        match name.split_once('/') {
            Some((name, inner)) => config[group][name][inner] = value.clone(),
            None => config[group][name] = value.clone(),
        }
        let settings = Settings::read(&config);
        let table = |developer_build| {
            let params = Params {
                settings: &settings,
                credential: "",
                developer_build,
            };
            json!(params.tailscale_inbound(&[held]))["tcp"].clone()
        };
        assert_eq!(table(false), tcp, "{path} {value} {held}");
        assert_eq!(table(true), json!([]), "{path} {value} {held}");
    }

    let mut config = on;
    config["mcp"]["port"] = 9090.into();
    config["patchClashConfig"]["external-controller"] = open.into();
    let params = Params {
        settings: &Settings::read(&config),
        credential: "",
        developer_build: false,
    };
    assert_eq!(params.tailscale_inbound(&[]).tcp, [22]);
}

//! What the Core that runs tells, and what it was told to do.

use serde_json::{from_str, Value as Json};

use super::{bytes, chain, lines, list, text};

pub fn mode(of: &Json) -> String {
    text(&of["mode"]).into()
}

pub fn set_mode(of: &Json) -> String {
    let mode = text(&of["mode"]);
    match of["in_effect"] == true {
        true => format!("Now in {mode} mode."),
        false => format!("Saved {mode} mode."),
    }
}

fn exchange(of: &Json) -> String {
    let error = of["error"].as_str().map(|error| format!("  ({error})"));
    format!(
        "{:<3} {:>10} {:>6} ms  {} {}{}",
        of["status"].to_string(),
        bytes(&of["response_size"]),
        of["duration"].to_string(),
        text(&of["method"]),
        text(&of["url"]),
        error.unwrap_or_default(),
    )
}

pub fn captures(of: &Json) -> String {
    lines(&of["captures"], |one| {
        format!("{:<7} {}", one["id"].to_string(), exchange(one))
    })
}

fn header(of: &Json) -> String {
    let fields = of.as_object().into_iter().flatten();
    let fields = fields.flat_map(|(name, values)| {
        let values = list(values).iter();
        values.map(move |value| format!("  {name}: {}", text(value)))
    });
    fields.collect::<Vec<_>>().join("\n")
}

pub fn capture(of: &Json) -> String {
    let more: Json = from_str(text(&of["text"])).unwrap_or_default();
    let route = &more["route"];
    let mut route_chain = list(&route["chains"]).to_vec();
    route_chain.reverse();
    let route_rule = [&route["rule"], &route["rule_payload"]].map(text);
    let mut shown = vec![exchange(of)];
    for (title, said) in [
        ("Started:  ", text(&of["started"])),
        ("Protocol: ", text(&of["proto"])),
        ("App:      ", text(&of["app"])),
        ("Asked for:", text(&more["original_url"])),
        ("Rule:     ", route_rule.join(",").trim_matches(',')),
        ("Route:    ", &chain(&route_chain.into())),
    ] {
        if !said.is_empty() {
            shown.push(format!("{title} {said}"));
        }
    }
    let actions = lines(&more["actions"], |action| {
        let words = ["kind", "phase", "module", "detail"].map(|name| text(&action[name]));
        let words = words.into_iter().filter(|word| !word.is_empty());
        format!("  {}", words.collect::<Vec<_>>().join("  "))
    });
    for (title, body) in [
        ("Changed by", actions),
        ("Request", header(&more["request_header"])),
        ("Response", header(&more["response_header"])),
    ] {
        if !body.is_empty() {
            shown.push(format!("\n{title}\n{body}"));
        }
    }
    shown.join("\n")
}

pub fn switched_capture(of: &Json) -> String {
    turned("the capture", of["capturing"] == true, of)
}

pub fn tun(of: &Json) -> String {
    let state = text(&of["tun"]);
    match of["tun_error"]["message"].as_str() {
        Some(why) if !why.is_empty() => format!("{state}: {why}"),
        _ => state.into(),
    }
}

pub fn system_proxy(of: &Json) -> String {
    text(&of["system_proxy"]).into()
}

pub fn turned_tun(of: &Json) -> String {
    turned("TUN", of["tun"] == "on", of)
}

pub fn turned_system_proxy(of: &Json) -> String {
    turned("the system proxy", of["system_proxy"] == "on", of)
}

pub fn turned_core_logs(of: &Json) -> String {
    turned("the log of the core", of["core_logs"] == true, of)
}

fn turned(what: &str, is_on: bool, of: &Json) -> String {
    let state = if is_on { "on" } else { "off" };
    match of["in_effect"] == true {
        true => {
            let (first, rest) = what.split_at(1);
            format!("{}{rest} is {state}.", first.to_uppercase())
        }
        false => format!("Saved {what} as {state}."),
    }
}

pub fn closed(of: &Json) -> String {
    let closed = match of["closed"].as_u64() {
        Some(1) => "Closed 1 connection.".into(),
        Some(count) => format!("Closed {count} connections."),
        None => String::new(),
    };
    let not_open: Vec<_> = list(&of["not_open"]).iter().map(Json::to_string).collect();
    match not_open.is_empty() {
        true => closed,
        false => format!("{closed}\nNot open: {}", not_open.join(", ")),
    }
}

pub fn exit_ip(of: &Json) -> String {
    let node = of["node"].as_str();
    let node = node.map_or_else(String::new, |node| format!("  {node}"));
    format!(
        "{}  {}  {} ms{node}",
        text(&of["ip"]),
        text(&of["country"]),
        of["delay"],
    )
}

pub fn answers(of: &Json) -> String {
    let answers = lines(&of["answers"], |answer| {
        format!(
            "{:<6} {:>6}  {}  {}",
            text(&answer["type"]),
            answer["ttl"].to_string(),
            text(&answer["name"]),
            text(&answer["data"]),
        )
    });
    match text(&of["rcode"]) {
        "NOERROR" if answers.is_empty() => "No records of this type.".into(),
        "NOERROR" => answers,
        rcode if answers.is_empty() => rcode.into(),
        rcode => format!("{rcode}\n{answers}"),
    }
}

pub fn tailnet(of: &Json) -> String {
    let device = |peer: &Json| {
        let addrs: Vec<_> = list(&peer["addrs"]).iter().map(text).collect();
        format!("{}  {}", text(&peer["name"]), addrs.join(", "))
    };
    let mut shown = vec![format!("State:      {}", text(&of["state"]))];
    for (title, said) in [
        ("Problem:   ", text(&of["error"])),
        ("Log in at: ", text(&of["login"]["url"])),
        ("No link:   ", text(&of["login"]["error"])),
        ("Network:   ", text(&of["name"])),
    ] {
        if !said.is_empty() {
            shown.push(format!("{title} {said}"));
        }
    }
    if of["own"].is_object() {
        shown.push(format!("This one:   {}", device(&of["own"])));
    }
    let peers = lines(&of["peers"], |peer| {
        let state = match (peer["online"] == true, peer["id"] == of["exit_node"]) {
            (_, true) => "exit",
            (true, _) => "online",
            _ => "-",
        };
        format!("  {state:<7} {}", device(peer))
    });
    if !peers.is_empty() {
        shown.push(format!("\nDevices\n{peers}"));
    }
    shown.join("\n")
}

pub fn cleared(_: &Json) -> String {
    "Cleared the DNS cache.".into()
}

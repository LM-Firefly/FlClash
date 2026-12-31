//! The answers of the host in plain text. Names come last in a line, for what
//! they are written in may not line up.

pub mod live;
pub mod stored;

use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::{json, Value as Json};

/// Names and logs come from outside and are not to steer the terminal.
pub fn harmless(text: &str) -> String {
    let stays = |char: &char| !char.is_control() || matches!(char, '\n' | '\t');
    text.chars().filter(stays).collect()
}

/// The controls JSON itself lets through are escaped, which changes no value.
pub fn json(value: &Json) -> String {
    let mut json = String::new();
    for char in format!("{value:#}").chars() {
        match char.is_control() && char != '\n' {
            true => json += &format!("\\u{:04x}", char as u32),
            false => json.push(char),
        }
    }
    json
}

fn text(value: &Json) -> &str {
    value.as_str().unwrap_or_default()
}

fn list(value: &Json) -> &[Json] {
    value.as_array().map(Vec::as_slice).unwrap_or_default()
}

fn lines(of: &Json, line: impl FnMut(&Json) -> String) -> String {
    list(of).iter().map(line).collect::<Vec<_>>().join("\n")
}

fn duration(ms: u64) -> String {
    let minutes = ms / 60_000;
    match (minutes / 1440, minutes / 60 % 24, minutes % 60) {
        (0, 0, 0) => format!("{} s", ms / 1000),
        (0, 0, minutes) => format!("{minutes} min"),
        (0, hours, minutes) => format!("{hours} h {minutes} min"),
        (days, hours, _) => format!("{days} d {hours} h"),
    }
}

fn since(time: &Json) -> Option<String> {
    let now = SystemTime::now().duration_since(UNIX_EPOCH).ok()?;
    let ms = (now.as_millis() as u64).saturating_sub(time.as_u64()?);
    Some(duration(ms))
}

fn ago(time: &Json) -> String {
    since(time).map_or_else(|| "never".into(), |since| format!("{since} ago"))
}

fn bytes(count: &Json) -> String {
    const UNITS: [&str; 5] = ["B", "KiB", "MiB", "GiB", "TiB"];
    let mut count = count.as_f64().unwrap_or_default();
    let mut unit = 0;
    while count >= 1024.0 && unit + 1 < UNITS.len() {
        count /= 1024.0;
        unit += 1;
    }
    match unit {
        0 => format!("{count} B"),
        _ => format!("{count:.1} {}", UNITS[unit]),
    }
}

fn used(of: &Json) -> String {
    let (up, down) = (bytes(&of["upload"]), bytes(&of["download"]));
    format!("{up:>10} up {down:>10} down")
}

fn chain(of: &Json) -> String {
    let names: Vec<_> = list(of).iter().map(text).collect();
    names.join(" → ")
}

fn rule(of: &Json) -> String {
    if let Some(added) = of["added"]["rule"].as_str() {
        return added.into();
    }
    let parts = ["type", "payload", "target"].map(|part| text(&of[part]));
    let parts: Vec<_> = parts.into_iter().filter(|part| !part.is_empty()).collect();
    parts.join(",")
}

pub fn status(of: &Json) -> String {
    let state = match (of["running"] == true, of["ready"] == true) {
        (false, _) => "Stopped".into(),
        (true, _) if of["suspended"] == true => "Paused on this network".into(),
        (true, false) if of["error"].is_object() => "Not working".into(),
        (true, false) => "Starting".into(),
        (true, true) => {
            let since = since(&of["started_at"]).unwrap_or_default();
            format!("Running for {since}")
        }
    };
    let node = match &of["node"] {
        Json::Null => "none".into(),
        node => format!("{} → {}", text(&node["group"]), text(&node["name"])),
    };
    let profile = of["profile"]["name"].as_str().unwrap_or("none");
    let mut shown = format!(
        "{state}\nProfile:       {profile}\nMode:          {}\nProxy:         {node}\n\
         TUN:           {}\nSystem proxy:  {}",
        text(&of["mode"]),
        text(&of["tun"]),
        text(&of["system_proxy"]),
    );
    if let Some(error) = of["error"]["message"].as_str() {
        shown += &format!("\nProblem:       {error}");
    }
    shown
}

pub fn profiles(of: &Json) -> String {
    lines(&of["profiles"], |profile| {
        let current = if profile["current"] == true { '*' } else { ' ' };
        let updated = match text(&profile["type"]) {
            "url" => ago(&profile["updated_at"]),
            "custom" => "custom".into(),
            _ => "a file".into(),
        };
        let left = match &profile["traffic"] {
            Json::Null => String::new(),
            traffic => {
                let count = |key: &str| traffic[key].as_u64().unwrap_or_default();
                let used = json!(count("upload") + count("download"));
                format!("{} of {}", bytes(&used), bytes(&traffic["total"]))
            }
        };
        let name = text(&profile["name"]);
        format!("{current} {updated:<15} {left:<24} {name}")
    })
}

pub fn used_profile(of: &Json) -> String {
    format!("Now using {}.", text(&of["name"]))
}

pub fn updated(of: &Json) -> String {
    lines(&of["updated"], |profile| {
        format!("Updated {}.", text(&profile["name"]))
    })
}

pub fn failed(method: &str, of: &Json) -> Option<Json> {
    if method == "proxies.test" {
        return no_delay(of);
    }
    let failed = lines(&of["failed"], |profile| {
        format!("{}: {}", text(&profile["name"]), text(&profile["message"]))
    });
    let message = format!("Not updated:\n{failed}");
    (!failed.is_empty()).then(|| json!({"code": "not_updated", "message": message}))
}

/// One proxy that fails is no news among many, but where none answers nothing works.
fn no_delay(of: &Json) -> Option<Json> {
    let nodes = list(&of["groups"]).iter();
    let nodes = nodes.flat_map(|group| list(&group["nodes"]));
    let mut delays = nodes.filter_map(|node| node["delay"].as_u64()).peekable();
    let is_tested = delays.peek().is_some();
    (is_tested && delays.all(|delay| delay == 0))
        .then(|| json!({"code": "no_answer", "message": "No proxy answered."}))
}

/// Of a call, with what each issue of it says.
pub fn error(of: &Json) -> String {
    let mut shown = text(&of["message"]).to_owned();
    for issue in list(&of["data"]["issues"]) {
        let message = text(&issue["message"]);
        if !shown.contains(message) {
            let path = issue["path"].as_str().map(|path| format!("{path}  "));
            shown += &format!("\n  {}{message}", path.unwrap_or_default());
        }
    }
    shown
}

pub fn content(of: &Json) -> String {
    text(&of["content"]).into()
}

pub fn proxies(of: &Json) -> String {
    lines(&of["groups"], |group| {
        let (name, kind) = (text(&group["name"]), text(&group["type"]));
        let nodes = lines(&group["nodes"], |node| {
            let is_picked = node["name"] == group["selected"];
            let current = if is_picked { '*' } else { ' ' };
            let delay = match node["delay"].as_u64() {
                None => "-".into(),
                Some(0) => "failed".into(),
                Some(delay) => format!("{delay} ms"),
            };
            format!("{current} {delay:>8}  {}", text(&node["name"]))
        });
        format!("{name} ({kind})\n{nodes}")
    })
}

pub fn picked(of: &Json) -> String {
    format!("{} → {}", text(&of["group"]), text(&of["name"]))
}

/// With the number only of those that it changes, which are the added ones.
pub fn rules(of: &Json) -> String {
    lines(&of["rules"], |listed| {
        let added = &listed["added"];
        let mark = match (text(&added["scope"]), added["position"].as_u64()) {
            ("global", Some(position)) => format!("global {position}"),
            (_, Some(position)) => format!("added {position}"),
            (_, None) => String::new(),
        };
        format!("{mark:<10} {}", rule(listed))
    })
}

pub fn route(of: &Json) -> String {
    let decided = match &of["rule"] {
        Json::Null => format!("none, in {} mode", text(&of["mode"])),
        decided => rule(decided),
    };
    let mut shown = format!(
        "{}:{}\nRule:   {decided}\nRoute:  {}",
        text(&of["host"]),
        of["port"],
        chain(&of["chain"]),
    );
    let unknown = lines(&of["unknown"], |unknown| {
        let needs: Vec<_> = list(&unknown["needs"]).iter().map(text).collect();
        format!("  {} needs the {}", rule(unknown), needs.join(", "))
    });
    if !unknown.is_empty() {
        shown += "\nLeft out, as only a real connection can tell:\n";
        shown += &unknown;
    }
    shown
}

pub fn connections(of: &Json) -> String {
    lines(&of["connections"], |open| {
        format!("{:<8} {}", open["id"].to_string(), connection(open))
    })
}

pub fn requests(of: &Json) -> String {
    lines(&of["requests"], connection)
}

fn connection(connection: &Json) -> String {
    let host = [&connection["host"], &connection["ip"]];
    let host = host.iter().find_map(|host| host.as_str());
    let state = match &connection["closed_at"] {
        Json::Null => "open",
        _ => "closed",
    };
    let error = match connection["blocked"] == true {
        true => Some("blocked"),
        false => connection["error"].as_str(),
    };
    let error = error.map_or_else(String::new, |error| format!("  ({error})"));
    format!(
        "{:<15} {state:<6} {} {}:{}  {}  {}{error}",
        ago(&connection["started_at"]),
        used(connection),
        host.unwrap_or_default(),
        connection["port"],
        rule(&connection["rule"]),
        chain(&connection["chain"]),
    )
}

pub fn lookups(of: &Json) -> String {
    lines(&of["queries"], |query| {
        let answers: Vec<_> = list(&query["answers"]).iter().map(text).collect();
        let from = match query["cached"] == true {
            true => "cache",
            false => text(&query["upstream"]),
        };
        let result = query["error"].as_str().map(str::to_owned);
        format!(
            "{:<15} {:<5} {}  {}  {from}",
            ago(&query["time"]),
            text(&query["type"]),
            text(&query["domain"]),
            result.unwrap_or_else(|| answers.join(", ")),
        )
    })
}

pub fn traffic(of: &Json) -> String {
    let (from, to) = (text(&of["from"]), text(&of["to"]));
    let period = match from == to {
        true => from.into(),
        false => format!("{from} to {to}"),
    };
    let mut shown = vec![
        period,
        format!("{}  in all", used(&of["total"])),
        format!("{}  direct", used(&of["direct"])),
    ];
    let more = match of["ranking"].is_array() {
        true => lines(&of["ranking"], |rank| {
            let name = match text(&rank["name"]) {
                "" => "unknown",
                name => name,
            };
            format!("{}  {name}", used(rank))
        }),
        false if from != to => lines(&of["days"], |day| {
            format!("{}  {}", used(day), text(&day["day"]))
        }),
        false => String::new(),
    };
    if !more.is_empty() {
        shown.extend([String::new(), more]);
    }
    shown.join("\n")
}

pub fn logs(of: &Json) -> String {
    lines(&of["lines"], |line| {
        let (time, level) = (ago(&line["time"]), text(&line["level"]));
        format!("{time:<15} {level:<7} {}", text(&line["text"]))
    })
}

fn names(of: &Json) -> Option<String> {
    let names: Vec<_> = list(of).iter().map(text).collect();
    (!names.is_empty()).then(|| names.join(", "))
}

fn note_on_captures(of: &Json) -> Option<String> {
    if of["capturing"] == false {
        return Some("HTTP is not captured. Turn that on with: flc capture on".into());
    }
    let total = &of["total"];
    match of["next"].as_i64() {
        Some(next) => Some(format!("{total} in all. For older ones: --before {next}")),
        None if list(&of["captures"]).is_empty() => Some("Nothing found.".into()),
        None => Some(format!("{total} in all.")),
    }
}

/// What a user would not know from the text alone.
pub fn note(of: &Json) -> Option<String> {
    if of["core_logs"] == false && of["lines"].is_array() {
        let note = "Only lines of FlClash itself. For those of the core too: flc logs on";
        return Some(note.into());
    }
    if of["recorded"] == false {
        return Some("Traffic statistics are off in the app's settings.".into());
    }
    if of["captures"].is_array() {
        return note_on_captures(of);
    }
    // Which profile is the current one, or uses what, the user knows.
    let why_not = if of["used"] == false {
        &Json::Null
    } else {
        &of["why_not"]
    };
    let notes = [why_not, &of["note"]].into_iter();
    let notes = notes.filter_map(|note| note.as_str().map(str::to_owned));
    let already = names(&of["already_updating"]);
    let already = already.map(|names| format!("Already being updated: {names}"));
    let notes: Vec<_> = notes.chain(already).collect();
    if !notes.is_empty() {
        return Some(notes.join("\n"));
    }
    let total = of["total"].as_u64()?;
    let listed = ["connections", "requests", "queries", "rules", "lines"];
    let shown = listed.iter().find_map(|key| of[key].as_array())?.len() as u64;
    match shown {
        0 => Some("Nothing found.".into()),
        _ if shown < total => Some(format!("{shown} of {total}. Use -n for more.")),
        _ => Some(format!("{total} in all.")),
    }
}

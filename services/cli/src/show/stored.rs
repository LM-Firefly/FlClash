//! What is stored, and what became of a change to it.

use serde_json::Value as Json;

use super::{ago, bytes, lines, list, names, text};

pub fn content(of: &Json) -> String {
    text(&of["text"]).into()
}

fn or_none(lines: String) -> String {
    match lines.is_empty() {
        true => "There are none.".into(),
        false => lines,
    }
}

pub fn added_rules(of: &Json) -> String {
    or_none(lines(&of["rules"], |rule| {
        let off = if rule["off"] == true { "off" } else { "" };
        let position = rule["position"].to_string();
        format!("{position:>4} {off:<3} {}", text(&rule["rule"]))
    }))
}

pub fn changed(of: &Json) -> String {
    let word = |field: &str| of[field].as_str();
    let is_gone = of["version"].is_null() || of["also_deleted"].is_object();
    let first = match (word("rule"), word("was")) {
        (Some(rule), _) if of["off"] == true => format!("Off: {rule}"),
        (Some(rule), _) if of["off"] == false => format!("On: {rule}"),
        (Some(rule), Some(was)) => format!("Changed: {was}\nIs now:  {rule}"),
        (Some(rule), None) => format!("Saved: {rule}"),
        (None, None) if of["enabled"].is_boolean() => {
            let state = if of["enabled"] == true { "On" } else { "Off" };
            format!("{state}: {}", text(&of["name"]))
        }
        // What a profile runs has a name of its own beside what it was.
        (None, was) if of.get("was").is_some() && of.get("name").is_some() => {
            let script = word("name").unwrap_or("no script");
            let was = was.map_or_else(String::new, |was| format!(" It was {was}."));
            format!("{} now uses {script}.{was}", text(&of["profile"]))
        }
        (None, Some(was)) => format!("Deleted: {was}"),
        (None, None) => {
            let done = if is_gone { "Deleted" } else { "Saved" };
            word("name").map_or_else(|| format!("{done}."), |name| format!("{done}: {name}"))
        }
    };
    let mut shown = vec![first];
    for (field, what) in [
        ("groups", "group"),
        ("rules", "rule"),
        ("fronts", "dialer of"),
    ] {
        let gone = list(&of["also_deleted"][field]).iter();
        shown.extend(gone.map(|gone| format!("Also deleted: {what} {}", text(gone))));
    }
    if let Some(users) = names(&of["affected"]) {
        shown.push(format!("Used by: {users}"));
    } else if of["checked"] == false {
        shown.push("No profile uses it, so it was not checked.".into());
    }
    if let Some(current) = of.get("current") {
        let current = current.as_str().unwrap_or("none");
        shown.push(format!("Current profile: {current}"));
    }
    shown.extend(word("subscription").map(str::to_owned));
    shown.join("\n")
}

pub fn modules(of: &Json) -> String {
    let mut shown = or_none(lines(&of["modules"], |module| {
        let state = match (module["enabled"] == true, module["in_force"] == false) {
            (false, _) => "off",
            (true, true) => "on, not in force",
            (true, false) => "on",
        };
        let problem = module["problem"].as_str();
        let problem = problem.map_or_else(String::new, |problem| format!("  ({problem})"));
        format!("{state:<16} {}{problem}", text(&module["name"]))
    }));
    if of["decryption_on"] == false {
        shown += "\nHTTPS decryption is off in the app, so no module is in force.";
    }
    shown
}

fn field(name: &str, value: &Json) -> String {
    let shown = match value {
        Json::Null => "none".into(),
        Json::Bool(is_so) => if *is_so { "yes" } else { "no" }.into(),
        Json::Array(_) => names(value).unwrap_or_else(|| "none".into()),
        Json::String(text) => text.clone(),
        _ if name == "updated_at" => ago(value),
        other => other.to_string(),
    };
    format!("{:<14} {shown}", format!("{}:", name.replace('_', " ")))
}

pub fn items(of: &Json) -> String {
    let Some(items) = of.get("items") else {
        let fields = of.as_object().into_iter().flatten();
        let fields = fields.filter(|(name, _)| !["kind", "note"].contains(&name.as_str()));
        let fields: Vec<_> = fields.map(|(name, value)| field(name, value)).collect();
        return fields.join("\n");
    };
    or_none(lines(items, |item| {
        let kind = text(&item["type"]);
        let start = match text(&of["kind"]) {
            "script" => {
                let updated = ago(&item["updated_at"]);
                format!("{updated:<15} {:>10}", bytes(&item["size"]))
            }
            "group" => format!("{:>4} {kind:<12}", item["position"].to_string()),
            "profile" => {
                let current = if item["current"] == true { '*' } else { ' ' };
                format!("{current} {kind:<6} {:<15}", ago(&item["updated_at"]))
            }
            "rule_set" => match item["id"].is_null() {
                true => "of the profile".into(),
                false => format!("{:<14}", "of the app"),
            },
            _ => format!("{kind:<12}"),
        };
        let script = item["script"].as_str();
        let script = script.map_or_else(String::new, |script| format!("  (script: {script})"));
        let users = names(&item["used_by"]);
        let users = users.map_or_else(String::new, |users| format!("  (used by: {users})"));
        format!("{start} {}{script}{users}", text(&item["name"]))
    }))
}

pub fn added_profile(of: &Json) -> String {
    let current = match of["current"] == true {
        true => " It is the current profile.",
        false => "",
    };
    format!("Added {}.{current}", text(&of["name"]))
}

pub fn added_rule_set(of: &Json) -> String {
    let name = text(&of["name"]);
    format!("Added {name}. To use it, write: flc rule add RULE-SET,{name},TARGET")
}

pub fn updated_rule_sets(of: &Json) -> String {
    let done = super::updated(of);
    match list(&of["updated"]).is_empty() && list(&of["failed"]).is_empty() {
        true => "Nothing was updated.".into(),
        false => done,
    }
}

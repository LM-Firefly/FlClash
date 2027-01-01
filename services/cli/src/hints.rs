//! Which command helps on, for the host does not know that a command line asks.

use serde_json::Value as Json;

fn lists(entity: &str) -> Option<&'static str> {
    Some(match entity {
        "profile" => "flc profile",
        "proxy" => "flc proxy",
        "group" => "flc proxy, or for those of a custom profile flc group",
        "module" => "flc module",
        "script" => "flc script",
        "node" => "flc node",
        "rule set" => "flc rule sets",
        "capture" => "flc capture",
        _ => return None,
    })
}

fn replaces(method: &str, params: &Json) -> Option<&'static str> {
    Some(match (method, params["kind"].as_str()) {
        ("asked.profiles.add" | "asked.profiles.rename", _) => "flc profile edit",
        ("asked.modules.add" | "asked.modules.edit", _) => "flc module edit",
        (_, Some("script")) => "flc script edit",
        (_, Some("node")) => "flc node edit",
        (_, Some("group")) => "flc group edit",
        _ => return None,
    })
}

pub fn hint(method: &str, params: &Json, code: &str, error: &Json) -> Option<String> {
    let list = lists(error["data"]["entity"].as_str().unwrap_or_default());
    match code {
        "not_found" => list.map(|list| format!("See what there is with: {list}")),
        "name_taken" => replaces(method, params)
            .map(|edit| format!("Give this one another name, or replace that one with: {edit}")),
        "is_group" => Some("To add a group, write: flc group add".into()),
        "not_custom" => Some("See: flc script use --help".into()),
        "not_open" => Some("See those that are with: flc connections".into()),
        "group_needed" => Some("Name it with: --group NAME".into()),
        _ => None,
    }
}

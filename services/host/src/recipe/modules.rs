//! The MITM modules a config carries and what they change outside `mitm`, which
//! `lib/common/mitm_network.dart` shows the user.

use std::collections::{BTreeMap, HashSet};

use concord_config::mitm::module::{
    read_module, Environment, ListEdit, ModuleDef, ModuleInput, NetworkDef, Policy,
};
use concord_proto::types::MitmModuleView;
use concord_proto::ApiError;
use serde_json::{json, Map, Value as Json};

use super::source::id;
use super::{Core, HostFacts};
use crate::files::{is_attachment, module_limit, read_module_text};
use crate::modules::{user_agent, Read};

/// An installed module. The Core keeps the files of one that is off.
pub(super) struct Module {
    row: Json,
    /// What was read and agreed to; without it the module is off.
    on: Option<On>,
}

struct On {
    text: String,
    policies: Vec<String>,
    network: NetworkDef,
}

/// One that fails to read adds nothing, so the VPN can still start.
pub(super) fn read_all(host: &HostFacts, rows: &[Json], warnings: &mut Vec<String>) -> Vec<Module> {
    let mut modules = vec![];
    for row in rows {
        let mut on = None;
        if row["enabled"] == 1 {
            match read(host, row) {
                Ok(read) => on = read,
                Err(error) => {
                    // Not its name, which may be from a link with a secret in it.
                    warnings.push(format!("MITM module {}: {error}", id(row)));
                }
            }
        }
        let row = row.clone();
        modules.push(Module { row, on });
    }
    modules
}

fn read(host: &HostFacts, row: &Json) -> Result<Option<On>, String> {
    let text = read_module_text(&host.home, id(row)).map_err(|error| error.to_string())?;
    let Some(text) = text else {
        return Ok(None);
    };
    let read = definition(host, row, &text)?;
    let may_run =
        Read::of(&read.declared_scripts, read.asks_consent()).may_run(row["accepted"] == 1);
    let named = read
        .rules
        .into_iter()
        .filter_map(|rule| match rule.def.policy {
            Policy::Named(name) => Some(name),
            Policy::Builtin(_) => None,
        });
    Ok(may_run.then(|| On {
        text,
        policies: named.collect(),
        network: read.network,
    }))
}

pub(crate) fn definition(host: &HostFacts, row: &Json, text: &str) -> Result<ModuleDef, String> {
    let environment = Environment::current(host.language.clone(), host.system_version.clone());
    let input = ModuleInput {
        arguments: &texts(row["arguments"].clone())?,
        attachments: &texts(attachments(row).into())?,
        environment: &environment,
        limit: module_limit(),
    };
    read_module(text, &input).map_err(|error| error.to_string())
}

fn texts(given: Json) -> Result<BTreeMap<String, String>, String> {
    match given {
        Json::Null => Ok(BTreeMap::new()),
        given => serde_json::from_value(given).map_err(|error| error.to_string()),
    }
}

/// Also what the Core makes of each line.
pub(crate) async fn view(
    core: &impl Core,
    host: &HostFacts,
    row: &Json,
    text: &str,
) -> Result<MitmModuleView, ApiError> {
    let params = json!({
        "text": text,
        "arguments": row["arguments"],
        "attachments": attachments(row),
        "language": host.language,
        "systemVersion": host.system_version,
    });
    let answer = core.call("mitm.readModule", params).await?;
    serde_json::from_value(answer).map_err(|error| ApiError::internal(error.to_string()))
}

fn attachments(row: &Json) -> Map<String, Json> {
    let given = row["resources"]
        .as_object()
        .filter(|_| row["url"].is_null());
    let given = given.into_iter().flatten();
    let given = given.filter(|(key, _)| is_attachment(key));
    given
        .map(|(key, name)| (key.clone(), name.clone()))
        .collect()
}

impl Module {
    pub fn definition(&self) -> Json {
        let id = id(&self.row);
        let mut module = Map::from_iter([("name".to_owned(), id.to_string().into())]);
        match &self.on {
            Some(on) => {
                module.insert("text".into(), on.text.clone().into());
            }
            None => {
                module.insert("path".into(), format!("modules/{id}.txt").into());
                module.insert("enabled".into(), false.into());
            }
        }
        let (given, url) = (self.row["user_agent"].as_str(), self.row["url"].as_str());
        if let Some(agent) = user_agent(given, url) {
            module.insert("user-agent".into(), agent.into());
        }
        let arguments = self.row["arguments"].as_object().cloned();
        for (key, given) in [
            ("arguments", arguments.unwrap_or_default()),
            ("attachments", attachments(&self.row)),
        ] {
            if !given.is_empty() {
                module.insert(key.into(), given.into());
            }
        }
        module.into()
    }

    /// The policies its rules leave to the host to map.
    pub fn policies(&self) -> impl Iterator<Item = &str> {
        let policies = self.on.iter().flat_map(|on| &on.policies);
        policies.map(String::as_str)
    }
}

fn networks(modules: &[Module]) -> impl Iterator<Item = &NetworkDef> {
    let on = modules.iter().filter_map(|module| module.on.as_ref());
    on.map(|on| &on.network)
}

/// The TUN routes they add, and what they make of its excluded ones.
pub(super) fn routes(modules: &[Module]) -> (Vec<String>, Option<ListEdit>) {
    let routes = networks(modules).flat_map(|network| network.route_address.iter().cloned());
    let excluded = networks(modules).filter_map(|network| network.route_exclude_address.as_ref());
    (unique(routes.collect()), one_edit(excluded))
}

/// What they make of the hosts the system proxy leaves out.
pub(super) fn bypasses(modules: &[Module]) -> Option<ListEdit> {
    one_edit(networks(modules).filter_map(|network| network.bypass_domain.as_ref()))
}

fn one_edit<'a>(edits: impl Iterator<Item = &'a ListEdit>) -> Option<ListEdit> {
    ListEdit::merged(edits.cloned())
}

pub(crate) fn edited(list: Vec<String>, edit: &ListEdit) -> Vec<String> {
    let kept = if edit.replace { vec![] } else { list };
    unique([&edit.before[..], &kept, &edit.after].concat())
}

pub(super) fn unique(mut list: Vec<String>) -> Vec<String> {
    let mut kept = HashSet::new();
    list.retain(|item| kept.insert(item.clone()));
    list
}

//! Leaves out the added rules that name a rule set or a sub-rule the profile lacks, for one of
//! which the Core would refuse the whole config.

use std::collections::BTreeMap;

use concord_compose::project;
use concord_config::builtin::GLOBAL;
use concord_config::mesh::MeshConfig;
use concord_config::profile::undefined_outbounds;
use concord_config::yaml::ParsedDocument;
use concord_config::{parse_rule, Cond};
use serde::Serialize;
use serde_json::Value;

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "snake_case")]
pub(crate) enum Lacking {
    RuleSet,
    SubRule,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct SkippedRule {
    #[serde(skip)]
    pub id: i64,
    pub rule: String,
    pub lacking: Lacking,
    pub name: String,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct LeftOut {
    /// How many of the profile's own the config goes without.
    pub ignored_inbounds: u64,
    /// The user's own that the config goes without, as the profile lacks what they name.
    pub skipped_rules: Vec<SkippedRule>,
    /// Those that wait for the user to be in a tailnet.
    #[serde(skip)]
    pub off_tailnet: Vec<i64>,
}

pub(super) fn leave_out(
    document: &mut ParsedDocument,
    added: &[i64],
    required: Option<usize>,
) -> Vec<SkippedRule> {
    let Some(rules) = &document.rules else {
        return vec![];
    };
    let lines = rules.iter().zip(added).enumerate();
    let lines = lines.filter(|(at, _)| Some(*at) != required);
    let skipped = lines.filter_map(|(at, (line, id))| Some((at, skipped(document, line, *id)?)));
    let skipped: BTreeMap<_, _> = skipped.collect();
    if !skipped.is_empty() {
        let kept = rules.iter().enumerate();
        let kept = kept.filter(|(at, _)| !skipped.contains_key(at));
        document.rules = Some(kept.map(|(_, line)| line).collect());
    }
    skipped.into_values().collect()
}

fn skipped(document: &ParsedDocument, line: &str, id: i64) -> Option<SkippedRule> {
    let rule = parse_rule(line).ok()?;
    let has = |section: &str, name: &str| {
        let section = document.root.get(section);
        section.is_some_and(|section| section.get(name).is_some())
    };
    let mut sets = vec![];
    rule.cond.rule_sets(&mut sets);
    let set = sets.into_iter().find(|name| !has("rule-providers", name));
    let (lacking, name) = match set {
        Some(set) => (Lacking::RuleSet, set),
        None if !matches!(rule.cond, Cond::SubRule(_)) || has("sub-rules", &rule.target) => {
            return None;
        }
        None if is_outbound(document, &rule.target) => return None,
        None => (Lacking::SubRule, &*rule.target),
    };
    Some(SkippedRule {
        id,
        rule: line.to_owned(),
        lacking,
        name: name.to_owned(),
    })
}

/// The Core takes one for a sub-rule that never matches.
fn is_outbound(document: &ParsedDocument, name: &str) -> bool {
    let mesh = document.root.get("mesh").and_then(Value::as_object);
    let joins = mesh.is_some_and(|mesh| MeshConfig::joins(mesh).unwrap_or(false));
    let own = project(document, &[]);
    let mut own = own.proxies.iter().chain(&own.proxy_groups);
    name == GLOBAL || undefined_outbounds(joins).contains(name) || own.any(|own| own.name == name)
}

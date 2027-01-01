//! Which of the rules that run the user added, by the number each is changed by.

use std::collections::{HashMap, HashSet, VecDeque};

use query::seen::{Added, ListedRule};
use serde_json::Value as Json;

use crate::queries::{self, Profile, Rules};
use crate::recipe::{id, line, matcher, row, rows, text};
use crate::rules;
use crate::schema::PROFILES;
use crate::state::State;
use crate::Result;

pub(super) struct AllAdded(HashMap<String, VecDeque<(Json, &'static str, usize)>>);

/// As the Core names it, which has one type for both kinds of address and another for `src`.
fn matches_as(rule: &Json) -> String {
    let written = matcher(rule);
    let written = match written.strip_prefix("IP-CIDR6,") {
        Some(payload) => format!("IP-CIDR,{payload}"),
        None => written,
    };
    let is_of_source = rule["src"] == 1 && text(rule, "rule_action") != "RULE_SET";
    let source = if is_of_source { "SRC-" } else { "" };
    format!("{source}{written}").to_lowercase()
}

pub(super) fn added(state: &State) -> Result<AllAdded> {
    let mut all = HashMap::<_, VecDeque<_>>::new();
    let conn = &state.database.conn;
    let Some(profile) = state.settings().current_profile() else {
        return Ok(AllAdded(all));
    };
    let takes_global = row(conn, &PROFILES, profile)?.is_none_or(|row| rules::takes_global(&row));
    let left_out = queries::disabled_rules(conn, Profile { profile })?;
    let left_out: HashSet<_> = left_out.into_iter().collect();
    let global = takes_global.then_some(("global", None));
    for (scope, profile) in [("profile", Some(profile))].into_iter().chain(global) {
        let rules = rows(queries::rules(conn, Rules { profile })?);
        for (position, rule) in (1..).zip(rules) {
            if scope == "global" && left_out.contains(&id(&rule)) {
                continue;
            }
            let of = all.entry(matches_as(&rule)).or_default();
            of.push_back((rule, scope, position));
        }
    }
    Ok(AllAdded(all))
}

impl AllAdded {
    pub fn of(&mut self, listed: &ListedRule) -> Option<Added> {
        let written = match listed.payload.as_str() {
            "" => listed.kind.clone(),
            payload => format!("{},{payload}", listed.kind),
        };
        let left = self.0.get_mut(&written.to_lowercase())?;
        let at = left.iter().position(|(rule, ..)| {
            let target = text(rule, "rule_target");
            // Where one of the profile's own stands for it, the name in the config is another.
            rule["custom_exit"] == 1 || target.is_empty() || target == listed.target
        });
        let (rule, scope, position) = left.remove(at?)?;
        let rule = line(&rule, Some(&listed.target));
        let rule = rule.as_str().unwrap_or_default().to_owned();
        Some(Added {
            scope,
            position,
            rule,
        })
    }
}

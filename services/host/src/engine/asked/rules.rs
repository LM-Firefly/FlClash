//! The rules added to a profile, those added to every one, and the rule sets they name.

use std::sync::Arc;

use concord_message::Reply;
use concord_proto::types::{ProviderInfo, ProviderKind, ProviderList};
use concord_proto::{ApiError, ErrorData};
use query::offered::Needs;
use query::{has, named, View, LISTED};
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use super::given::{
    AddRule, AddRuleSet, Behavior, ChangeRule, Changed, DeleteRule, Format, MoveRule, RulesAsked,
    Scope, SwitchRule, Which,
};
use super::items::not_blank;
use super::profiles::{link, ASK_LATER};
use super::updates::{within, Ended, Reply as Became, Updated};
use super::writing::{applied, basis, expected, not_current, rules_version, write};
use super::writing::{Of, Over, Saved, WhyNot, Write};
use super::{internal, name_taken, no, Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::fetching::{conflicts, rule_set_named};
use crate::engine::previews;
use crate::making::Lacking;
use crate::profiles::shown;
use crate::queries::{self, Empty, Profile, Rules};
use crate::recipe::{id, is_reserved, line, row, rows, text, Setup};
use crate::rule::parse;
use crate::rules;
use crate::schema::{CLASH_PROVIDERS, PROFILES};
use crate::settings::legacy::fresh_id;
use crate::state::State;
use crate::updates::Item;
use crate::Result;

const TAKES_NO_GLOBAL: &str = "A custom profile takes no global rules.";

enum Edit {
    Add {
        rule: String,
        position: Option<usize>,
    },
    Change {
        rule: String,
        position: usize,
    },
    Move {
        position: usize,
        to: usize,
    },
    Delete {
        position: usize,
    },
}

fn rules_of(conn: &Connection, profile: Option<i64>) -> Result<Vec<Json>> {
    queries::rules(conn, Rules { profile }).map(rows)
}

/// Its columns, with a target that is not built in to be found by name in each profile.
fn columns(rule: &str) -> Answer<Map<String, Json>> {
    let read = parse(rule);
    let is_own = |target: &str| target != "GLOBAL" && !is_reserved(target);
    let is_exit = read.target.as_deref().is_some_and(is_own);
    let row = json!({
        "rule_action": read.action,
        "content": read.content,
        "rule_target": read.target,
        "rule_provider": read.provider,
        "sub_rule": read.sub_rule,
        "no_resolve": i64::from(read.no_resolve),
        "src": i64::from(read.src),
        "custom_exit": i64::from(is_exit),
    });
    let kept = line(&row, None);
    let kept = kept.as_str().unwrap_or_default();
    match row {
        Json::Object(row) if kept.eq_ignore_ascii_case(rule.trim()) => Ok(row),
        _ => Err(no(format!(
            "FlClash would read \"{rule}\" as \"{kept}\", so nothing was saved."
        ))),
    }
}

/// None for the global rules.
async fn scope(
    engine: &Engine,
    view: View,
    scope: Scope,
    profile: Option<&str>,
) -> Answer<Option<(i64, String)>> {
    match scope {
        Scope::Global => Ok(None),
        Scope::Profile => engine.profile_named(profile, view).await.map(Some),
    }
}

pub(super) async fn list(engine: &Arc<Engine>, asker: Asker, given: RulesAsked) -> Answer<Json> {
    let view = asker.sees(engine)?;
    let (of, name) = scope(engine, view, given.scope, given.profile.as_deref())
        .await?
        .unzip();
    let for_profile = match (given.scope, &given.profile) {
        (Scope::Profile, _) => None,
        (Scope::Global, None) => engine.sources.shown()?.0.current_profile(),
        (Scope::Global, Some(name)) => Some(engine.profile_named(Some(name), view).await?.0),
    };
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let left_out =
            for_profile.map(|profile| queries::disabled_rules(conn, Profile { profile }));
        Ok((rules_of(conn, of)?, left_out.transpose()?))
    });
    let (rules, left_out) = read.await?;
    let lines = rules.iter().map(|rule| {
        let line = line(rule, None);
        (
            id(rule),
            view.row(line.as_str().unwrap_or_default().to_owned()),
        )
    });
    let found = (1..).zip(lines);
    let found = found.filter(|(_, (_, rule))| has(given.search.as_deref(), [rule.as_str()]));
    let found = found.map(|(position, (id, rule))| {
        let mut told = json!({"position": position, "rule": rule});
        if let Some(left_out) = &left_out {
            told["off"] = left_out.contains(&id).into();
        }
        told
    });
    let found: Vec<_> = found.take(given.limit.unwrap_or(LISTED)).collect();
    let mut answer = json!({"profile": name, "count": rules.len(), "rules": found});
    if view == View::Whole {
        answer["version"] = rules_version(of, &rules).into();
    }
    Ok(answer)
}

pub(super) async fn add(engine: &Arc<Engine>, asker: Asker, given: AddRule) -> Answer<Changed> {
    let edit = Edit::Add {
        rule: given.rule,
        position: given.position,
    };
    let of = (given.scope, given.profile.as_deref());
    edited(engine, asker, of, given.version, edit).await
}

pub(super) async fn change(
    engine: &Arc<Engine>,
    asker: Asker,
    given: ChangeRule,
) -> Answer<Changed> {
    let edit = Edit::Change {
        rule: given.rule,
        position: given.position,
    };
    let of = (given.scope, given.profile.as_deref());
    edited(engine, asker, of, given.version, edit).await
}

pub(super) async fn place(engine: &Arc<Engine>, asker: Asker, given: MoveRule) -> Answer<Changed> {
    let edit = Edit::Move {
        position: given.position,
        to: given.to,
    };
    let of = (given.scope, given.profile.as_deref());
    edited(engine, asker, of, given.version, edit).await
}

pub(super) async fn delete(
    engine: &Arc<Engine>,
    asker: Asker,
    given: DeleteRule,
) -> Answer<Changed> {
    let edit = Edit::Delete {
        position: given.position,
    };
    let of = (given.scope, given.profile.as_deref());
    edited(engine, asker, of, given.version, edit).await
}

pub(super) async fn switch(
    engine: &Arc<Engine>,
    asker: Asker,
    given: SwitchRule,
) -> Answer<Changed> {
    let named = engine.profile_named(given.profile.as_deref(), View::Whole);
    let (profile, name) = named.await?;
    let read = engine.sources.state.run(move |state| {
        takes_global(state, profile)?;
        Ok(rules_of(&state.database.conn, None)?)
    });
    let rules = read.await?;
    let expected = expected(asker, given.version, rules_version(None, &rules))?;
    let rule = &rules[index(&rules, given.position, rules.len())?];
    let is_off = !given.enabled;
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Stored {
            of: Of::Rules(None),
            expected,
        },
        basis: None,
        guard: Box::new(move |state| takes_global(state, profile)),
        commands: vec![(
            "rules.disable",
            json!({"profile": profile, "rule": id(rule), "disabled": is_off}),
        )],
    };
    let saved = write(engine, change).await?;
    let changed = rule_applied(engine, saved, not_current(engine, profile)?, id(rule)).await;
    let changed = changed.with("profile", name);
    Ok(changed.with("rule", line(rule, None)).with("off", is_off))
}

fn takes_global(state: &State, profile: i64) -> Result<()> {
    let row = row(&state.database.conn, &PROFILES, profile)?;
    let row = row.ok_or_else(|| ApiError::not_found("profile", profile.to_string()))?;
    match rules::takes_global(&row) {
        true => Ok(()),
        false => Err(no(TAKES_NO_GLOBAL).into()),
    }
}

/// One of the app's, or one the Core has by itself from the profile.
pub(super) struct RuleSet {
    pub name: String,
    pub of: Updated,
    pub link: Option<String>,
    pub is_updating: bool,
    has_source: bool,
}

impl RuleSet {
    pub fn id(&self) -> Option<i64> {
        match self.of {
            Updated::Item(Item::RuleSet(id)) => Some(id),
            _ => None,
        }
    }
}

pub(super) struct RuleSets {
    pub all: Vec<RuleSet>,
    /// Why those of the Core are not among them.
    pub without_core: Option<ApiError>,
}

impl RuleSets {
    pub async fn read(engine: &Arc<Engine>, view: View) -> Answer<Self> {
        let read = engine.sources.state.run(|state| {
            let sets = rows(queries::all(&CLASH_PROVIDERS)(
                &state.database.conn,
                Empty {},
            )?);
            let sets = sets.into_iter().map(|set| {
                let of = Item::RuleSet(id(&set));
                let link = Some(text(&set, "url")).filter(|link| !link.is_empty());
                RuleSet {
                    name: text(&set, "label").to_owned(),
                    is_updating: state.downloads.is_any_for(of),
                    of: Updated::Item(of),
                    has_source: link.is_some(),
                    link: link.map(str::to_owned),
                }
            });
            Ok((sets.collect(), state.settings().current_profile()))
        });
        let (mut all, current): (Vec<_>, _) = read.await?;
        let mut without_core = None;
        if let Some(profile) = current {
            match core_sets(engine).await {
                Ok(sets) => all.extend(sets.into_iter().map(|set| RuleSet {
                    is_updating: false,
                    link: None,
                    has_source: has_source(&set),
                    of: Updated::Provider {
                        profile,
                        name: set.name.clone(),
                    },
                    name: set.name,
                })),
                Err(why) => without_core = Some(why),
            }
        }
        #[cfg(any(test, extension))]
        if without_core.is_none() {
            let left = all.iter().map(|set| set.of.clone()).collect();
            let is_listed = |of: &Updated| match of {
                Updated::Item(item) => !matches!(item, Item::Profile(_)),
                Updated::Provider { profile, .. } => Some(*profile) == current,
            };
            engine.results.keep(is_listed, &left);
        }
        all.iter_mut()
            .for_each(|set| set.name = view.row(set.name.clone()));
        Ok(RuleSets { all, without_core })
    }

    pub fn one(self, name: &str) -> Answer<RuleSet> {
        let id = |set: &RuleSet| set.id().map(|id| id.to_string());
        let found = named("rule set", name, &self.all, |set| &set.name, id);
        let found = found.map(|found| found.of.clone());
        let of = found.map_err(|error| match self.without_core {
            Some(why) if matches!(error.data, ErrorData::NotFound { .. }) => why,
            _ => error,
        })?;
        let mut all = self.all.into_iter();
        Ok(all.find(|set| set.of == of).expect("one of them"))
    }
}

/// Without those the app gives it, and those of a module, whose names the Core made up.
async fn core_sets(engine: &Arc<Engine>) -> Answer<Vec<ProviderInfo>> {
    let own = engine.own_rule_sets().await?;
    let Reply::Unary(told) = engine.list("provider.list", None).await? else {
        return Err(internal("a list came as a stream"));
    };
    let ProviderList { mut providers } = serde_json::from_slice(&told).map_err(internal)?;
    providers.retain(|set| {
        let is_own = own.iter().any(|(_, label, _)| *label == set.name);
        set.kind == ProviderKind::Rule && !set.from_module && !is_own
    });
    Ok(providers)
}

fn has_source(set: &ProviderInfo) -> bool {
    set.vehicle_type == "HTTP"
}

/// Downloads it at once, so that a wrong link is told while it is at hand.
pub(super) async fn add_rule_set(
    engine: &Arc<Engine>,
    asker: Asker,
    given: AddRuleSet,
) -> Answer<Json> {
    let name = not_blank("name", &given.name)?.to_owned();
    let url = link(&given.url)?;
    if (given.behavior, given.format) == (Behavior::Classical, Format::Mrs) {
        return Err(no(
            "The format mrs holds domains or addresses, not whole rules",
        ));
    }
    let there = RuleSets::read(engine, asker.sees(engine)?).await?.all;
    if there
        .iter()
        .any(|set| set.id().is_none() && set.name == name)
    {
        let why = format!("The current profile already has a rule set called \"{name}\"");
        return Err(name_taken(why));
    }
    let new = fresh_id();
    let row = json!({
        "id": new, "label": name, "url": url, "behavior": given.behavior, "format": given.format,
    });
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Adds(Of::RuleSet(new)),
        basis: None,
        guard: Box::new(|_| Ok(())),
        commands: vec![("rule_sets.create", json!({ "row": row }))],
    };
    write(engine, change).await?;
    let mut added = json!({"saved": true, "id": new.to_string(), "name": name});
    let own = Updated::Item(Item::RuleSet(new));
    match within(engine, asker, vec![own]).await? {
        Became::Started(_) => added["note"] = ASK_LATER.into(),
        Became::Finished(ended) => {
            if let Some((_, Ended::Failed(why))) = ended.into_iter().next() {
                added["why_not"] = format!("It was not downloaded: {why}").into();
            }
        }
    }
    Ok(added)
}

pub(super) async fn update_rule_sets(
    engine: &Arc<Engine>,
    asker: Asker,
    given: Which,
) -> Answer<Json> {
    let mut sets = RuleSets::read(engine, asker.sees(engine)?).await?;
    let mut notes = vec![];
    let chosen = match given.name {
        Some(name) => {
            let set = sets.one(&name)?;
            if !set.has_source {
                let name = set.name;
                return Err(no(format!(
                    "\"{name}\" is a file, with no link to update from"
                )));
            }
            vec![set]
        }
        None => {
            let why = sets.without_core.take();
            notes.extend(
                why.map(|why| format!("Those of the profile itself are left out: {}", why.message)),
            );
            sets.all.retain(|set| set.has_source);
            sets.all
        }
    };
    let permit = asker.permit(Needs::Nothing);
    let state = &engine.sources.state;
    state.run(move |state| permit.check(state)).await?;
    let each = chosen.iter().map(|set| set.of.clone()).collect();
    let mut already = vec![];
    let mut answer = match within(engine, asker, each).await? {
        Became::Started(accepted) => {
            let mut begun = vec![];
            for set in chosen {
                match accepted.contains(&set.of) {
                    true => begun.push(set.name),
                    false => already.push(set.name),
                }
            }
            notes.push(ASK_LATER.into());
            json!({"started": true, "names": begun})
        }
        Became::Finished(ended) => {
            let (mut updated, mut failed) = (vec![], vec![]);
            for (one, ended) in ended {
                let Some(set) = chosen.iter().find(|set| set.of == one) else {
                    continue;
                };
                let (id, name) = (set.id().map(|id| id.to_string()), set.name.as_str());
                match ended {
                    Ended::Well => updated.push(json!({"id": id, "name": name})),
                    Ended::Failed(why) => {
                        failed.push(json!({"id": id, "name": name, "message": why}));
                    }
                    Ended::Superseded => {}
                    Ended::Already => already.push(name.to_owned()),
                }
            }
            json!({"updated": updated, "failed": failed})
        }
    };
    if !already.is_empty() {
        answer["already_updating"] = already.into();
    }
    if !notes.is_empty() {
        answer["note"] = notes.join("\n").into();
    }
    Ok(answer)
}

/// Of a rule set the Core has by itself, while `profile` is still the current one.
pub(super) async fn update_core_set(engine: &Arc<Engine>, profile: i64, name: &str) -> Ended {
    let update = async {
        let sets = core_sets(engine).await?;
        if !sets.iter().any(|set| set.name == name && has_source(set))
            || !is_cores_own(engine, profile, name).await?
        {
            return Ok(Ended::Superseded);
        }
        let updated = engine.clone().update_listed(rule_set_named(name)).await;
        if !is_cores_own(engine, profile, name).await? {
            return Ok(Ended::Superseded);
        }
        match updated {
            Err(error) if conflicts(&error, "updating") => Ok(Ended::Already),
            updated => updated.map(|()| Ended::Well),
        }
    };
    let ended: Answer<Ended> = update.await;
    ended.unwrap_or_else(|error| Ended::Failed(error.message))
}

/// Asked again when its turn comes, for a name stands for another file in another profile.
async fn is_cores_own(engine: &Engine, profile: i64, name: &str) -> Answer<bool> {
    let own = engine.own_rule_sets().await?;
    let current = engine
        .sources
        .state
        .run(|state| Ok(state.settings().current_profile()));
    Ok(current.await? == Some(profile) && own.iter().all(|(_, label, _)| label != name))
}

/// The index of `at`, which counts from 1.
fn index(rules: &[Json], at: usize, last: usize) -> Answer<usize> {
    let index = at.checked_sub(1).filter(|index| *index < last);
    index.ok_or_else(|| {
        let there_are = match rules.len() {
            0 => "none was added".into(),
            1 => "only one was added".into(),
            count => format!("{count} were added"),
        };
        no(format!("There is no position {at}: {there_are}"))
    })
}

async fn edited(
    engine: &Arc<Engine>,
    asker: Asker,
    (at_all, profile): (Scope, Option<&str>),
    version: Option<String>,
    edit: Edit,
) -> Answer<Changed> {
    let (of, name) = scope(engine, View::Whole, at_all, profile).await?.unzip();
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let row = of.map(|of| row(conn, &PROFILES, of)).transpose()?;
        Ok((rules_of(conn, of)?, basis(state, of, None)?, row.flatten()))
    });
    let (stored, basis, row) = read.await?;
    let is_custom = row.is_some_and(|row| row["type"] == "custom");
    let expected = expected(asker, version, rules_version(of, &stored))?;
    let place = |at, last| index(&stored, at, last);
    let shown = |rule: &Json| Some(line(rule, None));
    let after = |rules: &[Json], at: usize| at.checked_sub(1).map(|before| id(&rules[before]));
    let read = |rule: &str| {
        let mut rule = columns(rule)?;
        if is_custom {
            rule.insert("custom_exit".into(), 0.into());
        }
        Ok::<_, ApiError>(rule)
    };
    let (changed, [rule, was], command, params, basis) = match edit {
        Edit::Add { rule, position } => {
            let at = place(position.unwrap_or(1), stored.len() + 1)?;
            let (mut rule, new) = (read(&rule)?, fresh_id());
            rule.insert("id".into(), new.into());
            let rule = Json::from(rule);
            check_rule(engine, of, &rule, true).await?;
            let told = [shown(&rule), None];
            let runs = json!([{"after": after(&stored, at), "rows": [rule]}]);
            let insert = json!({"profile": of, "runs": runs});
            (new, told, "rules.insert", insert, Some(basis))
        }
        Edit::Change { rule, position } => {
            let at = place(position, stored.len())?;
            let (set, changed) = (read(&rule)?, id(&stored[at]));
            let mut rule = stored[at].clone();
            set.iter()
                .for_each(|(column, value)| rule[column] = value.clone());
            check_rule(engine, of, &rule, false).await?;
            let update = json!({"id": changed, "set": set});
            let told = [shown(&rule), shown(&stored[at])];
            (changed, told, "rules.update", update, Some(basis))
        }
        Edit::Move { position, to } => {
            let at = place(position, stored.len())?;
            let to = place(to, stored.len())?;
            let mut others = stored.clone();
            let moved = id(&others.remove(at));
            let after = json!({"id": moved, "after": after(&others, to)});
            let told = [shown(&stored[at]), None];
            (moved, told, "rules.move", after, None)
        }
        Edit::Delete { position } => {
            let at = place(position, stored.len())?;
            let gone = id(&stored[at]);
            let told = [None, shown(&stored[at])];
            (gone, told, "rules.delete", json!({"ids": [gone]}), None)
        }
    };
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Stored {
            of: Of::Rules(of),
            expected,
        },
        basis,
        guard: Box::new(|_| Ok(())),
        commands: vec![(command, params)],
    };
    let saved = write(engine, change).await?;
    let why_not = match of {
        Some(profile) => not_current(engine, profile)?,
        None => not_taken(engine, changed).await?.map(WhyNot::Pending),
    };
    let mut changed = rule_applied(engine, saved, why_not, changed).await;
    for (field, told) in [("rule", rule), ("was", was)] {
        changed = match told {
            Some(told) => changed.with(field, told),
            None => changed,
        };
    }
    Ok(changed.with("profile", name))
}

/// Tries each profile that takes the rule, one after the other and the current one first. One
/// that the Core refuses without the rule too says nothing against it.
async fn check_rule(engine: &Engine, of: Option<i64>, rule: &Json, is_new: bool) -> Answer<()> {
    let sources = &engine.sources;
    let profiles = sources.state.run(move |state| {
        let current = state.settings().current_profile();
        let mut all = rows(queries::all(&PROFILES)(&state.database.conn, Empty {})?);
        all.retain(|row| of.map_or_else(|| rules::takes_global(row), |of| id(row) == of));
        all.sort_by_key(|row| Some(id(row)) != current);
        Ok(all)
    });
    let (mut is_found, mut lacking) = (false, None);
    for profile in profiles.await? {
        let setup = || {
            let of = Some(id(&profile));
            let read = move |state: &mut State| {
                Ok(Setup::read(&state.database.conn, state.settings(), of)?)
            };
            sources.state.run(read)
        };
        let Some(strict) = setup().await?.with_rule(rule.clone(), is_new, true) else {
            continue;
        };
        let Err(why) = previews::check(sources, strict, None).await else {
            is_found = true;
            continue;
        };
        if of.is_some() {
            return Err(why);
        }
        let Some(stored) = setup().await?.with_rule(rule.clone(), is_new, false) else {
            continue;
        };
        let Err(refused) = previews::check(sources, stored, None).await else {
            lacking.get_or_insert(why);
            continue;
        };
        if previews::check(sources, setup().await?, None).await.is_ok() {
            let name = shown(id(&profile), text(&profile, "label"), text(&profile, "url"));
            let why = refused.message;
            return Err(no(format!(
                "Nothing was saved. The profile \"{name}\" would no longer load: {why}"
            )));
        }
    }
    if is_found {
        return Ok(());
    }
    let unknown = "Nothing was saved. No profile that loads takes this rule, so it cannot be \
        checked. Repair the profile first.";
    Err(lacking.unwrap_or_else(|| no(unknown)))
}

async fn rule_applied(
    engine: &Arc<Engine>,
    saved: Saved,
    why_not: Option<WhyNot>,
    rule: i64,
) -> Changed {
    let changed = applied(engine, saved, why_not, false).await;
    let left_out = engine.core.run().shown().status().left_out;
    let mut skipped = left_out.skipped_rules.iter();
    let why = if left_out.off_tailnet.contains(&rule) {
        Some("Tailscale is off, so the config goes without this rule until it is on.".into())
    } else {
        let skipped = skipped.find(|skipped| skipped.id == rule);
        skipped.map(|skipped| {
            let (kind, name) = match skipped.lacking {
                Lacking::RuleSet => ("rule set", &skipped.name),
                Lacking::SubRule => ("sub-rule", &skipped.name),
            };
            format!(
                "The current profile has no {kind} \"{name}\", so it goes without this rule \
                 until it has one."
            )
        })
    };
    match why {
        Some(why) if changed.in_effect => Changed {
            in_effect: false,
            why_not: Some(why),
            ..changed
        },
        _ => changed,
    }
}

/// Why the current profile goes without a global rule.
async fn not_taken(engine: &Engine, rule: i64) -> Answer<Option<String>> {
    let read = engine.sources.state.run(move |state| {
        let (conn, current) = (&state.database.conn, state.settings().current_profile());
        let Some(profile) = current else {
            return Ok(None);
        };
        let row = row(conn, &PROFILES, profile)?.unwrap_or_default();
        if !rules::takes_global(&row) {
            return Ok(Some(
                "The current profile is a custom one, which takes no global rules.".into(),
            ));
        }
        let left_out = queries::disabled_rules(conn, Profile { profile })?;
        let is_left_out = left_out.contains(&rule);
        Ok(is_left_out.then(|| "This rule is turned off for the current profile.".into()))
    });
    read.await
}

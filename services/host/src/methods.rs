use concord_message::{decode, encode};
use concord_proto::ApiError;
use rusqlite::Connection;
use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::value::RawValue;

#[cfg(test)]
use crate::api::CommandSpec;
use crate::files::Changes;
use crate::queries::Empty;
use crate::record::{Create, Update};
use crate::schema::{
    Table, CLASH_PROVIDERS, CUSTOM_PROXIES, ICON_SETS, MITM_MODULES, PROFILES, SCRIPTS,
};
use crate::settings::edits::Edits;
use crate::state::State;
use crate::usage::Usage;
use crate::{
    custom_import, deletion, groups, icons, modules, profiles, proxies, proxy_providers, queries,
    record, remembered, rule_sets, rules, scripts, Result,
};

pub(crate) type Run<T> =
    Box<dyn FnOnce(&mut T, Option<&RawValue>) -> std::result::Result<Vec<u8>, ApiError> + Send>;

pub(crate) enum Method {
    Command(Run<State>),
    /// Reads what was committed when it starts, beside a running command.
    Query(Run<Connection>),
    Usage(Run<Usage>),
}

pub(crate) fn find(name: &str) -> Option<Method> {
    Some(match name {
        "settings.edit" => command(|state, edits: Edits| Ok(state.edit(edits).map(drop)?)),
        "settings.flush" => command(|state, _: Empty| state.flush()),
        // The engine's takes its place wherever there is one, as in every app.
        #[cfg(feature = "blocking")]
        "state.restore" => command(crate::restore::run),
        _ => return row(name),
    })
}

/// Writes `row`, and for the interface that is written for the app `specs`,
/// which reads the same table with the `query`, `write` and others of `given`.
macro_rules! methods {
    ($($name:literal => $method:expr,)*) => {
        fn row(name: &str) -> Option<Method> {
            Some(match name {
                $($name => $method,)*
                _ => return None,
            })
        }

        #[cfg(test)]
        pub(crate) fn specs() -> Vec<CommandSpec> {
            use given::*;
            vec![$(given($name, $method)),*]
        }
    };
}

methods! {
    "dialers.list" => query(queries::dials),
    "dialers.set" => write(proxies::dial),
    "groups.count" => query(queries::group_count),
    "groups.delete" => write(deletion::groups),
    "groups.insert" => write(groups::insert),
    "groups.list" => query(queries::groups),
    "groups.move" => write(groups::place),
    "groups.names" => query(queries::group_names),
    "groups.update" => write(groups::update),
    "groups.users" => query(queries::provider_users),
    "icon_sets.delete" => write(icons::delete),
    "icon_sets.list" => query(queries::all(&ICON_SETS)),
    "icon_sets.reorder" => reorder(&ICON_SETS),
    "icon_sets.update" => write(icons::update),
    "icons.find" => query(icons::find),
    "icons.forget" => write(icons::forget),
    "modules.attach" => write_with_files(modules::attach),
    "modules.create" => write_with_files(modules::create),
    "modules.delete" => write_with_files(modules::delete),
    "modules.list" => query(queries::all(&MITM_MODULES)),
    "modules.reorder" => reorder(&MITM_MODULES),
    "modules.update" => write_with_files(modules::update),
    "overrides.names" => query(queries::override_names),
    "profiles.create" => command(profiles::create),
    "profiles.delete" => command(profiles::delete),
    "profiles.import" => write_with_files(custom_import::run),
    "profiles.reorder" => reorder(&PROFILES),
    "profiles.update" => write_with_files(profiles::update),
    "proxies.delete" => write(proxies::delete),
    "proxies.insert" => write(proxies::insert),
    "proxies.list" => query(queries::all(&CUSTOM_PROXIES)),
    "proxies.move" => write(proxies::place),
    "proxies.replace" => write(proxies::replace),
    "proxies.update" => write(proxies::update),
    "proxies.users" => query(queries::proxy_users),
    "proxy_providers.delete" => write(proxy_providers::delete),
    "proxy_providers.save" => write(proxy_providers::save),
    "remembered.put" => write(remembered::put),
    // Its rules come through `resources` alone, where the Core reads them first.
    "rule_sets.create" => write_with_files(|tx, files, set: Create| {
        rule_sets::create(tx, files, Create { file: None, ..set })
    }),
    "rule_sets.delete" => write_with_files(rule_sets::delete),
    "rule_sets.list" => query(queries::all(&CLASH_PROVIDERS)),
    "rule_sets.reorder" => reorder(&CLASH_PROVIDERS),
    "rule_sets.update" => write_with_files(|tx, files, set: Update| {
        rule_sets::update(tx, files, Update { file: None, ..set })
    }),
    "rule_sets.users" => query(queries::rule_set_users),
    "rules.added" => query(queries::added_rules),
    "rules.delete" => write(rules::delete),
    "rules.disable" => write(rules::disable),
    "rules.disabled" => query(queries::disabled_rules),
    "rules.insert" => write(rules::insert),
    "rules.list" => query(queries::rules),
    "rules.move" => write(rules::place),
    "rules.replace" => write(rules::replace),
    "rules.update" => write(rules::update),
    "scripts.create" => write_with_files(scripts::create),
    "scripts.delete" => write_with_files(scripts::delete),
    "scripts.list" => query(queries::all(&SCRIPTS)),
    "scripts.reorder" => reorder(&SCRIPTS),
    "scripts.update" => write_with_files(scripts::update),
    "state.sweep" => command(|state, _: Empty| state.database.sweep()),
    "usage.days" => usage(Usage::days),
    "usage.hours" => usage(Usage::hours),
    "usage.name_count" => usage(Usage::name_count),
    "usage.ranking" => usage(Usage::ranking),
    "usage.recorded" => usage(Usage::recorded),
}

fn reorder(table: &'static Table) -> Method {
    write(|tx, order| record::reorder(tx, table, &order))
}

fn query<P, R>(read: impl FnOnce(&Connection, P) -> Result<R> + Send + 'static) -> Method
where
    P: DeserializeOwned + 'static,
    R: Serialize + 'static,
{
    Method::Query(Box::new(move |conn, params| {
        encode(&read(conn, decode(params)?)?)
    }))
}

fn usage<P, R>(read: impl FnOnce(&mut Usage, P) -> Result<R> + Send + 'static) -> Method
where
    P: DeserializeOwned + 'static,
    R: Serialize + 'static,
{
    Method::Usage(Box::new(move |usage, params| {
        encode(&read(usage, decode(params)?)?)
    }))
}

fn write<P, R>(change: impl FnOnce(&Connection, P) -> Result<R> + Send + 'static) -> Method
where
    P: DeserializeOwned + 'static,
    R: Serialize + 'static,
{
    write_with_files(|tx, _, params| change(tx, params))
}

fn write_with_files<P, R>(
    change: impl FnOnce(&Connection, &mut Changes, P) -> Result<R> + Send + 'static,
) -> Method
where
    P: DeserializeOwned + 'static,
    R: Serialize + 'static,
{
    command(|state, params| state.write(|tx, files| change(tx, files, params)))
}

fn command<P, R>(run: impl FnOnce(&mut State, P) -> Result<R> + Send + 'static) -> Method
where
    P: DeserializeOwned + 'static,
    R: Serialize + 'static,
{
    Method::Command(Box::new(move |state, params| {
        encode(&run(state, decode(params)?)?)
    }))
}

/// What each method is given. Its answer the app reads by hand, which samples guard.
#[cfg(test)]
mod given {
    use schemars::JsonSchema;

    use super::*;
    use crate::api::SchemaOf;

    pub fn given(name: &'static str, params: SchemaOf) -> CommandSpec {
        let answer: SchemaOf = |all| all.subschema_for::<serde_json::Value>();
        CommandSpec {
            name,
            params,
            answer,
        }
    }

    pub fn reorder(_: &Table) -> SchemaOf {
        |all| all.subschema_for::<record::Order>()
    }

    pub fn query<P: JsonSchema, R>(_: impl FnOnce(&Connection, P) -> Result<R>) -> SchemaOf {
        |all| all.subschema_for::<P>()
    }

    pub fn usage<P: JsonSchema, R>(_: impl FnOnce(&mut Usage, P) -> Result<R>) -> SchemaOf {
        |all| all.subschema_for::<P>()
    }

    pub fn write<P: JsonSchema, R>(_: impl FnOnce(&Connection, P) -> Result<R>) -> SchemaOf {
        |all| all.subschema_for::<P>()
    }

    pub fn write_with_files<P: JsonSchema, R>(
        _: impl FnOnce(&Connection, &mut Changes, P) -> Result<R>,
    ) -> SchemaOf {
        |all| all.subschema_for::<P>()
    }

    pub fn command<P: JsonSchema, R>(_: impl FnOnce(&mut State, P) -> Result<R>) -> SchemaOf {
        |all| all.subschema_for::<P>()
    }
}

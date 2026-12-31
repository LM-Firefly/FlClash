//! What can be asked and done without the app's pages. The user asks from the command line and an
//! assistant by MCP, and each thing is done here once: who asks only decides what is shown, and
//! whether a change is let through in the very turn that stores it.

#[cfg(queried)]
mod captures;
mod given;
mod items;
#[cfg(queried)]
mod live;
mod modules;
mod plain;
mod profiles;
mod rules;
mod switches;
#[cfg(test)]
mod tests;
mod updates;
mod writing;

use std::sync::Arc;

use concord_proto::ApiError;
use futures_util::future::{BoxFuture, FutureExt};
use query::offered::Needs;
use query::View;
use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::{json, Map, Value as Json};

#[cfg(queried)]
pub(super) use given::GROUP_NEEDED;
use given::{Name, Named};
#[cfg(any(test, extension))]
pub(crate) use modules::handed;
pub(super) use plain::of_config;
#[cfg(any(test, extension))]
pub(super) use updates::Results;
pub(crate) use writing::{profile_version, RUNS_WITHIN};

use super::control::Engine;
#[cfg(desktop)]
use super::control::{ask, Command};
#[cfg(queried)]
use super::query::{Nodes, Period, Pick, Search};
#[cfg(queried)]
use crate::queries::Empty;
use crate::run::status::now;
use crate::settings::Settings;
use crate::state::State;
use crate::updates::Still;

type Answer<T> = Result<T, ApiError>;
type Act = fn(Arc<Engine>, Asker, Json) -> BoxFuture<'static, Answer<Json>>;

pub(crate) const IS_OFF: &str = "editing_off";
pub(crate) const IS_STALE: &str = "stale";
pub(crate) const IS_LATE: &str = "late";
const LATE: &str = "It took too long to check this, and nothing was saved. Try again.";
/// Why the arguments do not say what to do.
pub(crate) const UNCLEAR: [&str; 4] = [
    query::AMBIGUOUS_NAME,
    given::GROUP_NEEDED,
    given::NOT_A_SUBSCRIPTION,
    given::NOT_CUSTOM,
];

#[derive(Clone, Copy)]
pub(crate) enum Asker {
    /// Any client of the same user on this device.
    #[cfg(desktop)]
    Owner,
    /// Nothing is saved for it after `until`, in Unix milliseconds.
    Assistant { until: Option<u64> },
}

/// Whether something may be stored for who asks, to be checked in the turn that stores it.
#[derive(Clone, Copy)]
pub(crate) struct Permit {
    asker: Asker,
    needs: Needs,
}

impl Asker {
    fn is_owner(self) -> bool {
        match self {
            #[cfg(desktop)]
            Asker::Owner => true,
            Asker::Assistant { .. } => false,
        }
    }

    /// Read anew each time, for the user may take the trust back.
    pub fn view(self, settings: &Settings) -> View {
        match self.is_owner() || settings.mcp()["allowEditing"] == true {
            true => View::Whole,
            false => View::Masked,
        }
    }

    pub fn permit(self, needs: Needs) -> Permit {
        Permit { asker: self, needs }
    }

    pub(super) fn sees(self, engine: &Engine) -> Answer<View> {
        if self.is_owner() {
            return Ok(View::Whole);
        }
        let (settings, _) = engine.sources.shown()?;
        Ok(self.view(&settings))
    }
}

impl Permit {
    pub fn check(self, state: &State) -> Answer<()> {
        self.allowed(&state.settings())?;
        match self.asker {
            Asker::Assistant { until: Some(until) } if now() > until => {
                Err(ApiError::rejected_because(IS_LATE, LATE))
            }
            _ => Ok(()),
        }
    }

    pub fn still(self) -> Still {
        Arc::new(move |state, _| self.check(state))
    }

    fn allowed(self, settings: &Settings) -> Answer<()> {
        if self.needs == Needs::Trust && self.asker.view(settings) == View::Masked {
            let why = "The user lets no assistant change anything";
            return Err(ApiError::rejected_because(IS_OFF, why));
        }
        Ok(())
    }
}

macro_rules! asked {
    ($($(#[$on:meta])? $name:literal: $given:ty = $act:expr;)*) => {
        fn find_act(name: &str) -> Option<Act> {
            Some(match name {
                $($(#[$on])? $name => |engine, asker, given| {
                    let done = async move {
                        let given: $given = taken(given)?;
                        told($act(&engine, asker, given).await?)
                    };
                    done.boxed()
                },)*
                _ => return None,
            })
        }

        #[cfg(test)]
        pub(crate) const NAMES: &[&str] = &[$($name),*];
    };
}

asked! {
    "asked.rules.list": given::RulesAsked = rules::list;
    "asked.rules.add": given::AddRule = rules::add;
    "asked.rules.change": given::ChangeRule = rules::change;
    "asked.rules.move": given::MoveRule = rules::place;
    "asked.rules.delete": given::DeleteRule = rules::delete;
    "asked.rules.switch": given::SwitchRule = rules::switch;
    "asked.rule_sets.update": given::Which = rules::update_rule_sets;
    "asked.rule_sets.add": given::AddRuleSet = rules::add_rule_set;
    "asked.modules.list": given::Nothing = modules::list;
    "asked.modules.read": given::One = modules::read;
    "asked.modules.add": given::AddModule = modules::add;
    "asked.modules.edit": given::EditModule = modules::edit;
    "asked.modules.switch": given::SwitchModule = modules::switch;
    "asked.modules.delete": given::DeleteModule = modules::delete;
    "asked.profiles.edit": given::EditProfile = profiles::edit;
    "asked.profiles.add": given::AddProfile = profiles::add;
    "asked.profiles.create": given::CreateProfile = profiles::create;
    "asked.profiles.rename": given::RenameProfile = profiles::rename;
    "asked.profiles.delete": given::DeleteProfile = profiles::delete;
    "asked.items.list": given::ItemsAsked = items::list;
    "asked.items.edit": Map<String, Json> = items::edit;
    "asked.mode.set": given::SetMode = switches::set_mode;
    "asked.captures.switch": given::Turn = switches::capture;
    "asked.core_logs.switch": given::Turn = switches::core_logs;
    #[cfg(desktop)]
    "asked.tun.switch": given::Turn = switches::tun;
    #[cfg(desktop)]
    "asked.system_proxy.switch": given::Turn = switches::system_proxy;
    #[cfg(queried)]
    "asked.captures.list": query::captures::Search = captures::list;
    #[cfg(queried)]
    "asked.captures.read": given::ReadCapture = captures::read;
    #[cfg(queried)]
    "asked.connections.close": query::asked::CloseConnections = live::close_connections;
    #[cfg(queried)]
    "asked.exit_ip": given::FindExit = live::exit_ip;
    #[cfg(queried)]
    "asked.dns.query": given::LookUp = live::look_up;
    #[cfg(queried)]
    "asked.dns.clear": given::Nothing = live::clear_dns;
    #[cfg(queried)]
    "asked.tailnet.status": given::Nothing = live::tailnet;
    "profiles.use": Name = profiles::switch_to;
    "profiles.refresh": Named = profiles::refresh;
    "query.profile": Named = profiles::content;
    #[cfg(queried)]
    "query.profiles": Empty = Engine::all_profiles;
    #[cfg(queried)]
    "query.status": Empty = Engine::status;
    #[cfg(queried)]
    "query.proxies": Nodes = Engine::proxies;
    #[cfg(queried)]
    "query.rules": Search = Engine::rules;
    #[cfg(queried)]
    "query.route": query::asked::Destination = Engine::route;
    #[cfg(queried)]
    "query.traffic": Period = Engine::traffic;
    #[cfg(queried)]
    "query.connections": Search = Engine::open_connections;
    #[cfg(queried)]
    "query.requests": Search = Engine::all_connections;
    #[cfg(queried)]
    "query.dns": Search = Engine::dns_lookups;
    #[cfg(queried)]
    "query.logs": Search = Engine::log_lines;
    #[cfg(queried)]
    "proxies.pick": Pick = Engine::pick_named;
    #[cfg(queried)]
    "proxies.test": Nodes = Engine::test_named;
}

fn taken<T: DeserializeOwned>(given: Json) -> Answer<T> {
    let given = if given.is_null() { json!({}) } else { given };
    serde_json::from_value(given).map_err(|error| ApiError::invalid_params(error.to_string()))
}

fn told(answer: impl Serialize) -> Answer<Json> {
    serde_json::to_value(answer).map_err(internal)
}

fn internal(error: impl ToString) -> ApiError {
    ApiError::internal(error.to_string())
}

/// To be changed where it is, not to be there twice.
fn name_taken(why: impl Into<String>) -> ApiError {
    ApiError::conflict("name_taken", why)
}

fn no(why: impl Into<String>) -> ApiError {
    ApiError::rejected_because("refused", why)
}

/// For the user's own clients.
#[cfg(desktop)]
pub(super) fn find(name: &str) -> Option<Command> {
    let act = find_act(name)?;
    Some(ask(move |engine, given| act(engine, Asker::Owner, given)))
}

pub(crate) async fn call(
    engine: &Arc<Engine>,
    asker: Asker,
    name: &str,
    given: Json,
) -> Answer<Json> {
    let offered = query::offered::offered(name);
    let offered = offered.ok_or_else(|| ApiError::unsupported_method(name))?;
    let (settings, _) = engine.sources.shown()?;
    asker.permit(offered.needs).allowed(&settings)?;
    let act = find_act(name).ok_or_else(|| ApiError::unsupported_method(name))?;
    act(engine.clone(), asker, given).await
}

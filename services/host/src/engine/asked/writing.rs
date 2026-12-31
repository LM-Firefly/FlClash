//! How a change is stored: by the app's own commands on rows, in one turn of the state with every
//! question of whether it still may be.

use std::io;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::ApiError;
use serde::{Deserialize, Serialize};
use serde_json::value::to_raw_value;
use serde_json::{json, Map, Value as Json};
use sha2::{Digest, Sha256};
use tokio::time::timeout;

use super::given::Changed;
use super::{internal, modules, Answer, Asker, Permit, IS_STALE};
use crate::engine::control::Engine;
use crate::files::{hex, profile_entries, read_text, resolve, script_entry};
use crate::follow::ids;
use crate::making::digest_of;
use crate::methods::{self, Method, Run};
use crate::profiles::shown;
use crate::proxies;
use crate::queries::{self, Names, Rules};
use crate::recipe::{id, row, rows, text};
use crate::rows;
use crate::schema::{
    quoted, Table, CLASH_PROVIDERS, CUSTOM_PROXIES, DISABLED_RULES, PROFILES, PROXY_DIALERS,
    PROXY_GROUPS, RULES, SCRIPTS,
};
use crate::state::State;
use crate::{Error, Result};

pub(crate) const RUNS_WITHIN: Duration = Duration::from_secs(30);

const STALE: &str = "It changed since that version was read, and nothing was saved. Read it again \
    and make the change to what is there now.";

pub(super) enum WhyNot {
    /// The current profile goes without what was changed.
    Unused(&'static str),
    Pending(String),
}

const OF_A_PROFILE: [&Table; 4] = [&RULES, &DISABLED_RULES, &PROXY_GROUPS, &PROXY_DIALERS];
/// What of a profile is only shown, or told by its download.
const NOT_ITS_OWN: [&str; 4] = [
    "current_group_name",
    "unfold_set",
    "last_update_date",
    "subscription_info",
];

pub(super) type Guard = Box<dyn FnOnce(&State) -> Result<()> + Send>;

pub(super) struct Write {
    pub permit: Permit,
    pub over: Over,
    pub basis: Option<Basis>,
    /// What is only right or wrong in the turn itself: a name still free, a row no one uses.
    pub guard: Guard,
    /// Each is a transaction of its own.
    pub commands: Vec<(&'static str, Json)>,
}

pub(super) enum Over {
    Adds(Of),
    Stored { of: Of, expected: String },
}

#[derive(Clone, Copy)]
pub(super) enum Of {
    /// Those of a profile, or the global ones.
    Rules(Option<i64>),
    Module(i64),
    Text(i64),
    Whole(i64),
    Script(i64),
    Node(i64),
    RuleSet(i64),
}

/// What a check looked at and no version covers.
pub(super) struct Basis {
    profile: Option<i64>,
    script: Option<i64>,
    digest: String,
}

#[derive(Deserialize, Serialize)]
pub(super) struct Saved {
    /// Of what is there after the change; None once that is deleted.
    pub version: Option<String>,
    /// Fewer than the commands where a later one failed, which leaves the first done.
    pub answers: Vec<Json>,
}

/// Names what was read, the thing itself included, so that a change is made to nothing else.
pub(super) fn version(of: Json) -> String {
    hex(&Sha256::digest(of.to_string()))[..16].to_owned()
}

pub(crate) fn profile_version(id: i64, text: &str) -> String {
    version(json!(["profile", id, text]))
}

pub(super) fn rules_version(of: Option<i64>, rules: &[Json]) -> String {
    version(json!(["rules", of, rules]))
}

pub(super) fn stale() -> ApiError {
    ApiError::rejected_because(IS_STALE, STALE)
}

/// The version a change is made to. An assistant has to tell which one it read; the user, who
/// typed the command just now, means what is there.
pub(super) fn expected(asker: Asker, given: Option<String>, now: String) -> Answer<String> {
    match (given, asker) {
        (Some(given), _) if given != now => Err(stale()),
        (None, asker) if !asker.is_owner() => {
            Err(ApiError::invalid_field("version", "version is missing"))
        }
        _ => Ok(now),
    }
}

fn digest(path: &Path) -> Result<Option<String>> {
    match digest_of(path) {
        Ok(digest) => Ok(Some(digest)),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(Error::io(path)(error)),
    }
}

pub(super) fn whole_version(state: &State, profile: i64) -> Result<Option<String>> {
    let conn = &state.database.conn;
    let Some(Json::Object(mut own)) = row(conn, &PROFILES, profile)? else {
        return Ok(None);
    };
    own.retain(|column, _| !NOT_ITS_OWN.contains(&column.as_str()));
    let mut with_it = vec![];
    for table in OF_A_PROFILE {
        let key = quoted(table.key.iter().copied());
        let clause = format!("WHERE profile_id = ? ORDER BY {key}");
        with_it.push(json!(rows::read(conn, table, &clause, [profile])?));
    }
    let [entry, _] = profile_entries(profile);
    let text = match own["type"] == "custom" {
        // The one it has is made from its rows.
        true => None,
        false => digest(&resolve(&state.database.home.files, &entry))?,
    };
    Ok(Some(version(json!(["whole", own, with_it, text]))))
}

fn script_version(state: &State, script: i64) -> Result<Option<String>> {
    let conn = &state.database.conn;
    let Some(row) = row(conn, &SCRIPTS, script)? else {
        return Ok(None);
    };
    let path = resolve(&state.database.home.files, &script_entry(script));
    let users = format!("SELECT id FROM profiles WHERE script_id = {script} ORDER BY id");
    let of = json!([
        "script",
        script,
        row["label"],
        row["url"],
        digest(&path)?,
        ids(conn, &users)?
    ]);
    Ok(Some(version(of)))
}

fn node_version(state: &State, node: i64) -> Result<Option<String>> {
    let conn = &state.database.conn;
    let Some(row) = row(conn, &CUSTOM_PROXIES, node)? else {
        return Ok(None);
    };
    let clause = "WHERE proxy_id = ? ORDER BY profile_id";
    let dialers = rows::read(conn, &PROXY_DIALERS, clause, [node])?;
    let mut users = queries::proxy_users(conn, Names::of([proxies::name(&row["definition"])]))?;
    users.sort_unstable();
    let of = json!(["node", node, row["definition"], dialers, users]);
    Ok(Some(version(of)))
}

impl Of {
    pub fn version(self, state: &State) -> Result<Option<String>> {
        let conn = &state.database.conn;
        match self {
            Of::Rules(profile) => {
                let rules = rows(queries::rules(conn, Rules { profile })?);
                Ok(Some(rules_version(profile, &rules)))
            }
            Of::Module(id) => modules::version_of(state, id),
            Of::Text(id) => {
                let [entry, _] = profile_entries(id);
                let text = read_text(&resolve(&state.database.home.files, &entry))?;
                Ok(text.map(|text| profile_version(id, &text)))
            }
            Of::Whole(id) => whole_version(state, id),
            Of::Script(id) => script_version(state, id),
            Of::Node(id) => node_version(state, id),
            Of::RuleSet(id) => Ok(row(conn, &CLASH_PROVIDERS, id)?.map(version)),
        }
    }
}

/// To be taken in the turn that reads what is checked: `profile` whole, all that others are named
/// by, and `script`.
pub(super) fn basis(state: &State, profile: Option<i64>, script: Option<i64>) -> Result<Basis> {
    let conn = &state.database.conn;
    let all = |table| rows::read(conn, table, "ORDER BY id", []).map(rows);
    let nodes = all(&CUSTOM_PROXIES)?.into_iter();
    let nodes = nodes.map(|node| json!([id(&node), node["definition"]]));
    let sets = all(&CLASH_PROVIDERS)?.into_iter();
    let sets = sets.map(|set| json!([id(&set), set["label"], set["url"]]));
    let profiles = all(&PROFILES)?.into_iter().map(|profile| {
        let name = shown(id(&profile), text(&profile, "label"), text(&profile, "url"));
        json!([id(&profile), name, profile["type"]])
    });
    let of_script = match script {
        Some(id) => row(conn, &SCRIPTS, id)?.map(|_| {
            let path = resolve(&state.database.home.files, &script_entry(id));
            digest(&path)
        }),
        None => None,
    };
    let digest = version(json!([
        profile
            .map(|profile| whole_version(state, profile))
            .transpose()?,
        nodes.collect::<Vec<_>>(),
        sets.collect::<Vec<_>>(),
        profiles.collect::<Vec<_>>(),
        of_script.transpose()?,
    ]));
    Ok(Basis {
        profile,
        script,
        digest,
    })
}

impl Basis {
    fn holds(&self, state: &State) -> Result<bool> {
        Ok(basis(state, self.profile, self.script)?.digest == self.digest)
    }
}

fn done(state: &mut State, name: &str, params: &Json) -> Answer<Json> {
    let Some(Method::Command(run)) = methods::find(name) else {
        return Err(ApiError::unsupported_method(name));
    };
    let params = to_raw_value(params).map_err(internal)?;
    let answer = run(state, Some(&params))?;
    match serde_json::from_slice(&answer).map_err(internal)? {
        Json::Bool(false) => Err(stale()),
        answer => Ok(answer),
    }
}

/// In one turn of the state, so that nothing comes between a look and the change.
pub(super) async fn write(engine: &Arc<Engine>, write: Write) -> Answer<Saved> {
    let Write {
        permit,
        over,
        basis,
        guard,
        commands,
    } = write;
    let run: Run<State> = Box::new(move |state, _| {
        guard(state)?;
        match basis {
            Some(basis) if !basis.holds(state)? => return Err(stale()),
            _ => {}
        }
        let of = match over {
            Over::Adds(of) => of,
            Over::Stored { of, expected } if of.version(state)?.as_ref() == Some(&expected) => of,
            Over::Stored { .. } => return Err(stale()),
        };
        permit.check(state)?;
        let mut answers = vec![];
        for (name, params) in commands {
            match done(state, name, &params) {
                Ok(answer) => answers.push(answer),
                Err(error) if answers.is_empty() => return Err(error),
                Err(error) => {
                    state.log(&format!("{name} after a change was saved: {error}"));
                    break;
                }
            }
        }
        let version = of.version(state).unwrap_or_else(|error| {
            state.log(&format!("read what was saved: {error}"));
            None
        });
        Ok(json!(Saved { version, answers }).to_string().into_bytes())
    });
    #[derive(Deserialize)]
    struct Done {
        result: Saved,
    }
    let answer = engine.command(run, None).await?;
    let done: Done = serde_json::from_slice(&answer).map_err(internal)?;
    Ok(done.result)
}

pub(super) async fn applied(
    engine: &Arc<Engine>,
    saved: Saved,
    why_not: Option<WhyNot>,
    force: bool,
) -> Changed {
    let why_not = match why_not {
        Some(why) => Some(why),
        None if engine.sources.relay.caller().is_none() => {
            let why = "FlClash is not running. The next start takes it.";
            Some(WhyNot::Pending(why.into()))
        }
        None => match timeout(RUNS_WITHIN, engine.clone().run_stored(force)).await {
            Ok(applied) => applied.err().map(|error| WhyNot::Pending(error.message)),
            Err(_) => {
                let why = "FlClash takes long. Ask for its status in a while.";
                Some(WhyNot::Pending(why.into()))
            }
        },
    };
    let (used, why_not) = match why_not {
        Some(WhyNot::Unused(why)) => (false, Some(why.to_owned())),
        Some(WhyNot::Pending(why)) => (true, Some(why)),
        None => (true, None),
    };
    Changed {
        saved: true,
        version: saved.version,
        in_effect: why_not.is_none(),
        used,
        why_not,
        beside: Map::new(),
    }
}

pub(super) fn not_current(engine: &Engine, profile: i64) -> Answer<Option<WhyNot>> {
    let (settings, _) = engine.sources.shown()?;
    let is_current = settings.current_profile() == Some(profile);
    Ok((!is_current).then_some(WhyNot::Unused("It is not the current profile.")))
}

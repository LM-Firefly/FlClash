use std::sync::Arc;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use mcp::tools::{
    self, head, page, shorten, text_of, tool, Effect, Kind, Param, Tool, LIMIT, OFFSET, SECTION,
};
use mcp::{live, stored, Ended, Failed};
use query::offered::needs_trust;
use query::{captures, View, LISTED};
use serde_json::value::to_raw_value;
use serde_json::{json, Map, Value as Json};
use tokio::task::spawn_blocking;
use tokio::time::{sleep, timeout};

use crate::engine::asked::{self, profile_version, Asker, RUNS_WITHIN};
use crate::engine::asked::{IS_LATE, IS_OFF, IS_STALE, UNCLEAR};
use crate::engine::control::{find, Engine};
use crate::mask;
use crate::settings::Settings;

const MOST_DAYS: u64 = 366;
const ASKED_EVERY: Duration = Duration::from_millis(250);
const CLOSING: &str = "FlClash is closing";

type Given = Map<String, Json>;
pub(super) type Called<T = Vec<String>> = Result<T, Failed>;

fn failed(error: ApiError) -> Failed {
    let ended = match &error.data {
        ErrorData::InvalidParams { .. } | ErrorData::NotFound { .. } => Ended::Arguments,
        ErrorData::Rejected { reason, .. } => match reason.as_deref() {
            Some(IS_OFF) => Ended::Off,
            Some(IS_STALE) => Ended::Stale,
            Some(IS_LATE) => Ended::Late,
            Some(reason) if UNCLEAR.contains(&reason) => Ended::Arguments,
            _ => Ended::Refused,
        },
        ErrorData::Conflict { state } if state.as_deref() == Some("name_taken") => Ended::Refused,
        ErrorData::Timeout { .. } => Ended::Late,
        _ => Ended::Other,
    };
    let why = match ended {
        Ended::Off => stored::OFF.to_owned(),
        _ => error.message,
    };
    Failed(ended, why)
}

/// Which commands of the host a tool stands for.
#[derive(Clone, Copy)]
pub(super) enum Act {
    /// Starts or stops it, and waits for that.
    Run(bool),
    One(&'static str),
    /// The one for the value of this argument.
    By(&'static str, &'static [(&'static str, &'static str)]),
}

pub(super) type Entry = (Tool, Act);

const fn read(
    name: &'static str,
    act: Act,
    params: &'static [Param],
    about: &'static str,
) -> Entry {
    (tool(name, Effect::Reads, params, about), act)
}

pub(super) const TOOLS: &[Entry] = &[
    (tools::STATUS, Act::One("query.status")),
    read(
        "list_profiles",
        Act::One("query.profiles"),
        &[],
        "The profiles, which one is current, when each was updated and the traffic left in it.",
    ),
    (tools::LIST_PROXIES, Act::One("query.proxies")),
    (tools::SEARCH_RULES, Act::One("query.rules")),
    (tools::MATCH_RULE, Act::One("query.route")),
    read(
        "traffic",
        Act::One("query.traffic"),
        &[
            (
                "days",
                Kind::Whole(1, MOST_DAYS),
                false,
                "The last so many days, today included. 1 unless given.",
            ),
            (
                "by",
                Kind::Word(&["app", "domain", "host", "node"]),
                false,
                "Also ranks what used the most.",
            ),
            LIMIT,
        ],
        "How much traffic was used, by day.",
    ),
    read(
        "read_profile",
        Act::One("query.profile"),
        &[stored::PROFILE, SECTION, OFFSET],
        "The YAML of a profile as it is stored. Passwords, keys and links are shown as \
                \"***\" or cut short unless the user allows viewing them.",
    ),
    (tools::LIST_CONNECTIONS, Act::One("query.connections")),
    (tools::LIST_REQUESTS, Act::One("query.requests")),
    (tools::LIST_DNS_QUERIES, Act::One("query.dns")),
    (tools::LIST_LOGS, Act::One("query.logs")),
    (
        tool(
            "start",
            Effect::Controls,
            &[],
            "Starts FlClash. While it runs, traffic can go through it.",
        ),
        Act::Run(true),
    ),
    (tools::STOP, Act::Run(false)),
    (stored::USE_PROFILE, Act::One("profiles.use")),
    (stored::UPDATE_PROFILES, Act::One("profiles.refresh")),
    (tools::USE_PROXY, Act::One("proxies.pick")),
    (tools::TEST_PROXIES, Act::One("proxies.test")),
    (stored::LIST_ADDED_RULES, Act::One("asked.rules.list")),
    (stored::LIST_MODULES, Act::One("asked.modules.list")),
    (stored::READ_MODULE, Act::One("asked.modules.read")),
    (stored::ADD_RULE, Act::One("asked.rules.add")),
    (stored::CHANGE_RULE, Act::One("asked.rules.change")),
    (stored::MOVE_RULE, Act::One("asked.rules.move")),
    (stored::DELETE_RULE, Act::One("asked.rules.delete")),
    (stored::ADD_MODULE, Act::One("asked.modules.add")),
    (stored::EDIT_MODULE, Act::One("asked.modules.edit")),
    (stored::SWITCH_MODULE, Act::One("asked.modules.switch")),
    (stored::DELETE_MODULE, Act::One("asked.modules.delete")),
    (stored::EDIT_PROFILE, Act::One("asked.profiles.edit")),
    (stored::SWITCH_RULE, Act::One("asked.rules.switch")),
    (stored::UPDATE_RULE_SETS, Act::One("asked.rule_sets.update")),
    (
        stored::MANAGE_PROFILES,
        Act::By(
            "action",
            &[
                ("add", "asked.profiles.add"),
                ("create", "asked.profiles.create"),
                ("rename", "asked.profiles.rename"),
                ("delete", "asked.profiles.delete"),
            ],
        ),
    ),
    (stored::LIST_ITEMS, Act::One("asked.items.list")),
    (stored::EDIT_ITEM, Act::One("asked.items.edit")),
    (stored::SET_MODE, Act::One("asked.mode.set")),
    (live::LIST_CAPTURES, Act::One("asked.captures.list")),
    (live::READ_CAPTURE, Act::One("asked.captures.read")),
    (stored::SWITCH_CAPTURE, Act::One("asked.captures.switch")),
    (stored::SWITCH_CORE_LOGS, Act::One("asked.core_logs.switch")),
    (stored::ADD_RULE_SET, Act::One("asked.rule_sets.add")),
    #[cfg(desktop)]
    (stored::SWITCH_TUN, Act::One("asked.tun.switch")),
    #[cfg(desktop)]
    (
        stored::SWITCH_SYSTEM_PROXY,
        Act::One("asked.system_proxy.switch"),
    ),
    (live::CLOSE_CONNECTIONS, Act::One("asked.connections.close")),
    (
        live::DIAGNOSE,
        Act::By(
            "check",
            &[
                ("exit_ip", "asked.exit_ip"),
                ("dns", "asked.dns.query"),
                ("tailscale", "asked.tailnet.status"),
            ],
        ),
    ),
    (live::CLEAR_DNS_CACHE, Act::One("asked.dns.clear")),
];

/// Each tool with each command it stands for.
#[cfg(test)]
pub(crate) fn commands() -> Vec<(&'static str, &'static str)> {
    let commands = |(tool, act): &Entry| {
        let commands = match act {
            Act::Run(true) => vec!["run.start"],
            Act::Run(false) => vec!["run.stop"],
            Act::One(command) => vec![*command],
            Act::By(_, commands) => commands.iter().map(|(_, command)| *command).collect(),
        };
        let name = tool.name;
        commands.into_iter().map(move |command| (name, command))
    };
    TOOLS.iter().flat_map(commands).collect()
}

#[derive(Clone)]
pub(super) struct Tools(Arc<Engine>, Asker);

impl Tools {
    #[cfg(any(test, queried))]
    pub fn new(engine: Arc<Engine>) -> Self {
        Tools(engine, Asker::Assistant { until: None })
    }

    /// Saves nothing after `last`, in Unix milliseconds.
    #[cfg(any(extension, all(test, unix)))]
    pub fn until(engine: Arc<Engine>, last: u64) -> Self {
        Tools(engine, Asker::Assistant { until: Some(last) })
    }

    #[cfg(any(test, queried))]
    pub fn engine(&self) -> &Arc<Engine> {
        &self.0
    }

    /// None once the state is closed.
    pub fn settings(&self) -> Option<Settings> {
        self.0.sources.shown().ok().map(|(settings, _)| settings)
    }

    fn view(&self) -> Option<View> {
        self.settings().map(|settings| self.1.view(&settings))
    }

    /// The only way out: whatever is answered has passed what the user lets the assistant see.
    pub async fn done(&self, entry: &Entry, given: &Json) -> Called {
        let view = self.view().ok_or(CLOSING)?;
        let (ended, said) = match self.answered(entry, given, view).await {
            Ok(texts) => (Ended::Off, Ok(texts)),
            Err(Failed(ended, why)) => (ended, Err(why)),
        };
        let reads = matches!(entry.0.effect, Effect::Reads | Effect::Asks);
        let now = self.view().unwrap_or(View::Masked);
        let said = view.said(now, reads, said);
        said.map_err(|why| Failed(ended, why))
    }

    async fn answered(&self, (tool, act): &Entry, given: &Json, view: View) -> Called {
        if view == View::Masked && needs_trust(tool.name) {
            return Err(Failed(Ended::Off, stored::OFF.into()));
        }
        let given = tool.taken(given);
        let mut given = given.map_err(|why| Failed(Ended::Arguments, why))?;
        let command = match *act {
            Act::Run(on) => return Ok(vec![self.run(on).await?.to_string()]),
            Act::One(command) => command,
            Act::By(argument, commands) => {
                let value = given.shift_remove(argument).unwrap_or_default();
                let found = commands.iter().find(|(known, _)| value == *known);
                found.ok_or("FlClash cannot do this here")?.1
            }
        };
        if command == "query.profile" {
            return self.read(&given, view).await;
        }
        let limit = tool.params.iter().any(|(name, ..)| *name == LIMIT.0);
        let limit = limit.then(|| given.get(LIMIT.0).and_then(Json::as_u64));
        let offset = given.shift_remove(OFFSET.0).as_ref().and_then(Json::as_u64);
        let is_base64 = given.get("base64") == Some(&true.into())
            && given.get("part") != Some(&"summary".into());
        let mut answer = self.ask(command, given.into()).await?;
        if let Some(limit) = limit {
            shorten(&mut answer, limit.unwrap_or(LISTED as u64));
        }
        let text = answer.as_object_mut();
        let Some(Json::String(text)) = text.and_then(|answer| answer.shift_remove("text")) else {
            return Ok(vec![answer.to_string()]);
        };
        let offset = usize::try_from(offset.unwrap_or_default()).unwrap_or(usize::MAX);
        let (page, size, next) = match is_base64 {
            true => captures::page(&text, offset)?,
            false => {
                let (page, next) = page(&text, offset)?;
                (page.to_owned(), text.len(), next)
            }
        };
        answer["size"] = size.into();
        answer["next_offset"] = json!(next);
        Ok(vec![answer.to_string(), page])
    }

    async fn ask(&self, command: &str, given: Json) -> Called<Json> {
        let answer = asked::call(&self.0, self.1, command, given).await;
        answer.map_err(failed)
    }

    async fn order(&self, command: &str, params: Json) -> Called<()> {
        let find = find(command).ok_or("FlClash cannot do this here")?;
        let params = to_raw_value(&params).map_err(|error| error.to_string())?;
        let answer = find(&self.0, Some(params)).await;
        answer.map(drop).map_err(failed)
    }

    /// Answers the status once the run is as asked.
    async fn run(&self, on: bool) -> Called<Json> {
        let mut status = self.ask("query.status", json!({})).await?;
        if !(status["settled"] == true && status["running"] == on) {
            let (command, params) = match on {
                true => ("run.start", json!({"quiet": true})),
                false => ("run.stop", json!({})),
            };
            self.order(command, params).await?;
            let settling = async {
                loop {
                    status = self.ask("query.status", json!({})).await?;
                    if status["settled"] == true {
                        return Ok::<_, Failed>(());
                    }
                    sleep(ASKED_EVERY).await;
                }
            };
            let settled = timeout(RUNS_WITHIN, settling).await;
            settled.map_err(|_| {
                let why = "FlClash takes long. Ask for its status in a while.";
                Failed(Ended::Late, why.into())
            })??;
        }
        if status["running"] == on {
            return Ok(status);
        }
        let why = status["error"]["message"].as_str();
        let why = why.unwrap_or("If it was never started before, start it in the app once.");
        let what = if on { "start" } else { "stop" };
        Err(format!("FlClash did not {what}. {why}").into())
    }

    async fn read(&self, given: &Given, view: View) -> Called {
        let section = text_of(given, SECTION.0).map(str::to_owned);
        let offset = given.get(OFFSET.0).and_then(Json::as_u64);
        let named = json!({"name": given.get("name")});
        let mut found = self.ask("query.profile", named).await?;
        let Json::String(content) = found["content"].take() else {
            return Err("The profile has no text".into());
        };
        let is_whole = view == View::Whole;
        let id = found["id"].as_str().and_then(|id| id.parse().ok());
        let id = id.unwrap_or_default();
        let read = is_whole.then(|| profile_version(id, &content));
        let made = spawn_blocking(move || {
            let content = match is_whole {
                true => content,
                false => mask::masked(&content)?,
            };
            match section {
                Some(section) => mask::section(&content, &section).map(str::to_owned),
                None => Ok(content),
            }
        });
        let content = made.await.map_err(|error| error.to_string())??;
        let offset = usize::try_from(offset.unwrap_or_default()).unwrap_or(usize::MAX);
        let (page, next) = page(&content, offset)?;
        let next = next.map(|next| next as u64);
        let mut head = head(found["name"].take(), is_whole, content.len() as u64, next);
        if let Some(read) = read {
            head["version"] = read.into();
        }
        Ok(vec![head.to_string(), page.to_owned()])
    }
}

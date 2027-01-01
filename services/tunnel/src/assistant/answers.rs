use std::time::Duration;

use concord_proto::types::{RuleList, Traffic};
use mcp::tools::{self, text_of, tool, Effect, Tool, OFFSET, SECTION};
use mcp::{live, stored};
use query::asked::Destination;
use query::groups::now;
use query::kinds::is_respelled;
use query::offered::{self, tool_on_iphone, Where};
use query::seen::{said, Connections, ListedRule, Logs, Lookups, Route, Rules};
use query::status::{Picked, Profile, Status};
use query::{View, LISTED};
use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::{json, Map, Value};

use super::given::read_profile;
use super::live::read;
use super::records::CONNECTIONS;
use super::{Called, Held, CANDIDATES};
use crate::run::starts_again;

const CORE_ANSWERS_WITHIN: Duration = Duration::from_secs(20);

const TOOLS: [Tool; 14] = [
    tools::STATUS,
    tools::STOP,
    tool(
        "list_profiles",
        Effect::Reads,
        &[],
        "The profiles, which one is current, when each was updated and the traffic left in it, \
         all as FlClash last saw them when it was open.",
    ),
    tools::LIST_PROXIES,
    tools::USE_PROXY,
    tools::TEST_PROXIES,
    tools::SEARCH_RULES,
    tools::MATCH_RULE,
    tool(
        "traffic",
        Effect::Reads,
        &[],
        "How much traffic there was since the VPN came on. FlClash itself shows it by day.",
    ),
    tool(
        "read_profile",
        Effect::Reads,
        &[stored::PROFILE, SECTION, OFFSET],
        "The YAML of a profile as it is stored. Passwords, keys and links are shown as \"***\" or \
         cut short unless the user allows viewing them. Where it changes between two pages, they \
         are of two versions. With a name it works only while the FlClash app is open.",
    ),
    tools::LIST_CONNECTIONS,
    tools::LIST_REQUESTS,
    tools::LIST_DNS_QUERIES,
    tools::LIST_LOGS,
];

pub(super) fn tools() -> impl Iterator<Item = Tool> {
    TOOLS.into_iter().chain(stored::ALL).chain(live::ALL)
}

/// Of the profiles, only the current one is at hand here.
pub(super) fn is_for_app(tool: &str, given: &Given) -> bool {
    match tool {
        "read_profile" => given.contains_key("name"),
        _ => matches!(tool_on_iphone(tool), Where::App | Where::Either),
    }
}

/// Of these the Core knows a part, for when the app is closed.
pub(super) fn is_half_told(tool: &str) -> bool {
    tool == "list_modules"
}

/// The Core would find what is hidden too, so the extension looks by itself where some is.
pub(super) fn seeks_names(tool: &str) -> bool {
    let all = [
        "search_rules",
        "list_proxies",
        "use_proxy",
        "test_proxies",
        "diagnose",
    ];
    all.contains(&tool)
}

pub(super) fn needs_trust(tool: &str, given: &Given) -> bool {
    let is_search = tool == live::LIST_CAPTURES.name && given.contains_key("search");
    is_search || offered::needs_trust(tool)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct General {
    pub mode: String,
    #[serde(default)]
    fell_back: bool,
}

type Given = Map<String, Value>;
type Answer<T = Value> = Called<T>;

pub(super) fn limit(given: &Given) -> usize {
    let limit = given.get("limit").and_then(Value::as_u64);
    limit.map_or(LISTED, |limit| limit as usize)
}

impl Held {
    pub(super) async fn answer(
        &self,
        tool: &str,
        given: &Given,
        view: View,
    ) -> Answer<Vec<String>> {
        let (search, limit) = (text_of(given, "search"), Some(limit(given)));
        let answer = match tool {
            "status" => self.status().await?,
            "list_profiles" => json!({ "profiles": self.given.borrow().profiles }),
            "list_proxies" => self.proxies(given, view).await?,
            "use_proxy" => self.pick(given, view).await?,
            "test_proxies" => self.test(given, view).await?,
            "stop" if starts_again(self.system, &self.store.borrow()) => {
                return Err(
                    "On demand is on, so the system would start the VPN again. The user \
                    can stop it in FlClash."
                        .into(),
                )
            }
            "stop" => json!({ "stopping": true }),
            "search_rules" => self.rules(given, view).await?,
            "match_rule" => json!(self.route(given).await?),
            "traffic" => self.traffic().await?,
            "read_profile" => {
                let offset = given.get("offset").and_then(Value::as_u64);
                let section = text_of(given, "section");
                let offset = offset.unwrap_or_default();
                return Ok(read_profile(&self.directory, section, offset)?);
            }
            "list_modules" => self.modules().await?,
            "list_captures" => self.captures(given, view).await?,
            "read_capture" => return self.capture(given).await,
            "close_connections" => self.close_connections(given).await?,
            "diagnose" => self.diagnose(given, view).await?,
            "clear_dns_cache" => self.clear_dns().await?,
            "list_connections" | "list_requests" => {
                self.connections(tool == "list_requests", search, limit, view)
                    .await?
            }
            "list_dns_queries" => {
                let rows = self.records.borrow().lookups.clone();
                json!(Lookups::of(rows, search, limit, view))
            }
            "list_logs" => {
                let lines = self.records.borrow().lines.clone();
                let core_logs = self.given.borrow().core_logs;
                json!(Logs::of(core_logs, lines, search, limit, view))
            }
            _ => return Err("FlClash cannot do this here".into()),
        };
        Ok(vec![answer.to_string()])
    }

    pub(super) async fn ask<T: DeserializeOwned>(&self, method: &str, params: &Value) -> Answer<T> {
        let answer = self.ask_core(method, params).await;
        Ok(answer.map_err(|error| error.message)?)
    }

    pub(super) async fn ask_core<T: DeserializeOwned>(
        &self,
        method: &str,
        params: &Value,
    ) -> crate::error::Result<T> {
        let within = CORE_ANSWERS_WITHIN;
        let answer = self
            .session
            .call_within(method, Some(params), within)
            .await?;
        Ok(serde_json::from_str(answer.get())?)
    }

    /// What a stream opens with, which ends there.
    pub(super) async fn snapshot<T: DeserializeOwned>(
        &self,
        method: &str,
        params: Value,
    ) -> Answer<T> {
        let events = self.session.watch(method, params).await;
        let mut events = events.map_err(|error| error.message)?;
        let first = events.try_recv().ok_or("The Core told nothing")?;
        let first = serde_json::from_str(first.get());
        Ok(first.map_err(|error| error.to_string())?)
    }

    pub(super) async fn general(&self) -> Answer<General> {
        self.ask("config.general", &json!({})).await
    }

    async fn status(&self) -> Answer {
        let General { mode, fell_back } = self.general().await?;
        let mut node = None;
        if mode != "direct" {
            let listing = self.listing(json!({ "limit": 0 })).await?;
            let shown = listing.shown(&mode);
            node = shown.first().and_then(|group| {
                let (group, name) = (group.name.clone(), said(now(group))?);
                Some(Picked { group, name })
            });
        }
        let given = self.given.borrow();
        let profile = given.profile.as_ref().map(|profile| Profile {
            id: profile.id,
            name: profile.name.clone(),
        });
        Ok(json!(Status {
            settled: None,
            running: true,
            ready: !fell_back,
            suspended: None,
            version: given.version.clone(),
            started_at: Some(self.started_at),
            profile,
            mode,
            node,
            tun: None,
            tun_error: None,
            system_proxy: None,
            error: None,
        }))
    }

    async fn rules(&self, given: &Given, view: View) -> Answer {
        let (search, limit) = (text_of(given, "search"), limit(given));
        let is_masked = view == View::Masked;
        let sought = search.filter(|text| is_masked || is_respelled(text));
        let mut params = match sought {
            Some(_) => json!({ "limit": CANDIDATES }),
            None => json!({ "search": search, "limit": limit }),
        };
        let (mut total, mut rules, mut told) = (0, vec![], 0);
        let left = loop {
            let page: RuleList = self.ask("rule.list", &params).await?;
            let (count, left) = (page.rules.len(), page.more.unwrap_or_default() as usize);
            told += count;
            for rule in page.rules {
                let rule = view.row(ListedRule::of(rule.index.unwrap_or_default(), rule));
                if rule.has(sought) {
                    total += 1;
                    if rules.len() < limit {
                        rules.push(rule);
                    }
                }
            }
            if is_masked || sought.is_none() || left == 0 || count == 0 {
                break left;
            }
            params["offset"] = told.into();
        };
        if sought.is_none() {
            total += left;
        }
        let mut answer = json!(Rules { total, rules });
        if is_masked && told + left > CANDIDATES {
            answer["more"] = true.into();
        }
        Ok(answer)
    }

    async fn route(&self, given: &Given) -> Answer<Route> {
        let to = read::<Destination>(given)?.place()?;
        let found = self.ask("rule.match", &json!(to)).await?;
        Ok(Route::of(to, found))
    }

    async fn traffic(&self) -> Answer {
        let params = json!({ "changesOnly": true });
        let traffic: Traffic = self.snapshot("traffic.watch", params).await?;
        Ok(json!({
            "since": self.started_at,
            "upload": traffic.total_up,
            "download": traffic.total_down,
        }))
    }

    /// Of the newest ones that are open, as the Core tells no more of them at once.
    async fn connections(
        &self,
        with_closed: bool,
        search: Option<&str>,
        limit: Option<usize>,
        view: View,
    ) -> Answer {
        let most = limit.filter(|_| search.is_none()).unwrap_or(CONNECTIONS);
        let (mut rows, more) = self.open(most).await?;
        if with_closed {
            let records = self.records.borrow();
            let closed = records.connections.values();
            let closed = closed.filter(|row| row.closed_at.is_some());
            rows.extend(closed.cloned());
        }
        let mut found = Connections::of(rows, search, limit, view);
        if search.is_none() {
            found.total += more;
        }
        let mut answer = json!(found);
        if search.is_some() && more > 0 {
            answer["not_searched"] = more.into();
        }
        Ok(answer)
    }
}

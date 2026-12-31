//! Makes the recipe the Core composes a config from, byte for byte as the
//! samples in `tests/recipes/` have it.

mod dials;
pub(crate) mod modules;
mod overrides;
mod patch;
mod source;
pub(crate) mod vpn;

use std::collections::BTreeSet;
use std::future::Future;
use std::path::{Path, PathBuf};

use concord_config::builtin;
use concord_config::mitm::module::ListEdit;
use concord_proto::ApiError;
use rusqlite::Connection;
use serde::Serialize;
use serde_json::{json, Map, Value as Json};

use crate::collected;
use crate::files::{
    profile_entries, read_text, resolve, rule_set_entry, script_entry, stamp, write_text, PROVIDERS,
};
use crate::making::Writes;
use crate::profiles;
use crate::proxies::name;
use crate::queries;
use crate::rows::Rows;
use crate::schema::{Table, CLASH_PROVIDERS, CUSTOM_PROXIES, MITM_MODULES, PROFILES};
use crate::settings::Settings;
use crate::Result;

pub(crate) use dials::{looping, Members};
use modules::Module;
pub(crate) use overrides::{group_options, set_keys, split, texts, Overrides};
use patch::{added_rule, patch, Inputs};
pub(crate) use patch::{credentials, TAILSCALE};
#[cfg(queried)]
pub(crate) use source::matcher;
pub(crate) use source::{
    filter_sets, id, line, matched_sets, named_rule_sets, override_rule_sets, text,
};
use source::{path, Custom};

/// The host's own part of a recipe, which it takes out before the Core reads the rest.
pub(crate) const CHAIN: &str = "chain";
/// Which of the added rules is not to be left out. The host's own too.
pub(crate) const REQUIRED: &str = "required";

/// The Core this host runs or, on a tunnel host, the one inside the app.
pub(crate) trait Core: Sync {
    fn call(
        &self,
        method: &'static str,
        params: Json,
    ) -> impl Future<Output = std::result::Result<Json, ApiError>> + Send;
}

/// A name of the Core's own. `GLOBAL` is not one here: a config may define it as a group.
pub(crate) fn is_reserved(name: &str) -> bool {
    name == TAILSCALE || builtin::is_node(name)
}

#[derive(Clone)]
pub(crate) struct HostFacts {
    pub home: PathBuf,
    /// As Dart's `Platform.operatingSystem` names it.
    pub os: String,
    /// Leaves the system alone: no TUN, and none of a config's host effects.
    pub developer_build: bool,
    pub user_agent: String,
    pub hostname: String,
    /// The system's, as `zh-Hans-CN`. A module is read and run in this one form,
    /// or what it does in one language alone would run without the user's consent.
    pub language: String,
    /// On macOS and iOS, as `Version 17.4.1 (Build 21E236)`; empty elsewhere.
    pub system_version: String,
    /// Which of the app's this is.
    pub build: String,
    pub writes: Writes,
}

#[derive(Clone, Copy, PartialEq)]
pub(crate) enum HostKind {
    Desktop,
    Android,
    /// The system runs the Core in an extension, with or without the app.
    Tunnel,
}

impl HostKind {
    pub fn of(os: &str) -> Self {
        match os {
            "android" => HostKind::Android,
            "ios" | "ohos" => HostKind::Tunnel,
            _ => HostKind::Desktop,
        }
    }

    /// The extension's gets a remote rule set that has no file once it runs.
    pub fn leaves_rule_sets_to_core(self) -> bool {
        self == HostKind::Tunnel
    }
}

impl HostFacts {
    pub fn kind(&self) -> HostKind {
        HostKind::of(&self.os)
    }
}

pub(crate) struct Setup {
    settings: Settings,
    profile: Option<i64>,
    row: Json,
    overrides: Overrides,
    origin: Origin,
    modules: Vec<Json>,
    /// In place of the profile's own.
    script_entry: Option<String>,
    /// The rule a check is of.
    required: Option<i64>,
    /// Up to which of the Core's own `selection` has the picks.
    collected: u64,
}

enum Origin {
    Nowhere,
    /// A subscription or a file, below the rules added to it.
    Stored {
        profile: i64,
        added_rules: Vec<Json>,
        disabled_rules: BTreeSet<i64>,
        chain: Option<Json>,
    },
    /// Rows, which the app writes the config from.
    Custom(Custom),
}

pub(crate) struct Source {
    compose: Map<String, Json>,
    warnings: Vec<String>,
}

impl Source {
    /// With the text at `entry` in place of the profile's own.
    pub(crate) fn reading(mut self, home: &Path, entry: &str) -> Self {
        if let Some(Json::Object(source)) = self.compose.get_mut("source") {
            source.insert("path".into(), path(home, entry));
        }
        self
    }
}

pub(crate) struct Recipe<'a> {
    setup: &'a Setup,
    host: &'a HostFacts,
    tun_allowed: bool,
    modules: Vec<Module>,
    source: Map<String, Json>,
    pub bypasses: Option<ListEdit>,
    pub warnings: Vec<String>,
}

pub(crate) fn rows(rows: Rows) -> Vec<Json> {
    match serde_json::to_value(rows) {
        Ok(Json::Array(rows)) => rows,
        _ => unreachable!("rows are a list with text keys"),
    }
}

pub(crate) fn row(conn: &Connection, table: &'static Table, id: i64) -> Result<Option<Json>> {
    let found = crate::rows::read(conn, table, "WHERE id = ?", [id])?;
    Ok(rows(found).pop())
}

/// None while MITM is off.
fn installed(conn: &Connection, settings: &Settings) -> Result<Vec<Json>> {
    match settings.decrypts() {
        true => queries::all(&MITM_MODULES)(conn, queries::Empty {}).map(rows),
        false => Ok(vec![]),
    }
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "camelCase")]
pub(crate) struct ProfilePreview {
    pub proxies: Vec<Outbound>,
    pub proxy_groups: Vec<Outbound>,
    /// Those of the profile's own file, where it was read.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub match_rules: Option<Vec<String>>,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "OutboundRef"))]
pub(crate) struct Outbound {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
}

impl Setup {
    pub fn sent_direct(self) -> Self {
        Setup {
            settings: self.settings.sent_direct(),
            ..self
        }
    }

    pub fn read(conn: &Connection, settings: Settings, profile: Option<i64>) -> Result<Self> {
        let profiles = rows(queries::all(&PROFILES)(conn, queries::Empty {})?);
        Setup::of(conn, settings, profile, &profiles)
    }

    /// Of the first profile that can be read where the current one cannot.
    pub fn read_current(conn: &Connection, settings: Settings) -> Result<Self> {
        let profiles = rows(queries::all(&PROFILES)(conn, queries::Empty {})?);
        let profile = settings.current_profile().and_then(|current| {
            let mut ids = profiles.iter().map(id);
            let first = ids.clone().next();
            ids.find(|id| *id == current).or(first)
        });
        Setup::of(conn, settings, profile, &profiles)
    }

    fn of(
        conn: &Connection,
        settings: Settings,
        profile: Option<i64>,
        profiles: &[Json],
    ) -> Result<Self> {
        let all = |table| queries::all(table)(conn, queries::Empty {}).map(rows);
        let row = profiles.iter().find(|row| Some(id(row)) == profile);
        let row = row.cloned().unwrap_or_default();
        let is_custom = row["type"] == "custom";
        let overrides = Overrides::of(&row["overrides"], is_custom, &settings);
        let origin = match profile {
            None => Origin::Nowhere,
            Some(profile) if is_custom => {
                let of = || queries::Profile { profile };
                let own = queries::Rules {
                    profile: Some(profile),
                };
                Origin::Custom(Custom {
                    rules: rows(queries::rules(conn, own)?),
                    groups: rows(queries::groups(conn, of())?),
                    rule_sets: all(&CLASH_PROVIDERS)?,
                    proxies: all(&CUSTOM_PROXIES)?,
                    dials: rows(queries::dials(conn, of())?),
                    providers: providers(profiles),
                })
            }
            Some(profile) => {
                let rules = queries::added_rules(conn, queries::Profile { profile })?;
                let added_rules = rows(rules);
                let disabled = queries::disabled_rules(conn, queries::Profile { profile })?;
                Origin::Stored {
                    profile,
                    added_rules,
                    disabled_rules: disabled.into_iter().collect(),
                    chain: overrides.chain(|| all(&CUSTOM_PROXIES))?,
                }
            }
        };
        Ok(Setup {
            profile,
            overrides,
            row,
            origin,
            modules: installed(conn, &settings)?,
            settings,
            script_entry: None,
            required: None,
            collected: profile.map_or(Ok(0), |profile| collected::upto(conn, profile))?,
        })
    }

    /// None where the rule it changes is left out. `is_strict` refuses a target, a rule set or a
    /// sub-rule the profile lacks.
    pub fn with_rule(mut self, mut rule: Json, is_new: bool, is_strict: bool) -> Option<Self> {
        if is_strict && self.row["exit_targets"][text(&rule, "rule_target")].is_null() {
            rule["custom_exit"] = 0.into();
        }
        self.required = is_strict.then(|| id(&rule));
        let rules = match &mut self.origin {
            Origin::Nowhere => return None,
            Origin::Stored { added_rules, .. } => added_rules,
            Origin::Custom(custom) => &mut custom.rules,
        };
        if is_new {
            rules.insert(0, rule);
        } else {
            let changed = id(&rule);
            *rules.iter_mut().find(|known| id(known) == changed)? = rule;
        }
        Some(self)
    }

    /// With the script at `entry`, stored for the profile or not.
    pub fn with_script(self, entry: String) -> Self {
        Setup {
            script_entry: Some(entry),
            ..self
        }
    }

    pub fn profile(&self) -> Option<i64> {
        self.profile
    }

    /// The id, label and URL of each rule set the config will name.
    pub fn used_rule_sets(&self) -> Vec<(i64, String, String)> {
        let custom = self.custom().into_iter();
        let used = custom.flat_map(|custom| custom.used_rule_sets(&self.overrides));
        let used = used.map(|set| (id(set), text(set, "label").into(), text(set, "url").into()));
        used.collect()
    }

    /// Of the files the config only names, which an extension's Core may have read before they
    /// changed. Any other Core is gone with the host, and reads them anew.
    pub fn stamps(&self, host: &HostFacts) -> String {
        let is_apart = host.kind() == HostKind::Tunnel;
        let Some(custom) = self.custom().filter(|_| is_apart) else {
            return String::new();
        };
        let sets = custom.used_rule_sets(&self.overrides).into_iter();
        let sets = sets.map(|set| rule_set_entry(id(set), text(set, "url")));
        let nodes = custom.used_providers(&self.overrides).into_iter();
        let nodes = nodes.filter_map(|(_, id)| Some(profile_entries(id.as_i64()?)));
        let entries = sets.chain(nodes.map(|[config, _]| config));
        let stamps = entries.map(|entry| stamp(&resolve(&host.home, &entry)));
        format!("{:?}", stamps.collect::<Vec<_>>())
    }

    pub fn takes_nodes_of(&self, profile: i64) -> bool {
        let used = self.custom().into_iter();
        let mut used = used.flat_map(|custom| custom.used_providers(&self.overrides));
        used.any(|(_, id)| *id == profile)
    }

    pub fn own_outbounds(&self) -> Option<ProfilePreview> {
        let custom = self.custom()?;
        let told = |outbound: &Json| Outbound {
            name: name(outbound).to_owned(),
            kind: text(outbound, "type").to_owned(),
        };
        let proxies = custom
            .named_proxies(&self.overrides)
            .map(|row| &row["definition"]);
        Some(ProfilePreview {
            proxies: proxies.map(told).collect(),
            proxy_groups: custom.groups.iter().map(told).collect(),
            match_rules: None,
        })
    }

    /// The id of each added rule beside its line, which it has none of as `added_rule` says.
    fn added(&self) -> impl Iterator<Item = (i64, Option<Json>)> + '_ {
        let added_rules = match &self.origin {
            Origin::Stored { added_rules, .. } => &added_rules[..],
            Origin::Nowhere | Origin::Custom(_) => &[],
        };
        let exits = &self.row["exit_targets"];
        let tailscale = self.settings.joins_tailnet();
        let added = added_rules.iter();
        added.map(move |rule| (id(rule), added_rule(rule, exits, tailscale)))
    }

    pub fn off_tailnet(&self) -> Vec<i64> {
        let left_out = self.added().filter(|(_, line)| line.is_none());
        left_out.map(|(id, _)| id).collect()
    }

    /// What the config takes from the profile's own editors.
    pub fn own(&self) -> Json {
        let own = match &self.origin {
            Origin::Nowhere => Json::Null,
            Origin::Stored {
                added_rules,
                disabled_rules,
                chain,
                ..
            } => {
                let exits = &self.row["exit_targets"];
                let tailscale = self.settings.joins_tailnet();
                let own = added_rules
                    .iter()
                    .filter(|rule| !rule["profile_id"].is_null());
                let rules: Vec<_> = own
                    .filter_map(|rule| added_rule(rule, exits, tailscale))
                    .collect();
                let mut own = vec![
                    json!(rules),
                    json!(disabled_rules),
                    self.script().into(),
                    self.drops_inbounds().into(),
                ];
                own.extend(chain.clone());
                own.into()
            }
            Origin::Custom(custom) => {
                let overrides = Overrides::in_use(&self.row["overrides"]);
                let providers = custom.provided(&overrides);
                json!([
                    overrides.taken(),
                    custom.source(&overrides, &mut vec![]),
                    providers
                ])
            }
        };
        json!([self.profile, own, self.used_exits(), self.tailnet_dialer()])
    }

    /// All of them with a module on: what names them is in its file.
    fn used_exits(&self) -> Map<String, Json> {
        let rules = match &self.origin {
            Origin::Stored { added_rules, .. } => &added_rules[..],
            Origin::Nowhere | Origin::Custom(_) => &[],
        };
        let has_modules = self.modules.iter().any(|module| module["enabled"] == 1);
        let mut exits = self.row["exit_targets"]
            .as_object()
            .cloned()
            .unwrap_or_default();
        exits.retain(|exit, _| {
            let names = |rule: &Json| rule["custom_exit"] == 1 && rule["rule_target"] == *exit;
            has_modules || rules.iter().any(names)
        });
        exits
    }

    fn drops_inbounds(&self) -> bool {
        self.row["type"] == "url" && self.row["trust_inbounds"] != 1
    }

    pub fn tailnet_dialer(&self) -> Option<String> {
        let dialer = self.overrides.tailscale_dialer();
        let dialer = dialer.filter(|_| self.settings.joins_tailnet());
        dialer.map(str::to_owned)
    }

    /// What the user picked in each group.
    pub fn selection(&self) -> &Json {
        &self.row["selected_map"]
    }

    pub fn collected(&self) -> u64 {
        self.collected
    }

    pub fn script(&self) -> Option<i64> {
        self.row["script_id"].as_i64()
    }

    pub fn is_custom(&self) -> bool {
        self.custom().is_some()
    }

    pub fn chain(&self) -> Option<&Json> {
        match &self.origin {
            Origin::Stored { chain, .. } => chain.as_ref(),
            Origin::Nowhere | Origin::Custom(_) => None,
        }
    }

    fn custom(&self) -> Option<&Custom> {
        match &self.origin {
            Origin::Custom(custom) => Some(custom),
            Origin::Nowhere | Origin::Stored { .. } => None,
        }
    }

    /// Writes a custom profile's to `entry`, or else to the place of the one that runs.
    pub fn source(&self, host: &HostFacts, entry: Option<&str>) -> Result<Source> {
        let mut warnings = vec![];
        let mut written = |custom| self.written_source(custom, host, entry, &mut warnings);
        let compose = match &self.origin {
            Origin::Nowhere => written(&Custom::default())?,
            Origin::Stored { profile, .. } => self.stored_source(&host.home, *profile)?,
            Origin::Custom(custom) => written(custom)?,
        };
        Ok(Source { compose, warnings })
    }

    /// `tun_allowed` is whether the Core this goes to may open a TUN.
    pub fn recipe<'a>(
        &'a self,
        host: &'a HostFacts,
        tun_allowed: bool,
        source: Source,
    ) -> Recipe<'a> {
        let Source {
            compose,
            mut warnings,
        } = source;
        let modules = modules::read_all(host, &self.modules, &mut warnings);
        Recipe {
            setup: self,
            host,
            tun_allowed,
            bypasses: modules::bypasses(&modules),
            modules,
            source: compose,
            warnings,
        }
    }

    pub fn stored_source(&self, home: &Path, profile: i64) -> Result<Map<String, Json>> {
        let is_subscription = self.row["type"] == "url";
        let [config, _] = profile_entries(profile);
        let mut source = Map::from_iter([("path".to_owned(), path(home, &config))]);
        if self.drops_inbounds() {
            source.insert("inbounds".into(), false.into());
        }
        if is_subscription {
            source.insert("system".into(), false.into());
        }
        let mut compose = Map::from_iter([("source".to_owned(), source.into())]);
        let own = self.script().map(script_entry);
        if let Some(entry) = self.script_entry.clone().or(own) {
            // One whose file is gone still goes to the Core, which refuses it,
            // so the profile never runs as if it had none.
            let text = read_text(&resolve(home, &entry))?;
            if text.is_none_or(|text| !text.trim().is_empty()) {
                compose.insert("script".into(), path(home, &entry));
            }
        }
        let providers = path(home, &format!("{PROVIDERS}/{profile}"));
        compose.insert("providers".into(), providers);
        Ok(compose)
    }

    fn written_source(
        &self,
        custom: &Custom,
        host: &HostFacts,
        entry: Option<&str>,
        warnings: &mut Vec<String>,
    ) -> Result<Map<String, Json>> {
        let entry = match (entry, self.profile) {
            (Some(entry), _) => entry.to_owned(),
            (None, Some(profile)) => {
                let [_, source] = profile_entries(profile);
                source
            }
            (None, None) => "profiles/sources/empty.yaml".into(),
        };
        let rule_sets = custom.used_rule_sets(&self.overrides);
        let yaml = custom.yaml(
            &host.home,
            host.kind(),
            &self.overrides,
            &rule_sets,
            warnings,
        );
        write_text(&resolve(&host.home, &entry), &yaml)?;
        let source = json!({"path": path(&host.home, &entry)});
        Ok(Map::from_iter([("source".to_owned(), source)]))
    }
}

impl Recipe<'_> {
    /// The id of each added rule that goes into the config, beside its line.
    pub fn added(&self) -> (Vec<i64>, Vec<Json>) {
        let added = self.setup.added();
        added.filter_map(|(id, line)| Some((id, line?))).unzip()
    }

    pub fn compose(&self, fake_ip: &[String]) -> Json {
        let mut compose = self.source.clone();
        if self.host.developer_build {
            compose.insert("host-effects".into(), false.into());
        }
        let (ids, added_rules) = self.added();
        let patch = patch(&Inputs {
            host: self.host,
            settings: &self.setup.settings,
            overrides: &self.setup.overrides,
            added_rules,
            exits: &self.setup.row["exit_targets"],
            modules: &self.modules,
            tun_allowed: self.tun_allowed,
            fake_ip,
        });
        compose.insert("patch".into(), patch.into());
        let chain = self.setup.chain().cloned();
        compose.extend(chain.map(|chain| (CHAIN.to_owned(), chain)));
        let required = ids.iter().position(|id| Some(*id) == self.setup.required);
        compose.extend(required.map(|at| (REQUIRED.to_owned(), at.into())));
        compose.into()
    }
}

/// Subscriptions and files double as proxy providers, by label.
pub(crate) fn providers(rows: &[Json]) -> Map<String, Json> {
    let rows = rows.iter().filter(|row| row["type"] != "custom");
    let named = rows.map(|row| {
        let label = profiles::shown(id(row), text(row, "label"), text(row, "url"));
        (label, id(row).into())
    });
    named.collect()
}

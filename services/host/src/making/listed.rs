//! What a Core would list of the final config, which it does not run.

use std::collections::BTreeMap;
use std::path::{Component, Path, PathBuf};
use std::time::UNIX_EPOCH;

use concord_common::budget::DEFAULT_RESOURCE_LIMIT;
use concord_common::TestUrl;
use concord_compose::{ComposeError, Stage};
use concord_config::listing::{Listing, ListingOptions};
use concord_config::provider::{
    parse_provider_content_bounded, HttpSource, ProxyProviderDef, ProxySource, RuleProviderDef,
    RuleSource,
};
use concord_config::read_document;
use concord_config::{subscription, Capabilities, Platform};
use concord_proto::types::{
    ProviderInfo, ProviderKind, ProviderNameParams, ProxyGroups, SubscriptionInfo,
};
use concord_proto::ApiError;

use super::{load, refused, Answer, Files};
use crate::files::{FINAL_CONFIG, PROVIDERS};

pub(crate) struct Listed {
    pub proxies: ProxyGroups,
    pub providers: Vec<ProviderInfo>,
    pub remotes: Vec<Remote>,
    pub sha256: String,
}

#[derive(Clone)]
pub(crate) struct Remote {
    pub name: String,
    pub source: HttpSource,
    pub path: PathBuf,
    pub limit: u64,
    is_in_place: bool,
    /// What its nodes are encrypted with, empty for none. A rule set has no nodes.
    key: Option<String>,
}

impl Listed {
    /// Of two with one name and no kind asked for, the rule set, as the Core finds it.
    pub fn provider(&self, named: &ProviderNameParams) -> Option<&ProviderInfo> {
        let is_it = |it: &&ProviderInfo| is_named(named, &it.name, it.kind);
        self.providers.iter().rfind(is_it)
    }

    /// Whether only a Core can download it.
    pub fn awaits_core(&self, listed: &ProviderInfo) -> bool {
        self.remotes.iter().any(|remote| {
            remote.name == listed.name && remote.kind() == listed.kind && !remote.is_for_host()
        })
    }

    pub fn remote(&self, named: &ProviderNameParams) -> Option<&Remote> {
        let is_it = |it: &&Remote| is_named(named, &it.name, it.kind());
        self.remotes.iter().rfind(is_it)
    }
}

fn is_named(named: &ProviderNameParams, name: &str, kind: ProviderKind) -> bool {
    name == named.name && named.kind.is_none_or(|asked| asked == kind)
}

impl Remote {
    /// Only a Core has the node one is to come through and can tell whether a file is
    /// a rule set, and a config could name any path but for those the recipe gives
    /// each profile.
    pub fn is_for_host(&self) -> bool {
        self.has_nodes() && self.is_in_place && self.source.proxy.is_empty()
    }

    pub(super) fn has_nodes(&self) -> bool {
        self.key.is_some()
    }

    fn kind(&self) -> ProviderKind {
        match self.has_nodes() {
            true => ProviderKind::Proxy,
            false => ProviderKind::Rule,
        }
    }

    pub fn check(&self, content: &[u8]) -> Answer<()> {
        let read = parse_provider_content_bounded(content, self.key.as_deref(), self.limit);
        let read = read.map_err(ComposeError::at(Stage::Load));
        read.map(drop).map_err(refused)
    }
}

impl Files<'_> {
    pub fn text(&self) -> Answer<Vec<u8>> {
        let text = self.open(&self.slot(FINAL_CONFIG));
        text.map_err(|error| ApiError::unavailable("storage", error.to_string()))
    }

    pub fn listed(
        &self,
        text: &[u8],
        sha256: String,
        profile: Option<i64>,
        picks: &BTreeMap<String, String>,
        test_url: &str,
    ) -> Answer<Listed> {
        let place = profile.map(|id| self.slot(&format!("{PROVIDERS}/{id}")));
        let profile = read_document(text).and_then(load);
        let profile = profile.map_err(ComposeError::at(Stage::Load));
        let profile = profile.map_err(refused)?;
        let options = ListingOptions {
            capabilities: &Capabilities::of_build(Platform::TARGET),
            default_url: &TestUrl::new(test_url).unwrap_or_default(),
            picks,
        };
        let content = |def: &ProxyProviderDef| self.open(&self.host.home.join(path_of(def)?)).ok();
        let listing = Listing::of(&profile, &options, content);
        let listing = listing.map_err(ComposeError::at(Stage::Load));
        let Listing { views, providers } = listing.map_err(refused)?;

        let of_nodes = profile.proxy_providers.iter().filter_map(|def| {
            let ProxySource::Http(source) = &def.source else {
                return None;
            };
            let key = Some(def.age_secret_key.clone());
            Some(self.remote(&def.name, source, key, place.as_deref()))
        });
        let of_rules = profile.rule_providers.iter().filter_map(|def| {
            let RuleSource::Http(source) = &def.source else {
                return None;
            };
            Some(self.remote(&def.name, source, None, place.as_deref()))
        });
        let remotes = of_nodes.chain(of_rules).collect();

        let proxies = profile.proxy_providers.iter().zip(providers);
        let proxies = proxies.filter_map(|(def, content)| {
            let path = self.host.home.join(path_of(def)?);
            Some(ProviderInfo {
                vehicle_type: vehicle(matches!(def.source, ProxySource::Http(_))),
                count: content.count as u64,
                updated_at: content.loaded.then(|| updated_at(&path)).flatten(),
                subscription_info: self.usage(&path),
                test_url: Some(
                    def.health_check
                        .url
                        .as_deref()
                        .unwrap_or_default()
                        .to_owned(),
                ),
                expected_status: Some(def.health_check.expected_status.clone()),
                ..provider(&def.name, ProviderKind::Proxy, path)
            })
        });
        let rules = profile.rule_providers.iter().filter_map(|def| {
            let path = self.host.home.join(rules_path_of(def)?);
            let written = |key| {
                let written = def.raw.get(key)?.as_str()?;
                (!written.is_empty()).then(|| written.to_owned())
            };
            Some(ProviderInfo {
                vehicle_type: vehicle(matches!(def.source, RuleSource::Http(_))),
                updated_at: updated_at(&path),
                behavior: written("behavior"),
                format: written("format"),
                ..provider(&def.name, ProviderKind::Rule, path)
            })
        });
        let mut providers: Vec<_> = proxies.chain(rules).collect();
        providers.sort_by(|a, b| a.name.cmp(&b.name));
        Ok(Listed {
            proxies: ProxyGroups::from(&views),
            providers,
            remotes,
            sha256,
        })
    }

    fn remote(
        &self,
        name: &str,
        source: &HttpSource,
        key: Option<String>,
        place: Option<&Path>,
    ) -> Remote {
        let path = self.host.home.join(&source.path);
        let within = place.and_then(|place| path.strip_prefix(place).ok());
        let is_in_place = within.is_some_and(|within| {
            within
                .components()
                .all(|part| matches!(part, Component::Normal(_)))
        });
        Remote {
            name: name.to_owned(),
            source: source.clone(),
            limit: source.limit().unwrap_or(DEFAULT_RESOURCE_LIMIT),
            is_in_place,
            path,
            key,
        }
    }

    fn usage(&self, path: &Path) -> Option<SubscriptionInfo> {
        let kept = self.open(&subscription::info_file(path)).ok()?;
        let told = subscription::SubscriptionInfo::read(&kept)?;
        Some(told.into())
    }
}

/// None for one that is all in the config, which the Core does not list either.
fn path_of(def: &ProxyProviderDef) -> Option<&str> {
    match &def.source {
        ProxySource::File { path } => Some(path),
        ProxySource::Http(source) => Some(&source.path),
        ProxySource::Inline { .. } => None,
    }
}

fn rules_path_of(def: &RuleProviderDef) -> Option<&str> {
    match &def.source {
        RuleSource::File { path } => Some(path),
        RuleSource::Http(source) => Some(&source.path),
        RuleSource::Inline { .. } => None,
    }
}

fn vehicle(is_http: bool) -> String {
    if is_http { "HTTP" } else { "File" }.to_owned()
}

fn updated_at(path: &Path) -> Option<i64> {
    let file = path.metadata().ok().filter(|file| file.is_file())?;
    let since = file.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
    i64::try_from(since.as_millis()).ok()
}

fn provider(name: &str, kind: ProviderKind, path: PathBuf) -> ProviderInfo {
    ProviderInfo {
        name: name.to_owned(),
        kind,
        vehicle_type: String::new(),
        count: 0,
        path: path.to_string_lossy().into_owned(),
        updated_at: None,
        subscription_info: None,
        test_url: None,
        expected_status: None,
        behavior: None,
        format: None,
        load_error: None,
        from_module: false,
    }
}

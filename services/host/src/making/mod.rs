//! Makes the config a Core runs from a recipe, by the Core's own code.

mod added;
mod chain;
mod files;
mod listed;

use std::path::Path;
use std::sync::{Arc, Mutex};
use std::thread;

use concord_common::sync::lock;
use concord_compose::{compose, project, ComposeError, Projection, Stage};
use concord_config::lenient::to_bool;
use concord_config::net::IpCidr;
use concord_config::yaml::{write_map, ParsedDocument};
use concord_config::{
    crypt, load_raw, read_document, share_link, Capabilities, ConfigError, LoadOptions, Platform,
    Profile, RawConfig,
};
use concord_proto::types::Issue;
use concord_proto::{ApiError, ErrorData};
use serde_json::json;
use serde_json::{Map, Value as Json};
use sha2::{Digest, Sha256};
use tokio::sync::oneshot;

use crate::files::{hex, module_limit, remove, resolve, stamp, Stamp, FINAL_CONFIG};
use crate::recipe::{text, HostFacts, Recipe, CHAIN, REQUIRED};
#[cfg(test)]
pub(crate) use added::SkippedRule;
pub(crate) use added::{Lacking, LeftOut};
#[cfg(test)]
use chain::LandingFault;
use chain::Linked;
pub(crate) use chain::{Landing, LandingChoices};
pub(crate) use files::{digest_of, Files, Writes};
pub(crate) use listed::{Listed, Remote};

type Answer<T> = Result<T, ApiError>;

const STACK: usize = 32 << 20;

/// A profile's have no effect in a Core the app drives, which saves them with the file it is given.
const CONTROLLER_KEYS: [&str; 5] = [
    "external-controller",
    "secret",
    "external-controller-cors",
    "external-ui",
    "external-ui-name",
];

const AGE_HEADER: &[u8] = b"-----BEGIN AGE ENCRYPTED FILE-----";

/// YAML, JSON and regex trees all recurse with the depth of the document, so
/// `work` drops each of them too and answers none.
pub(crate) async fn on_parse_stack<T: Send + 'static>(
    work: impl FnOnce() -> T + Send + 'static,
) -> Answer<T> {
    let (reply, answer) = oneshot::channel();
    let thread = thread::Builder::new().name("parse".into());
    let started = thread.stack_size(STACK).spawn(move || {
        let _ = reply.send(work());
        // The heap of a thread that ended keeps what was freed in it.
        #[cfg(all(target_os = "linux", target_env = "gnu"))]
        concord_platform::release_free_memory();
    });
    started.map_err(|error| ApiError::internal(error.to_string()))?;
    let ended = || ApiError::internal("the parse thread ended without an answer");
    answer.await.map_err(|_| ended())
}

#[derive(Clone)]
pub(crate) struct Final {
    pub sha256: String,
    pub groups: usize,
    pub proxies: usize,
    pub rules: usize,
    pub left_out: LeftOut,
    /// Where the Core listens with it.
    pub ports: Vec<u16>,
    pub general: Json,
}

/// What the last recipes made, each beside what it was made of.
#[derive(Default)]
pub(crate) struct Last {
    fake_ip: Option<(String, Vec<String>)>,
    config: Option<(String, Final)>,
}

impl Last {
    pub fn discard(&mut self, host: &HostFacts) {
        self.config = None;
        let _ = remove(&resolve(&host.home, FINAL_CONFIG));
    }
}

/// Held by whoever makes a config, so two never write the file at once.
pub(crate) type Kept = Arc<Mutex<Last>>;

struct Composed {
    recipe: Json,
    document: ParsedDocument,
    left_out: LeftOut,
    linked: Linked,
}

/// Of the source and the script, taken before either is read.
type Stamps = [Stamp; 2];

/// Writes the final config, or removes the one there is.
pub(crate) fn config<T>(
    host: &HostFacts,
    recipe: &Recipe,
    last: &Mutex<Last>,
    read: impl FnOnce(&Files, Final) -> Answer<T>,
) -> (Vec<String>, Answer<T>) {
    let (files, mut last) = (Files::of(host), lock(last));
    let made = files.config(recipe, &mut last);
    if made.is_err() {
        last.discard(host);
    }
    let made = made.and_then(|made| read(&files, made));
    (files.said(), made)
}

pub(crate) fn document(host: &HostFacts, recipe: &Recipe) -> (Vec<String>, Answer<String>) {
    let files = Files::of(host);
    let made = files.fitted(recipe, &Stamps::default(), &mut Last::default());
    let made = made.and_then(|Composed { document, .. }| {
        let text = document.to_text();
        let read = RawConfig::from_document(document);
        read.map_err(ComposeError::at(Stage::Load))?;
        Ok(text)
    });
    (files.said(), made.map_err(refused))
}

/// Whether the Core would run it.
pub(crate) fn check(host: &HostFacts, recipe: &Recipe) -> (Vec<String>, Answer<()>) {
    let files = Files::of_trial(host);
    let made = files.fitted(recipe, &Stamps::default(), &mut Last::default());
    let read = made.and_then(|made| load(made.document).map_err(ComposeError::at(Stage::Load)));
    (files.said(), read.map(drop).map_err(refused))
}

/// Whether the Core would take the node in a config of its own.
pub(crate) async fn check_node(mut definition: Json) -> Answer<()> {
    if let Some(definition) = definition.as_object_mut() {
        definition.shift_remove("dialer-proxy");
    }
    let config = json!({"proxies": [definition]}).to_string();
    let checked = on_parse_stack(move || {
        let document = read_document(config.as_bytes()).map_err(ComposeError::at(Stage::Source));
        let read = document.and_then(|read| load(read).map_err(ComposeError::at(Stage::Load)));
        read.map(drop).map_err(refused)
    });
    checked.await?
}

/// The ranges the Core gives fake addresses out of; none without a config.
pub(crate) fn fake_ip(
    host: &HostFacts,
    recipe: &Recipe,
    last: &Mutex<Last>,
) -> (Vec<String>, Vec<String>) {
    let (files, mut last) = (Files::of(host), lock(last));
    let compose = recipe.compose(&[]);
    let made_of = dns_of(&compose, &stamps(&compose));
    if let Some((_, known)) = last.fake_ip.as_ref().filter(|(of, _)| *of == made_of) {
        return (vec![], known.clone());
    }
    let made = files.compose(compose, &recipe.added().0);
    let ranges = made.map(|made| ranges(&made.document));
    if let Ok(ranges) = &ranges {
        last.fake_ip = Some((made_of, ranges.clone()));
    }
    (files.said(), ranges.unwrap_or_default())
}

pub(crate) fn outbounds(host: &HostFacts, compose: Json) -> Answer<Projection> {
    let made = Files::of(host).compose(compose, &[]).map_err(refused)?;
    Ok(project(&made.document, &[]))
}

pub(crate) fn landings(host: &HostFacts, recipe: &Recipe) -> (Vec<String>, Answer<Vec<Landing>>) {
    let files = Files::of(host);
    let made = files.compose(recipe.compose(&[]), &recipe.added().0);
    (
        files.said(),
        made.map(|made| made.linked.landings).map_err(refused),
    )
}

pub(crate) fn landing_choices(
    host: &HostFacts,
    compose: Json,
    own: &[Json],
) -> Answer<LandingChoices> {
    let made = Files::of(host).compose(compose, &[]).map_err(refused)?;
    Ok(chain::choices(&made.document, own))
}

pub(crate) async fn config_of(body: Vec<u8>, key: &str) -> Answer<Option<String>> {
    let is_encrypted = body.starts_with(AGE_HEADER);
    if is_encrypted && key.is_empty() {
        let message = "the subscription is encrypted and has no key";
        return Err(ApiError::invalid_field("age_secret_key", message));
    }
    let key = key.to_owned();
    let read = on_parse_stack(move || {
        if !is_encrypted {
            return config_of_links(&body);
        }
        let plain = decrypted(&body, &key)?;
        Ok(Some(config_of_links(plain.as_bytes())?.unwrap_or(plain)))
    });
    read.await?
}

fn decrypted(body: &[u8], key: &str) -> Answer<String> {
    let refused =
        |reason| move |error: ConfigError| ApiError::rejected_because(reason, error.to_string());
    crypt::verify_secret_key(key).map_err(refused("age_key_invalid"))?;
    let plain = crypt::decrypt_bytes_bounded(body, &[key], u64::MAX)
        .map_err(refused("age_undecryptable"))?;
    Ok(String::from_utf8_lossy(&plain).into_owned())
}

/// The config a list of share links stands for; none for what is one already.
fn config_of_links(body: &[u8]) -> Answer<Option<String>> {
    let Err(refused) = is_config(body) else {
        return Ok(None);
    };
    let proxies = share_link::decode_subscription_bytes(body).unwrap_or_default();
    if proxies.is_empty() {
        return Err(refused);
    }
    let proxies = proxies.into_iter().map(Json::Object).collect();
    let config = Map::from_iter([("proxies".to_owned(), Json::Array(proxies))]);
    let mut written = String::new();
    write_map(&mut written, &config);
    is_config(written.as_bytes())?;
    Ok(Some(written))
}

pub(crate) fn is_config(body: &[u8]) -> Answer<()> {
    if body.is_empty() {
        let empty = ConfigError::new("the profile is empty");
        return Err(refused(ComposeError::at(Stage::Source)(empty)));
    }
    let document = read_document(body).map_err(ComposeError::at(Stage::Source));
    let read = document.and_then(|document| {
        RawConfig::from_document(without_recipe(document)).map_err(ComposeError::at(Stage::Load))
    });
    read.map(drop).map_err(refused)
}

/// The Core refuses a file with the key, which means nothing in a subscription.
fn without_recipe(mut document: ParsedDocument) -> ParsedDocument {
    document.root.shift_remove("compose");
    document
}

impl Files<'_> {
    fn config(&self, recipe: &Recipe, last: &mut Last) -> Answer<Final> {
        let path = resolve(&self.host.home, FINAL_CONFIG);
        let known = last.fake_ip.as_ref().map(|(_, ranges)| &ranges[..]);
        let compose = recipe.compose(known.unwrap_or_default());
        let stamps = stamps(&compose);
        let (added, _) = recipe.added();
        let key = made_of(&compose, &added, &stamps);
        if let Some((_, made)) = last.config.as_ref().filter(|(of, _)| *of == key) {
            if digest_of(&path).is_ok_and(|digest| digest == made.sha256) {
                return Ok(made.clone());
            }
        }
        let made = self.fitted(recipe, &stamps, last).map_err(refused)?;
        let key = made_of(&made.recipe, &added, &stamps);
        let (sections, text) = (project(&made.document, &[]), made.document.to_text());
        let profile = load(made.document)
            .map_err(ComposeError::at(Stage::Load))
            .map_err(refused)?;
        let sha256 = hex(&Sha256::digest(&text));
        if !digest_of(&path).is_ok_and(|digest| digest == sha256) {
            self.host.writes.private(&path, &text)?;
        }
        let made = Final {
            sha256,
            groups: sections.proxy_groups.len(),
            proxies: sections.proxies.len() - made.linked.proxies,
            rules: sections.rules,
            left_out: made.left_out,
            ports: ports(&profile),
            general: general(&profile),
        };
        last.config = Some((key, made.clone()));
        Ok(made)
    }

    /// The routes left out depend on the fake addresses, and those not on the
    /// routes, so the second recipe is right. It takes the script's output of
    /// the first.
    fn fitted(
        &self,
        recipe: &Recipe,
        stamps: &Stamps,
        last: &mut Last,
    ) -> Result<Composed, ComposeError> {
        let (added, _) = recipe.added();
        let known = last.fake_ip.take().map(|(_, ranges)| ranges);
        let made = self.compose(recipe.compose(&known.unwrap_or_default()), &added)?;
        let ranges = ranges(&made.document);
        last.fake_ip = Some((dns_of(&made.recipe, stamps), ranges.clone()));
        let fitted = recipe.compose(&ranges);
        if fitted == made.recipe {
            return Ok(made);
        }
        drop(made);
        self.compose(fitted, &added)
    }

    fn compose(&self, recipe: Json, added: &[i64]) -> Result<Composed, ComposeError> {
        let mut core = recipe.clone();
        let [links, required] = [CHAIN, REQUIRED].map(|own| {
            let core = core.as_object_mut();
            core.and_then(|core| core.shift_remove(own))
        });
        let required = required.and_then(|at| at.as_u64()).map(|at| at as usize);
        let read = concord_compose::Recipe::from_value(core);
        let read = read.map_err(ComposeError::at(Stage::Patch))?;
        let made = compose(self, &read)?;
        let mut document = without_recipe(made.document);
        for key in CONTROLLER_KEYS {
            document.root.shift_remove(key);
        }
        let left_out = LeftOut {
            ignored_inbounds: made.inbounds as u64,
            skipped_rules: added::leave_out(&mut document, added, required),
            off_tailnet: vec![],
        };
        let linked = links.map(|links| chain::link(&mut document, &links));
        Ok(Composed {
            recipe,
            document,
            left_out,
            linked: linked.unwrap_or_default(),
        })
    }
}

pub(crate) fn port_of(address: &str) -> Option<u16> {
    address.rsplit_once(':')?.1.parse().ok()
}

/// Named as in `config.general`: what a panel can change that the settings may not take in.
fn general(profile: &Profile) -> Json {
    let general = &profile.general;
    let texts = |ips: &[IpCidr]| ips.iter().map(ToString::to_string).collect::<Vec<_>>();
    json!({
        "mode": general.mode.as_str(),
        "findProcessMode": general.find_process_mode.as_str(),
        "ipv6": general.ipv6,
        "tcpConcurrent": general.tcp_concurrent,
        "bindAddress": general.listen.bind_address,
        "lanAllowedIps": texts(&general.listen.lan_allowed_ips),
        "lanDisallowedIps": texts(&general.listen.lan_disallowed_ips),
    })
}

fn ports(profile: &Profile) -> Vec<u16> {
    let listen = &profile.general.listen;
    let general = [
        listen.mixed_port,
        listen.port,
        listen.socks_port,
        listen.redir_port,
        listen.tproxy_port,
    ];
    let named = profile.inbounds.listeners.iter();
    let named = named.flat_map(|listener| listener.binds.addrs());
    let tunnels = profile.inbounds.tunnels.iter().map(|tunnel| tunnel.address);
    let named = named.chain(tunnels).map(|address| address.port());
    let dns = port_of(&profile.dns.listen);
    general.into_iter().chain(named).chain(dns).collect()
}

fn made_of(recipe: &Json, added: &[i64], stamps: &Stamps) -> String {
    format!("{recipe} {added:?} {stamps:?}")
}

fn dns_of(recipe: &Json, stamps: &Stamps) -> String {
    let patch = recipe["patch"].as_array().into_iter().flatten();
    let dns = patch.filter(|entry| text(entry, "path").starts_with("/dns"));
    let dns: Vec<_> = dns.collect();
    let made_of = [&recipe["source"], &recipe["script"]];
    format!("{made_of:?} {dns:?} {stamps:?}")
}

fn stamps(recipe: &Json) -> Stamps {
    [&recipe["source"]["path"], &recipe["script"]].map(|path| stamp(Path::new(path.as_str()?)))
}

/// The config's own `ipv6` does not count: it is switched without another recipe.
fn ranges(document: &ParsedDocument) -> Vec<String> {
    let mut sections = project(document, &["dns".into()]).sections;
    let dns = sections.pop().and_then(|(_, dns)| dns.ok());
    let gives = |dns: &Json| {
        let mode = text(dns, "enhanced-mode");
        to_bool(&dns["enable"]) == Some(true) && mode.eq_ignore_ascii_case("fake-ip")
    };
    let Some(dns) = dns.filter(gives) else {
        return vec![];
    };
    let v6 = (to_bool(&dns["ipv6"]) == Some(true)).then_some("fake-ip-range6");
    let ranges = ["fake-ip-range"].into_iter().chain(v6);
    ranges.map(|key| text(&dns, key).to_owned()).collect()
}

/// As the Core does, which would tell of a line the user never saw.
fn load(document: ParsedDocument) -> Result<Profile, ConfigError> {
    let options = LoadOptions {
        capabilities: Capabilities::of_build(Platform::TARGET),
        module_limit: module_limit(),
        ..LoadOptions::default()
    };
    load_raw(RawConfig::from_document(document)?, &options)
}

fn refused(error: ComposeError) -> ApiError {
    let message = error.to_string();
    let issue = Issue {
        path: error.error.path,
        line: error.error.line,
        column: None,
        message: message.clone(),
    };
    let data = ErrorData::Rejected {
        issues: vec![issue],
        fell_back: None,
        reason: Some(error.stage.code().to_owned()),
        status: None,
    };
    ApiError::new(data, message)
}

#[cfg(test)]
mod chain_tests;
#[cfg(test)]
mod tests;

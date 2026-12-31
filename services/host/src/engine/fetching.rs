use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_proto::types::{
    MitmCertificate, MitmFetchModuleParams, ProviderKind, ProviderNameParams,
    ProviderSideLoadParams,
};
use concord_proto::{ApiError, ErrorData};
use serde::{Deserialize, Serialize};
use serde_json::Map;
use serde_json::{json, Value as Json};
use tokio::time::{sleep, timeout};

use super::control::Engine;
use crate::api::commands;
use crate::fetch::{self, Change};
use crate::files::{read_staged, write_staged};
use crate::icon_cache::Cached;
use crate::icons::Icon;
use crate::making::{config_of, is_config, on_parse_stack};
use crate::queries::Empty;
use crate::recipe::{Core, Setup};
use crate::run::status::{Applied, Shown};
use crate::updates::Still;
use crate::updates::{no_core, After, Due, Item, New, Now, GEO_FILES};

type Answer<T> = Result<T, ApiError>;

/// Without a config by then, there is one without the Core.
const FIRST_CONFIG_WITHIN: Duration = Duration::from_secs(60);

const CHECKED_EVERY: Duration = Duration::from_secs(20 * 60);

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "Resource"))]
#[serde(tag = "kind", content = "id", rename_all = "snake_case")]
pub(super) enum Named {
    Profile(i64),
    Script(i64),
    RuleSet(i64),
    Module(i64),
    IconSet(i64),
    Geo(String),
}

impl Named {
    fn item(self) -> Answer<Item> {
        Ok(match self {
            Named::Profile(id) => Item::Profile(id),
            Named::Script(id) => Item::Script(id),
            Named::RuleSet(id) => Item::RuleSet(id),
            Named::Module(id) => Item::Module(id),
            Named::IconSet(id) => Item::IconSet(id),
            Named::Geo(name) => {
                let known = GEO_FILES.into_iter().find(|known| *known == name);
                Item::Geo(known.ok_or_else(|| ApiError::invalid_field("id", "no such file"))?)
            }
        })
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Moved {
    item: Named,
    url: String,
    /// Only for what is not named by what is there.
    name: Option<String>,
    /// Only for a module; empty for none, and kept where not given.
    #[serde(rename = "userAgent")]
    user_agent: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Rewritten {
    id: i64,
    file: String,
    name: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Refetched {
    module: i64,
    /// Only this file of it.
    url: Option<String>,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Checked {
    file: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Imported {
    file: String,
    key: String,
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
struct Address {
    url: String,
}

/// One of many, under the key it has in the topic `updating`.
#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "UpdateFailure"))]
pub(super) struct Failure {
    item: String,
    message: String,
    /// As an error of the Core has it.
    data: Json,
}

commands! {
    "icons.get": Icon => Cached = |engine, Icon { url }| engine.icons.clone().get(url);
    "icons.refresh": Icon => Option<PathBuf> = |engine, Icon { url }| engine.icons.clone().refresh(url);
    "resources.add": New => () = Engine::add;
    "resources.check_config": Checked => () = Engine::check_config;
    "resources.make_config": Imported => () = Engine::make_config;
    "resources.move": Moved => () = Engine::move_to;
    "resources.read": Address => PathBuf = |engine, Address { url }| async move {
        fetch::into_temp(&engine.sources.net, &engine.sources.host.home, &url).await
    };
    "resources.refetch": Refetched => () = |engine, Refetched { module, url }| async move {
        engine.fetch_files_of(module, url).await
    };
    "resources.rewrite_rule_set": Rewritten => () = Engine::rewrite_rule_set;
    "resources.side_load": ProviderSideLoadParams => () = |engine, given| async move {
        engine.ask_core("provider.sideLoad", json!(given)).await
    };
    "resources.update": Named => () = Engine::update;
    "resources.update_all": Empty => Vec<Failure> = Engine::update_all;
    "resources.update_profiles": Empty => Vec<Failure> = Engine::update_profiles;
    "resources.update_provider": ProviderNameParams => () = Engine::update_named;
}

pub(super) fn rule_set_named(name: &str) -> ProviderNameParams {
    ProviderNameParams {
        name: name.to_owned(),
        kind: Some(ProviderKind::Rule),
    }
}

pub(super) fn conflicts(error: &ApiError, with: &str) -> bool {
    matches!(&error.data, ErrorData::Conflict { state: Some(state) } if state == with)
}

impl Engine {
    async fn add(self: Arc<Self>, new: New) -> Answer<()> {
        self.follow(self.updates.add(new).await?);
        Ok(())
    }

    /// The outer answer is whether it was stored.
    pub(super) async fn subscribe(
        self: &Arc<Self>,
        row: Map<String, Json>,
        still: Still,
    ) -> Answer<Answer<()>> {
        let after = self.updates.subscribe(row, still).await?;
        Ok(after.map(|after| self.follow(after)))
    }

    /// Whether it applies is the apply's, after the script and the overrides.
    async fn check_config(self: Arc<Self>, Checked { file }: Checked) -> Answer<()> {
        let body = read_staged(&self.sources.host.home, &file)?;
        on_parse_stack(move || is_config(&body)).await?
    }

    async fn make_config(self: Arc<Self>, Imported { file, key }: Imported) -> Answer<()> {
        let home = &self.sources.host.home;
        if let Some(config) = config_of(read_staged(home, &file)?, &key).await? {
            write_staged(home, &file, &config)?;
        }
        Ok(())
    }

    async fn move_to(self: Arc<Self>, moved: Moved) -> Answer<()> {
        let Moved {
            item,
            url,
            name,
            user_agent,
        } = moved;
        if user_agent.is_some() && !matches!(item, Named::Module(_)) {
            return Err(ApiError::invalid_field(
                "userAgent",
                "only a module has one",
            ));
        }
        let item = item.item()?;
        match (item, &name) {
            (Item::Script(_) | Item::Module(_), None)
            | (Item::RuleSet(_) | Item::IconSet(_), _) => {}
            _ => return Err(ApiError::invalid_field("item", "its row has it")),
        }
        let change = Change {
            url: Some(&url),
            name: name.as_deref(),
            file: None,
            user_agent: user_agent.as_deref(),
        };
        self.follow(self.updates.change(item, change).await?);
        Ok(())
    }

    async fn rewrite_rule_set(
        self: Arc<Self>,
        Rewritten { id, file, name }: Rewritten,
    ) -> Answer<()> {
        let change = Change {
            url: None,
            name: name.as_deref(),
            file: Some(&file),
            user_agent: None,
        };
        self.follow(self.updates.change(Item::RuleSet(id), change).await?);
        Ok(())
    }

    pub(super) async fn update(self: Arc<Self>, item: Named) -> Answer<()> {
        let item = item.item()?;
        if let Item::Geo(name) = item {
            // The Core that routes tells the app how it ended, another one does not.
            return match self.ask_core("geo.update", json!({"type": name})).await {
                Err(error) if conflicts(&error, "updating") => Ok(()),
                asked => asked,
            };
        }
        match self.updates.update(item).await {
            Err(error) if conflicts(&error, "updating") => {}
            updated => self.follow(updated?),
        }
        Ok(())
    }

    /// To the Core an own rule set is a file, which only the host can download.
    async fn update_named(self: Arc<Self>, named: ProviderNameParams) -> Answer<()> {
        let own = match named.kind {
            Some(ProviderKind::Proxy) => vec![],
            Some(ProviderKind::Rule) | None => self.own_rule_sets().await?,
        };
        let is_named =
            |(_, label, url): &(_, String, String)| *label == named.name && !url.is_empty();
        match own.into_iter().find(is_named) {
            Some((id, _, _)) => match self.update(Named::RuleSet(id)).await {
                Err(error) if conflicts(&error, "superseded") => Ok(()),
                updated => updated,
            },
            None => self.update_listed(named).await,
        }
    }

    pub(super) async fn own_rule_sets(&self) -> Answer<Vec<(i64, String, String)>> {
        let read = self.sources.state.run(|state| {
            let settings = state.settings();
            let current = settings.current_profile();
            let setup = Setup::read(&state.database.conn, settings, current)?;
            Ok(setup.used_rule_sets())
        });
        read.await
    }

    async fn update_all(self: Arc<Self>, _: Empty) -> Answer<Vec<Failure>> {
        let failures = Mutex::default();
        self.updates.update_all(&self.noting(&failures)).await?;
        Ok(failures.into_inner().unwrap_or_default())
    }

    pub(super) async fn update_profiles(self: Arc<Self>, _: Empty) -> Answer<Vec<Failure>> {
        let failures = Mutex::default();
        self.updates
            .update_profiles(&self.noting(&failures))
            .await?;
        Ok(failures.into_inner().unwrap_or_default())
    }

    fn noting<'a>(
        self: &'a Arc<Self>,
        failures: &'a Mutex<Vec<Failure>>,
    ) -> impl Fn(Item, Answer<After>) + Sync + 'a {
        move |item, updated| match updated {
            Ok(after) => self.follow(after),
            Err(error)
                if ["updating", "superseded"]
                    .iter()
                    .any(|with| conflicts(&error, with)) => {}
            Err(ApiError { message, data }) => lock(failures).push(Failure {
                item: item.key(),
                message,
                data: json!(data),
            }),
        }
    }

    pub(super) fn follow(self: &Arc<Self>, after: After) {
        match after {
            After::Nothing => {}
            After::Switched => self.switched(),
            After::Apply { force } => self.core.run().apply_later(force),
            After::Reload(rule_set) => {
                let engine = self.clone();
                self.spawn(async move { engine.reload(rule_set).await });
            }
            After::Refetch(module) => {
                let engine = self.clone();
                self.spawn(async move { engine.refetch(module).await });
            }
        }
    }

    /// A new config would close every connection.
    async fn reload(&self, rule_set: String) {
        if let Err(error) = self
            .ask_core("provider.update", json!(rule_set_named(&rule_set)))
            .await
        {
            (self.sources.log)(&format!("reload {rule_set}: {error}"));
            self.core.run().apply_later(true);
        }
    }

    /// An apply has the Core fetch only what it lacks, and ends what it was fetching.
    async fn refetch(&self, module: i64) {
        let refetched = match self.core.run().applied_later(false).await {
            Ok(()) => self.fetch_files_of(module, None).await,
            Err(error) => Err(error),
        };
        if let Err(error) = refetched {
            (self.sources.log)(&format!("fetch the files of module {module}: {error}"));
        }
    }

    async fn fetch_files_of(&self, module: i64, url: Option<String>) -> Answer<()> {
        let name = Some(module.to_string());
        let named = MitmFetchModuleParams { name, url };
        self.ask_core("mitm.fetchModule", json!(named)).await
    }

    pub(super) async fn ask_core(&self, method: &'static str, params: Json) -> Answer<()> {
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        Core::call(&core, method, params).await.map(drop)
    }

    /// Made by the Core that reads files with no run up too.
    pub(super) async fn make_ca(&self) -> Answer<MitmCertificate> {
        let core = self.sources.core().ok_or_else(no_core)?;
        core.call("mitm.generateCertificate", "{}").result().await
    }

    fn by_itself(self: &Arc<Self>) -> impl Fn(Item, Answer<After>) + Sync + '_ {
        |item, updated| match updated {
            Ok(after) => self.follow(after),
            Err(error) => (self.sources.log)(&format!("auto update {}: {error}", item.key())),
        }
    }

    pub(super) async fn check(self: &Arc<Self>, due: Due) {
        if let Err(error) = self.updates.check(due, &self.by_itself()).await {
            (self.sources.log)(&format!("auto update: {error}"));
        }
    }

    pub(super) async fn read_module_icons(self: Arc<Self>) {
        if let Err(error) = self.updates.read_icons().await {
            (self.sources.log)(&format!("read the icons of modules: {error}"));
        }
    }

    pub(super) async fn retry_unreached(self: Arc<Self>, shown: Arc<Shown>) {
        let mut applies = shown.applies();
        while applies.changed().await.is_ok() {
            let is_begun = self.begun.borrow().is_some();
            if let (true, Applied::Profile { .. }) = (is_begun, shown.status().applied) {
                self.updates.applied(&self.by_itself()).await;
            }
        }
    }

    pub(super) async fn check_what_is_due(self: Arc<Self>, shown: Arc<Shown>) {
        let mut begun = self.begun.subscribe();
        let mut applies = shown.applies();
        let within = match begun.wait_for(Option::is_some).await {
            Err(_) => return,
            // A config may be what it did not end well by.
            Ok(begin) if begin.is_some_and(|begin| begin.after_crash) => CHECKED_EVERY,
            Ok(_) => FIRST_CONFIG_WITHIN,
        };
        let _ = timeout(within, applies.wait_for(|applies| *applies > 0)).await;
        while begun.wait_for(Option::is_some).await.is_ok() {
            self.check(Due::All).await;
            sleep(CHECKED_EVERY).await;
        }
    }
}

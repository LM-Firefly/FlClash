//! What the user or the clock asks to have fetched anew, and what a restore
//! leaves to be found out.

pub(crate) mod downloads;
mod due;

use std::future::Future;
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

use concord_common::sync::lock;
use concord_config::mitm::module::ModuleDef;
use concord_proto::{ApiError, ErrorData};
use futures_util::stream::{self, StreamExt};
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};
use tokio::sync::{oneshot, Mutex as Turn};

use crate::fetch::{is_no_rules, Change, Fetch, AT_ONCE};
use crate::files::text_of_module;
use crate::follow::ids;
use crate::label::trim;
use crate::making::on_parse_stack;
use crate::modules::{keep_icon, recheck, Read};
use crate::net::Net;
use crate::recipe::modules::definition;
use crate::recipe::{row, rows, Core, HostFacts, Setup};
use crate::schema::MITM_MODULES;
use crate::settings::Settings;
use crate::state::State;
use crate::worker::Worker;
use crate::{queries, Result};

pub(crate) use downloads::Item;
use downloads::Mark;
pub(crate) use due::{seconds, Due};

type Answer<T> = std::result::Result<T, ApiError>;

/// Asked again in the turn that stores a new subscription, which may be long after it began, with
/// the label it is to have.
pub(crate) type Still = Arc<dyn Fn(&State, &str) -> Answer<()> + Send + Sync>;

pub(crate) const GEO_FILES: [&str; 3] = ["MMDB", "ASN", "GEOSITE"];

/// Asked again at each step, for a download outlasts what it began with.
pub(crate) struct Router<C> {
    pub core: C,
    /// Whether the host hears its events.
    pub is_followed: bool,
}

enum Fetched {
    Landed,
    LeftToCore(oneshot::Receiver<ApiError>),
}

pub(crate) trait Now: Send + Sync {
    type Core: Core + Send;

    fn state(&self) -> &Worker<State>;

    fn host(&self) -> &HostFacts;

    fn net(&self) -> &Net;

    fn settings(&self) -> Answer<Settings>;

    /// Reads files for this host, whether or not it routes anything.
    fn core(&self) -> Option<Self::Core>;

    /// The Core that routes this device's traffic, if one does.
    fn router(&self) -> Option<Router<Self::Core>>;

    fn is_tunnel_up(&self) -> bool;
}

impl<N: Now> Now for Arc<N> {
    type Core = N::Core;

    fn state(&self) -> &Worker<State> {
        (**self).state()
    }

    fn host(&self) -> &HostFacts {
        (**self).host()
    }

    fn net(&self) -> &Net {
        (**self).net()
    }

    fn settings(&self) -> Answer<Settings> {
        (**self).settings()
    }

    fn core(&self) -> Option<N::Core> {
        (**self).core()
    }

    fn router(&self) -> Option<Router<N::Core>> {
        (**self).router()
    }

    fn is_tunnel_up(&self) -> bool {
        (**self).is_tunnel_up()
    }
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "NewResource"))]
#[serde(tag = "kind", rename_all = "snake_case")]
pub(crate) enum New {
    Subscription {
        row: Map<String, Json>,
    },
    Module {
        row: Map<String, Json>,
        file: Option<String>,
    },
    RuleSet {
        row: Map<String, Json>,
        file: Option<String>,
    },
    /// Called `fallback` where neither the user nor the set gives a name.
    IconSet {
        row: Map<String, Json>,
        file: Option<String>,
        fallback: String,
    },
}

impl New {
    fn row(&mut self) -> &mut Map<String, Json> {
        match self {
            New::Subscription { row }
            | New::Module { row, .. }
            | New::RuleSet { row, .. }
            | New::IconSet { row, .. } => row,
        }
    }
}

#[derive(Clone, Copy)]
enum Source<'a> {
    Own,
    Changed(Change<'a>),
    New(&'a New),
    Subscription {
        row: &'a Map<String, Json>,
        still: &'a Still,
    },
}

/// What is left to do once a change is stored.
#[derive(Clone, Debug, PartialEq)]
pub(crate) enum After {
    Nothing,
    /// What was added is the current profile now.
    Switched,
    /// `force`: what changed is not in the config itself.
    Apply {
        force: bool,
    },
    /// `provider.update` of this rule set, and a forced apply if that fails.
    Reload(String),
    /// An apply, and then the remote files of this module anew.
    Refetch(i64),
}

pub(crate) trait Report: Fn(Item, Answer<After>) + Sync {}

impl<F: Fn(Item, Answer<After>) + Sync> Report for F {}

pub(crate) struct Updates<N> {
    now: N,
    checking: Turn<()>,
    updating_profiles: Turn<()>,
}

pub(crate) fn no_core() -> ApiError {
    ApiError::unavailable("core", "no Core is connected")
}

pub(crate) fn conflicts(error: &ApiError, with: &str) -> bool {
    matches!(&error.data, ErrorData::Conflict { state: Some(state) } if state == with)
}

fn superseded() -> ApiError {
    ApiError::conflict("superseded", "what changed meanwhile won")
}

/// Of a new row, whose link it trims.
fn prepared(row: &mut Map<String, Json>) -> Answer<i64> {
    if let Some(Json::String(url)) = row.get_mut("url") {
        *url = trim(url).to_owned();
    }
    let id = row.get("id").and_then(Json::as_i64);
    id.ok_or_else(|| ApiError::invalid_field("id", "a new row needs one"))
}

/// Where another config may let it through: no rules, or no connection.
fn is_unreached(error: &ApiError) -> bool {
    match &error.data {
        ErrorData::Rejected { reason, .. } => reason.as_deref() == Some("request_connection"),
        _ => is_no_rules(error),
    }
}

impl<N: Now> Updates<N> {
    pub fn new(now: N) -> Self {
        Updates {
            now,
            checking: Turn::default(),
            updating_profiles: Turn::default(),
        }
    }

    pub async fn update(&self, item: Item) -> Answer<After> {
        self.update_held(self.begin(item).await?, false).await
    }

    async fn begin(&self, item: Item) -> Answer<Mark<'_>> {
        Mark::start(self.now.state(), item).await
    }

    async fn update_held(&self, mark: Mark<'_>, is_retry: bool) -> Answer<After> {
        let item = mark.download.0;
        self.fetch_own(mark, is_retry).await?;
        self.after_file(item).await
    }

    pub async fn update_file(&self, mark: Mark<'_>) -> Answer<()> {
        self.fetch_own(mark, false).await.map(drop)
    }

    async fn fetch_own(&self, mark: Mark<'_>, is_retry: bool) -> Answer<Fetched> {
        let fetched = self.fetch(&mark, Source::Own).await;
        match &fetched {
            Ok(Fetched::LeftToCore(_)) => mark.leave_to_core(),
            Err(error) if !conflicts(error, "superseded") => {
                let waits = !is_retry && is_unreached(error);
                mark.fail(error.clone(), waits).await?;
            }
            _ => {}
        }
        fetched
    }

    pub async fn after_file(&self, item: Item) -> Answer<After> {
        self.after(item, Source::Own).await
    }

    pub async fn change(&self, item: Item, mut change: Change<'_>) -> Answer<After> {
        change.url = change.url.map(trim);
        let mark = self.begin(item).await?;
        self.download(mark, Source::Changed(change)).await
    }

    pub async fn add(&self, mut new: New) -> Answer<After> {
        let of: fn(i64) -> Item = match new {
            New::Subscription { row } => {
                return self.subscribe(row, Arc::new(|_, _| Ok(()))).await?;
            }
            New::Module { .. } => Item::Module,
            New::RuleSet { .. } => Item::RuleSet,
            New::IconSet { .. } => Item::IconSet,
        };
        let mark = self.begin(of(prepared(new.row())?)).await?;
        self.download(mark, Source::New(&new)).await
    }

    /// The outer answer is whether the profile was stored, the inner one what is left to do.
    pub async fn subscribe(
        &self,
        mut row: Map<String, Json>,
        still: Still,
    ) -> Answer<Answer<After>> {
        let item = Item::Profile(prepared(&mut row)?);
        let from = Source::Subscription {
            row: &row,
            still: &still,
        };
        let mark = self.begin(item).await?;
        self.fetch(&mark, from).await?;
        drop(mark);
        Ok(self.after(item, from).await)
    }

    /// Everything but the subscriptions, which have an update of their own.
    pub async fn update_all(&self, report: &impl Report) -> Answer<()> {
        let pick = |state: &mut State| {
            let mut items = due::items(&state.database.conn, Due::All)?;
            items.retain(|item| !matches!(item, Item::Profile(_)));
            let geo = GEO_FILES.into_iter().map(Item::Geo);
            Ok(geo.chain(items).collect())
        };
        self.update_each(pick, report).await
    }

    pub async fn update_profiles(&self, report: &impl Report) -> Answer<()> {
        let Ok(_turn) = self.updating_profiles.try_lock() else {
            return Ok(());
        };
        let pick = |state: &mut State| {
            let sql = "SELECT id FROM profiles WHERE type = 'url'";
            let profiles = ids(&state.database.conn, sql)?;
            state.downloads.all_profiles = true;
            Ok(profiles.into_iter().map(Item::Profile).collect())
        };
        let updated = self.update_each(pick, report).await;
        let ended = self.now.state().change(|state| {
            state.downloads.all_profiles = false;
            Ok(())
        });
        ended.await?;
        updated
    }

    /// Begun at once, so that a save ends the one it replaces also while that waits for its turn.
    async fn update_each(
        &self,
        pick: impl FnOnce(&mut State) -> Result<Vec<Item>> + Send + 'static,
        report: &impl Report,
    ) -> Answer<()> {
        let marks = Mark::start_all(self.now.state(), pick).await?;
        let all_left = Mutex::new(vec![]);
        let left = &all_left;
        let updates = marks.into_iter().map(|mark| async move {
            let download = mark.download;
            let is_left = self.read(move |state| Ok(state.downloads.has(download)));
            if matches!(is_left.await, Ok(false)) {
                return;
            }
            let item = download.0;
            match self.fetch_own(mark, false).await {
                Ok(Fetched::LeftToCore(ended)) => lock(left).push((item, ended)),
                Ok(Fetched::Landed) => report(item, self.after_file(item).await),
                Err(error) => report(item, Err(error)),
            }
        });
        stream::iter(updates)
            .for_each_concurrent(AT_ONCE, |update| update)
            .await;
        for (item, ended) in all_left.into_inner().unwrap_or_default() {
            report(item, ended.await.map_or(Ok(After::Nothing), Err));
        }
        Ok(())
    }

    pub async fn check(&self, due: Due, report: &impl Report) -> Answer<()> {
        let _turn = self.checking.lock().await;
        let items = self.read(move |state| due::items(&state.database.conn, due));
        for item in items.await? {
            let (settings, home) = (self.now.settings()?, self.now.host().home.clone());
            let is_due = move |state: &State| {
                let now = seconds(SystemTime::now());
                due::is_due(&state.database.conn, &home, &settings, item, now)
            };
            if let Some(mark) = Mark::start_if(self.now.state(), item, is_due).await? {
                report(item, self.update_held(mark, false).await);
            }
        }
        Ok(())
    }

    /// To be called when the Core took a config, not when it turned one down.
    pub async fn applied(&self, report: &impl Report) {
        let waiting = self.read(|state| Ok(state.downloads.waiting())).await;
        for download in waiting.unwrap_or_default() {
            if let Ok(Some(mark)) = Mark::resume(self.now.state(), download).await {
                report(download.0, self.update_held(mark, true).await);
            }
        }
    }

    async fn download(&self, mark: Mark<'_>, from: Source<'_>) -> Answer<After> {
        let item = mark.download.0;
        self.fetch(&mark, from).await?;
        drop(mark);
        self.after(item, from).await
    }

    async fn fetch(&self, mark: &Mark<'_>, from: Source<'_>) -> Answer<Fetched> {
        let item = mark.download.0;
        let is_updated = if let Item::Geo(kind) = item {
            let Router { core, is_followed } = self.now.router().ok_or_else(no_core)?;
            let mut left = Fetched::Landed;
            if is_followed {
                let ended = self
                    .now
                    .state()
                    .run(move |state| Ok(state.downloads.geo_end(item)));
                left = Fetched::LeftToCore(ended.await?);
            }
            return match core.call("geo.update", json!({"type": kind})).await {
                Err(error) if !conflicts(&error, "updating") => Err(error),
                _ => Ok(left),
            };
        } else {
            let core = self.now.core();
            if core.is_none() && !matches!(item, Item::IconSet(_)) {
                return Err(no_core());
            }
            let fetch = Fetch {
                core: core.as_ref(),
                net: self.now.net(),
                state: self.now.state(),
                host: self.now.host(),
            };
            let change = match from {
                Source::Changed(change) => change,
                _ => Change::default(),
            };
            // The tunnel's Core downloads it once it runs.
            let is_left =
                self.now.host().kind().leaves_rule_sets_to_core() && !self.now.is_tunnel_up();
            match (item, from) {
                (Item::Profile(_), Source::Subscription { row, still }) => {
                    let still = still.clone();
                    fetch.new_subscription(mark, row.clone(), still).await?
                }
                (Item::Module(_), Source::New(New::Module { row, file })) => {
                    fetch.new_module(mark, row.clone(), file.as_deref()).await?
                }
                (Item::RuleSet(id), Source::New(New::RuleSet { row, file })) => {
                    let file = file.as_deref();
                    fetch
                        .new_rule_set(mark, id, row.clone(), file, is_left)
                        .await?
                }
                (
                    Item::IconSet(_),
                    Source::New(New::IconSet {
                        row,
                        file,
                        fallback,
                    }),
                ) => {
                    let file = file.as_deref();
                    fetch
                        .new_icon_set(mark, row.clone(), file, fallback)
                        .await?
                }
                (Item::Module(id), _) => {
                    fetch
                        .module(mark, id, change.url, change.user_agent)
                        .await?
                }
                (Item::Script(id), _) => fetch.script(mark, id, change.url).await?,
                (Item::Profile(id), _) => fetch.subscription(mark, id, false).await?,
                (Item::RuleSet(id), _) => fetch.changed_rule_set(mark, id, change, is_left).await?,
                (Item::IconSet(id), _) => fetch.icon_set(mark, id, change).await?,
                (Item::Geo(_), _) => unreachable!("fetched above"),
            }
        };
        match is_updated {
            true => Ok(Fetched::Landed),
            false => Err(superseded()),
        }
    }

    async fn after(&self, item: Item, from: Source<'_>) -> Answer<After> {
        if let Item::IconSet(_) | Item::Geo(_) = item {
            return Ok(After::Nothing);
        }
        let settings = self.now.settings()?;
        if let Item::Module(id) = item {
            if !settings.decrypts() {
                return Ok(After::Nothing);
            }
            let row = self.read(move |state| row(&state.database.conn, &MITM_MODULES, id));
            let is_on = row.await?.is_some_and(|row| row["enabled"] == 1);
            return Ok(match from {
                Source::Own | Source::Changed(_) if is_on => After::Refetch(id),
                _ => After::Apply { force: false },
            });
        }
        let current = settings.current_profile();
        let setup = self.read(move |state| Setup::read(&state.database.conn, settings, current));
        let setup = setup.await?;
        let apply = |applies: bool, force| match applies {
            true => After::Apply { force },
            false => After::Nothing,
        };
        Ok(match item {
            Item::Profile(id) if Some(id) == current => match from {
                Source::Subscription { .. } => After::Switched,
                _ => apply(true, false),
            },
            Item::Profile(id) => apply(setup.takes_nodes_of(id), true),
            Item::Script(id) => apply(setup.script() == Some(id), false),
            Item::RuleSet(id) => {
                let mut used = setup.used_rule_sets().into_iter();
                match (used.find(|(used, _, _)| *used == id), from) {
                    (None, _) => After::Nothing,
                    (Some((_, label, _)), Source::Own) => After::Reload(label),
                    (Some((_, label, _)), Source::Changed(change)) if change.is_of_file() => {
                        After::Reload(label)
                    }
                    (Some(_), _) => After::Apply { force: false },
                }
            }
            Item::Module(_) | Item::IconSet(_) | Item::Geo(_) => After::Nothing,
        })
    }

    /// Whoever calls this then checks [`Due::Modules`], whose files no backup has.
    /// A recipe leaves out each module that lacks consent, even if this never ends.
    pub async fn restored(&self) -> Answer<()> {
        let found = self.read_texts(
            |_| true,
            |read| {
                let asked = Read::of(&read.declared_scripts, read.asks_consent());
                (asked, read.meta.icon.unwrap_or_default())
            },
        );
        let (found, home) = (found.await?, self.now.host().home.clone());
        let rechecked = self.now.state().change(move |state| {
            state.write(|tx, _| {
                let mut found = found.iter();
                found.try_for_each(|(row, text, read)| -> Result<()> {
                    recheck(tx, &home, row, text.as_deref(), read.as_ref())
                })
            })
        });
        rechecked.await
    }

    /// Of the modules an older build or its backup left without.
    pub async fn read_icons(&self) -> Answer<()> {
        let found = self.read_texts(|row| row["icon"].is_null(), |read| read.meta.icon);
        let (found, home) = (found.await?, self.now.host().home.clone());
        if found.is_empty() {
            return Ok(());
        }
        let kept = self.now.state().change(move |state| {
            state.write(|tx, _| {
                let mut found = found.iter();
                found.try_for_each(|(row, text, icon)| -> Result<()> {
                    let Some(icon) = icon else {
                        return Ok(());
                    };
                    let icon = icon.as_deref().unwrap_or_default();
                    keep_icon(tx, &home, row, text.as_deref(), icon)
                })
            })
        });
        kept.await
    }

    /// Each module `of` names, its text, and what `take` leaves of reading it.
    async fn read_texts<T: Send + 'static>(
        &self,
        of: fn(&Json) -> bool,
        take: fn(ModuleDef) -> T,
    ) -> Answer<Vec<(Json, Option<String>, Option<T>)>> {
        let modules = self.read(|state| {
            let modules = queries::all(&MITM_MODULES)(&state.database.conn, queries::Empty {})?;
            Ok(rows(modules))
        });
        let (mut modules, host) = (modules.await?, self.now.host().clone());
        modules.retain(of);
        if modules.is_empty() {
            return Ok(vec![]);
        }
        on_parse_stack(move || {
            let found = modules.into_iter().map(|row| {
                let text = text_of_module(&host.home, row["id"].as_i64().unwrap_or_default());
                let read = text.as_ref();
                let read = read.and_then(|text| definition(&host, &row, text).ok());
                (row, text, read.map(take))
            });
            found.collect::<Vec<_>>()
        })
        .await
    }

    fn read<R: Send + 'static>(
        &self,
        read: impl FnOnce(&State) -> Result<R> + Send + 'static,
    ) -> impl Future<Output = Answer<R>> + Send + 'static {
        self.now.state().run(|state| Ok(read(state)?))
    }
}

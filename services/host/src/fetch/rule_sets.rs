//! A rule set's rules, which the Core reads before they are kept.

use std::time::Duration;

use concord_proto::ApiError;
use futures_util::stream::{self, StreamExt};
use serde_json::{json, Map, Value as Json};
use tokio::time::timeout;

use super::{edit, is_no_rules, Answer, Change, Fetch, Staged, AT_ONCE};
use crate::files::{read_staged, remove, rename, resolve, rule_set_entry, rule_set_name};
use crate::recipe::{row, Core, Setup};
use crate::record::{Create, Update};
use crate::schema::CLASH_PROVIDERS;
use crate::state::State;
use crate::updates::downloads::Mark;
use crate::updates::Item;
use crate::{rule_sets, Error};

const LONGEST_BEFORE_A_START: Duration = Duration::from_secs(5);

impl<C: Core> Fetch<'_, C> {
    /// One that cannot be got is a warning, for the config is made without.
    pub async fn rule_sets(&self, setup: &Setup, tunnel_up: bool, warnings: &mut Vec<String>) {
        let sets = setup.used_rule_sets().into_iter();
        let got = stream::iter(sets.map(|(id, label, url)| async move {
            let entry = rule_set_entry(id, &url);
            let path = resolve(&self.host.home, &entry);
            let done = if path.exists() {
                remove(&path.with_added_extension("mrs")).map_err(ApiError::from)
            } else if url.is_empty() || tunnel_up {
                Ok(())
            } else {
                self.rule_set(id, url).await.map(drop)
            };
            done.err().map(|error| format!("rule set {label}: {error}"))
        }));
        let got = got.buffered(AT_ONCE).collect::<Vec<_>>();
        let got = match self.host.kind().leaves_rule_sets_to_core() {
            true => timeout(LONGEST_BEFORE_A_START, got)
                .await
                .unwrap_or_else(|_| {
                    let left = "rule sets: the Core is to download what is not there yet";
                    vec![Some(left.to_owned())]
                }),
            false => got.await,
        };
        warnings.extend(got.into_iter().flatten());
    }

    /// Without its rules where `is_left` to the Core, unless `file` has them.
    pub async fn new_rule_set(
        &self,
        mark: &Mark<'_>,
        id: i64,
        mut row: Map<String, Json>,
        file: Option<&str>,
        is_left: bool,
    ) -> Answer<bool> {
        let url = row.get("url").and_then(Json::as_str).unwrap_or_default();
        let staged = match file {
            None if is_left => None,
            file => {
                let (staged, kind) = self.rules(mark, id, url, file).await?;
                row.extend(kind);
                Some(staged)
            }
        };
        let file = staged.as_ref().map(|staged| staged.entry.clone());
        self.land(mark, move |tx, files| {
            rule_sets::create(tx, files, Create { row, file })?;
            Ok(true)
        })
        .await
    }

    pub async fn changed_rule_set(
        &self,
        mark: &Mark<'_>,
        id: i64,
        change: Change<'_>,
        is_left: bool,
    ) -> Answer<bool> {
        let row = self
            .state
            .run(move |state| Ok(row(&state.database.conn, &CLASH_PROVIDERS, id)?));
        let row = row.await?.unwrap_or_default();
        let Some(from) = row["url"].as_str() else {
            return Ok(false);
        };
        let url = change.url.unwrap_or(from);
        if url.is_empty() && change.file.is_none() {
            return Ok(false);
        }
        let is_left = is_left && change.url.is_some();
        let (staged, mut set) = match is_left {
            true => (None, Map::new()),
            false => {
                let (staged, kind) = self.rules(mark, id, url, change.file).await?;
                (Some(staged), kind)
            }
        };
        set.insert("url".into(), url.into());
        set.extend(change.name.map(|name| ("label".into(), name.into())));
        let (edit, file) = (edit(from, set), staged.as_ref().map(|it| it.entry.clone()));
        self.land(mark, move |tx, files| {
            rule_sets::update(tx, files, Update { id, edit, file })
        })
        .await
    }

    /// For a tunnel's Core, which downloads a set that had no file.
    pub async fn record_rule_sets(&self, warnings: &mut Vec<String>) -> Answer<()> {
        let sets = self
            .state
            .run(|state| Ok(rule_sets::remote(&state.database.conn)?));
        for (id, url) in sets.await? {
            let entry = rule_set_entry(id, &url);
            if resolve(&self.host.home, &entry).exists() {
                let done = self.record_rule_set(id, url).await;
                warnings.extend(done.err().map(|error| format!("{entry}: {error}")));
            }
        }
        Ok(())
    }

    async fn record_rule_set(&self, id: i64, url: String) -> Answer<()> {
        let params = json!({"name": rule_set_name(id, &url)});
        let mut info = self.core()?.call("ruleSet.inspect", params).await?;
        let edit = edit(url, kind_of(&mut info));
        let file = None;
        let change = move |state: &mut State| {
            state.write(|tx, files| rule_sets::update(tx, files, Update { id, edit, file }))
        };
        self.state.change(change).await.map(drop)
    }

    async fn rule_set(&self, id: i64, url: String) -> Answer<bool> {
        let mark = Mark::start(self.state, Item::RuleSet(id)).await?;
        let (staged, kind) = self.rules(&mark, id, &url, None).await?;
        let (edit, file) = (edit(url, kind), Some(staged.entry.clone()));
        self.land(&mark, move |tx, files| {
            rule_sets::update(tx, files, Update { id, edit, file })
        })
        .await
    }

    /// From `file`, or else from `url`, with what the Core found them to be.
    async fn rules(
        &self,
        mark: &Mark<'_>,
        id: i64,
        url: &str,
        file: Option<&str>,
    ) -> Answer<(Staged, Map<String, Json>)> {
        let home = &self.host.home;
        let staged = Staged::new(home)?;
        // The Core reads one only in that directory.
        let read = Staged::beside(home, &rule_set_entry(id, url), mark.download.1)?;
        let name = read.path.file_name().and_then(|name| name.to_str());
        let params = if let Some(file) = file {
            read.write(&read_staged(home, file)?)?;
            json!({"name": name})
        } else {
            match read.download(self.net, url).await {
                // The Core's empty config refuses the app's requests, but not its own.
                Err(error) if is_no_rules(&error) => json!({"name": name, "url": url}),
                downloaded => {
                    downloaded?;
                    json!({"name": name, "refuseEmpty": true})
                }
            }
        };
        let mut info = self.core()?.call("ruleSet.inspect", params).await?;
        rename(&read.path, &staged.path).map_err(|error| Error::io(&staged.path)(error))?;
        Ok((staged, kind_of(&mut info)))
    }
}

fn kind_of(info: &mut Json) -> Map<String, Json> {
    let kind = ["behavior", "format"].map(|key| (key.to_owned(), info[key].take()));
    Map::from_iter(kind)
}

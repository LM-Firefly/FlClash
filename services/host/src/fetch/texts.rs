//! A script's and a module's text, downloaded anew.

use std::ffi::OsStr;
use std::path::Path;

use concord_proto::types::{MitmIgnoreReason, MitmModuleView};
use concord_proto::ApiError;
use percent_encoding::percent_decode_str;
use serde_json::{json, Map, Value as Json};
use url::Url;

use super::{download, edit, now, Answer, Fetch, Staged, LARGEST};
use crate::files::{module_limit, read_staged};
use crate::modules::{self, Read};
use crate::recipe::modules::view;
use crate::recipe::{row, Core};
use crate::record::{self, Record, Update};
use crate::schema::{Table, MITM_MODULES, SCRIPTS};
use crate::scripts;
use crate::updates::downloads::Mark;
use crate::Result;

impl<C: Core> Fetch<'_, C> {
    /// From `to`, which becomes its URL, or from the one it has. False when
    /// what changed meanwhile won, as for all of these.
    pub async fn script(&self, mark: &Mark<'_>, id: i64, to: Option<&str>) -> Answer<bool> {
        let Some((row, url)) = self.source(&SCRIPTS, id, to).await? else {
            return Ok(false);
        };
        let (staged, text) = self.text(&url, LARGEST, None).await?;
        // A profile runs as if it had none where its script is empty.
        if text.trim().is_empty() {
            return Err(ApiError::invalid_field("script", "the script is empty"));
        }
        let set = Map::from_iter([
            ("url".to_owned(), url.into()),
            ("last_update_time".into(), now().into()),
        ]);
        let (edit, file) = (edit(row["url"].clone(), set), Some(staged.entry.clone()));
        self.land(mark, move |tx, files| {
            scripts::update(tx, files, Update { id, edit, file })
        })
        .await
    }

    /// From `to` and as `user_agent` where given, which the row then keeps.
    pub async fn module(
        &self,
        mark: &Mark<'_>,
        id: i64,
        to: Option<&str>,
        user_agent: Option<&str>,
    ) -> Answer<bool> {
        let Some((row, url)) = self.source(&MITM_MODULES, id, to).await? else {
            return Ok(false);
        };
        let chosen = user_agent.map(modules::stored_user_agent).transpose()?;
        let given = chosen.unwrap_or_else(|| row["user_agent"].as_str());
        let agent = modules::user_agent(given, Some(&url));
        let text = self.text(&url, module_limit().bytes(), agent).await?;
        let (staged, read, mut set) = self.module_of(&row, text).await?;
        set.insert("url".into(), url.into());
        if let Some(chosen) = chosen {
            set.insert("user_agent".into(), chosen.into());
        }
        let update = modules::Update {
            module: Update {
                id,
                edit: edit(row["url"].clone(), set),
                file: Some(staged.entry.clone()),
            },
            read: Some(read),
        };
        self.land(mark, move |tx, files| {
            let module = Record::find(tx, &MITM_MODULES, id)?;
            match module.is_some_and(|module| modules::is_as_read(&module, &row)) {
                true => modules::update(tx, files, update),
                false => Ok(false),
            }
        })
        .await
    }

    pub async fn new_module(
        &self,
        mark: &Mark<'_>,
        mut row: Map<String, Json>,
        file: Option<&str>,
    ) -> Answer<bool> {
        let text = match file {
            Some(file) => {
                let staged = Staged::new(&self.host.home)?;
                staged.write(&read_staged(&self.host.home, file)?)?;
                staged.into_text()?
            }
            None => {
                let given = row.get("user_agent").and_then(Json::as_str);
                let chosen = modules::stored_user_agent(given.unwrap_or_default())?;
                let chosen = chosen.map(str::to_owned);
                let url = row.get("url").and_then(Json::as_str).unwrap_or_default();
                let agent = modules::user_agent(chosen.as_deref(), Some(url));
                let text = self.text(url, module_limit().bytes(), agent).await?;
                let name = name_at(url);
                row.insert("name".into(), name.into());
                row.insert("user_agent".into(), chosen.into());
                text
            }
        };
        row.insert("arguments".into(), json!({}));
        let given = row.clone().into();
        let (staged, read, set) = self.module_of(&given, text).await?;
        row.extend(set);
        let file = Some(staged.entry.clone());
        let create = modules::Create {
            module: record::Create { row, file },
            read,
            first: false,
        };
        self.land(mark, move |tx, files| {
            modules::create(tx, files, create)?;
            Ok(true)
        })
        .await
    }

    async fn module_of(
        &self,
        row: &Json,
        (staged, text): (Staged, String),
    ) -> Answer<(Staged, Read, Map<String, Json>)> {
        let view = view(self.core()?, self.host, row, &text).await?;
        let read = Read::of(&view.declared_scripts, view.asks_consent);
        Ok((staged, read, described(&view)?))
    }

    pub(super) async fn source(
        &self,
        table: &'static Table,
        id: i64,
        to: Option<&str>,
    ) -> Answer<Option<(Json, String)>> {
        let row = self
            .state
            .run(move |state| Ok(row(&state.database.conn, table, id)?));
        Ok(row.await?.and_then(|row| {
            let url = to.or(row["url"].as_str())?.to_owned();
            Some((row, url))
        }))
    }

    async fn text(
        &self,
        url: &str,
        largest: u64,
        user_agent: Option<&str>,
    ) -> Answer<(Staged, String)> {
        let staged = Staged::new(&self.host.home)?;
        let headers = user_agent.map(|agent| ("user-agent".to_owned(), agent.to_owned()));
        let headers = headers.into_iter().collect();
        download::get(self.net, url, headers, &staged.path, largest).await?;
        Ok(staged.into_text()?)
    }
}

/// The columns its text says. Its own files are of the text before.
pub(crate) fn described(view: &MitmModuleView) -> Answer<Map<String, Json>> {
    if is_no_module(view) {
        return Err(ApiError::invalid_field("module", "not a module"));
    }
    let meta = view.meta.clone();
    let mut set = Map::from_iter([
        ("last_update_time".to_owned(), now().into()),
        ("description".into(), meta.desc.unwrap_or_default().into()),
        ("system".into(), meta.system.into()),
        ("icon".into(), meta.icon.unwrap_or_default().into()),
        ("resources".into(), json!({})),
    ]);
    set.extend(meta.name.map(|name| ("name".into(), name.into())));
    Ok(set)
}

impl Staged {
    /// As Dart decodes a text: without its mark, and whatever is not UTF-8 replaced.
    pub(super) fn into_text(self) -> Result<(Self, String)> {
        let body = self.read()?;
        let text = String::from_utf8_lossy(&body);
        let text = text.strip_prefix('\u{feff}').unwrap_or(&text).to_owned();
        self.write(text.as_bytes())?;
        Ok((self, text))
    }
}

/// What a module is called that has no name of its own: its file's in the URL.
fn name_at(url: &str) -> String {
    let file = file_at(url);
    let name = file.as_deref().unwrap_or(url);
    let stem = Path::new(name).file_stem().and_then(OsStr::to_str);
    stem.unwrap_or(name).to_owned()
}

pub(crate) fn file_at(url: &str) -> Option<String> {
    let address = Url::parse(url).ok()?;
    let file = address
        .path_segments()?
        .rfind(|segment| !segment.is_empty())?;
    Some(percent_decode_str(file).decode_utf8_lossy().into_owned())
}

fn is_no_module(view: &MitmModuleView) -> bool {
    let mut issues = view.issues.iter();
    let has_lines = view.views.values().any(|lines| !lines.is_empty())
        || issues.any(|(list, lines)| list != "force-http-hostname" && !lines.is_empty());
    let is_section = |line: &concord_proto::types::MitmModuleIgnored| {
        line.reason == MitmIgnoreReason::Section && line.detail.is_none()
    };
    !has_lines
        && view.rules.is_empty()
        && view.rule_sets.is_empty()
        && view.arguments.is_empty()
        && view.resources.is_empty()
        && view.declared_scripts.is_empty()
        && serde_json::to_value(&view.network).is_ok_and(|network| network == json!({}))
        && view.ignored.iter().all(is_section)
}

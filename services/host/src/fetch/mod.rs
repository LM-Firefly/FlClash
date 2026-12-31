//! Downloads subscriptions, scripts, modules and rule sets.

pub(crate) mod download;
mod headers;
mod icon_sets;
mod rule_sets;
mod texts;

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::SystemTime;

use concord_proto::{ApiError, ErrorData};
use hyper::HeaderMap;
use rusqlite::{Connection, OptionalExtension};
use serde_json::{Map, Value as Json};

use crate::files::{profile_entries, resolve, Changes, Temporary, TEMP};
use crate::label::trim;
use crate::making::config_of;
use crate::net::Net;
use crate::recipe::{Core, HostFacts};
use crate::record::{Create, Edit, Update};
use crate::state::State;
use crate::updates::downloads::Mark;
use crate::updates::{no_core, seconds, Item, Still};
use crate::worker::Worker;
use crate::{profiles, Error, Result};

use download::unlabeled;
pub(crate) use download::LARGEST;
pub(crate) use headers::USERINFO;
pub(crate) use texts::described;
pub(crate) use texts::file_at;

type Answer<T> = std::result::Result<T, ApiError>;

pub(crate) const AT_ONCE: usize = 8;

pub(crate) struct Fetch<'a, C> {
    /// None only for what asks nothing of it.
    pub core: Option<&'a C>,
    pub net: &'a Net,
    pub state: &'a Worker<State>,
    pub host: &'a HostFacts,
}

pub(crate) struct Staged {
    pub entry: String,
    pub path: Temporary,
}

impl Staged {
    /// Makes the directory, or a Core running as root would.
    pub fn new(home: &Path) -> Result<Self> {
        static LAST: AtomicU64 = AtomicU64::new(0);
        let number = LAST.fetch_add(1, Ordering::Relaxed);
        let entry = format!("{TEMP}/download-{}-{number}", std::process::id());
        let path = Temporary::new(resolve(home, &entry));
        let directory = home.join(TEMP);
        fs::create_dir_all(&directory).map_err(Error::io(&directory))?;
        Ok(Staged { entry, path })
    }

    fn beside(home: &Path, entry: &str, number: u64) -> Result<Self> {
        let entry = format!("{entry}.{number}.new");
        let path = Temporary::new(resolve(home, &entry));
        let directory = path.parent().expect("a file in a directory");
        fs::create_dir_all(directory).map_err(Error::io(directory))?;
        Ok(Staged { entry, path })
    }

    async fn download(&self, net: &Net, url: &str) -> Answer<(Vec<u8>, HeaderMap)> {
        let headers = download::get(net, url, vec![], &self.path, LARGEST).await?;
        let mut body = self.read()?;
        if let Some(inflated) = unlabeled(&body, LARGEST)? {
            self.write(&inflated)?;
            body = inflated;
        }
        Ok((body, headers))
    }

    fn read(&self) -> Result<Vec<u8>> {
        fs::read(&*self.path).map_err(Error::io(&self.path))
    }

    fn write(&self, body: &[u8]) -> Result<()> {
        fs::write(&*self.path, body).map_err(Error::io(&self.path))
    }
}

pub(crate) async fn into_temp(net: &Net, home: &Path, url: &str) -> Answer<PathBuf> {
    let staged = Staged::new(home)?;
    staged.download(net, url).await?;
    Ok(staged.path.keep())
}

#[derive(Clone, Copy, Default)]
pub(crate) struct Change<'a> {
    pub url: Option<&'a str>,
    pub name: Option<&'a str>,
    pub file: Option<&'a str>,
    /// A module's, empty for none.
    pub user_agent: Option<&'a str>,
}

impl Change<'_> {
    pub fn is_of_file(&self) -> bool {
        self.url.is_none() && self.name.is_none()
    }
}

/// What a subscription's server said about it.
struct Said {
    name: Option<String>,
    info: Json,
}

impl Said {
    fn columns(self, label: &str) -> Map<String, Json> {
        let mut columns = Map::from_iter([
            ("subscription_info".to_owned(), self.info),
            ("last_update_date".to_owned(), now().into()),
        ]);
        if trim(label).is_empty() {
            columns.insert("label".into(), self.name.unwrap_or_default().into());
        }
        columns
    }
}

impl<C: Core> Fetch<'_, C> {
    fn core(&self) -> Answer<&C> {
        self.core.ok_or_else(no_core)
    }

    pub async fn missing_subscription(&self, profile: i64) -> Answer<bool> {
        let [config, _] = profile_entries(profile);
        if resolve(&self.host.home, &config).exists() {
            return Ok(false);
        }
        let mark = Mark::start(self.state, Item::Profile(profile)).await?;
        self.subscription(&mark, profile, true).await
    }

    /// False for a profile that is no subscription, or was edited, deleted or
    /// given a file while this downloaded, or has one by now with `if_missing`.
    pub async fn subscription(
        &self,
        mark: &Mark<'_>,
        profile: i64,
        if_missing: bool,
    ) -> Answer<bool> {
        let [config, _] = profile_entries(profile);
        let row = self.state.run(move |state| {
            let sql = "SELECT url, age_secret_key FROM profiles WHERE id = ? AND type = 'url'";
            let row = state.database.conn.query_row(sql, [profile], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, Option<String>>(1)?))
            });
            Ok(row.optional().map_err(Error::from)?)
        });
        let Some((url, key)) = row.await? else {
            return Ok(false);
        };
        let key = key.unwrap_or_default();
        let (staged, said) = self.subscription_at(&url, &key).await?;
        let file = Some(staged.entry.clone());
        self.land(mark, move |tx, files| {
            if if_missing && files.has(&config) {
                return Ok(false);
            }
            let sql = "SELECT label FROM profiles WHERE id = ?";
            let label = tx.query_row(sql, [profile], |row| row.get::<_, String>(0));
            let label = label.optional()?.unwrap_or_default();
            let edit = edit(url, said.columns(&label));
            let id = profile;
            profiles::update(tx, files, Update { id, edit, file })
        })
        .await
    }

    /// Becomes the current profile where there is none.
    pub async fn new_subscription(
        &self,
        mark: &Mark<'_>,
        mut row: Map<String, Json>,
        still: Still,
    ) -> Answer<bool> {
        let text = |column| row.get(column).and_then(Json::as_str).unwrap_or_default();
        let (url, key) = (text("url"), text("age_secret_key"));
        let (staged, said) = self.subscription_at(url, key).await?;
        let columns = said.columns(text("label"));
        row.extend(columns);
        let file = Some(staged.entry.clone());
        self.land_on(mark, move |state| {
            let label = row.get("label").and_then(Json::as_str);
            still(state, label.unwrap_or_default())?;
            profiles::create(state, Create { row, file }).map(|()| true)
        })
        .await
    }

    async fn subscription_at(&self, url: &str, key: &str) -> Answer<(Staged, Said)> {
        let staged = Staged::new(&self.host.home)?;
        let (body, headers) = staged.download(self.net, url).await?;
        if let Some(config) = config_of(body, key).await? {
            staged.write(config.as_bytes())?;
        }
        let said = Said {
            name: headers::file_name(&headers),
            info: headers::subscription_info(&headers),
        };
        Ok((staged, said))
    }

    async fn land(
        &self,
        mark: &Mark<'_>,
        change: impl FnOnce(&Connection, &mut Changes) -> Result<bool> + Send + 'static,
    ) -> Answer<bool> {
        self.land_on(mark, |state| state.write(change)).await
    }

    async fn land_on(
        &self,
        mark: &Mark<'_>,
        change: impl FnOnce(&mut State) -> Result<bool> + Send + 'static,
    ) -> Answer<bool> {
        let download = mark.download;
        let landed = self
            .state
            .change(move |state| match state.downloads.has(download) {
                true => change(state),
                false => Ok(false),
            });
        landed.await
    }
}

pub(crate) fn is_no_rules(error: &ApiError) -> bool {
    matches!(&error.data, ErrorData::Conflict { state: Some(state) } if state == "no_rules")
}

/// Dropped once the row is gone or reads from another URL.
fn edit(url: impl Into<Json>, set: Map<String, Json>) -> Edit {
    Edit {
        expect: Map::from_iter([("url".to_owned(), url.into())]),
        set,
        unset: vec![],
    }
}

fn now() -> i64 {
    seconds(SystemTime::now())
}

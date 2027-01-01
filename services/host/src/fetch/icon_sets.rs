//! An icon set's list of icons.

use concord_proto::ApiError;
use rusqlite::OptionalExtension;
use serde_json::{Map, Value as Json};

use super::{edit, now, Answer, Change, Fetch, Staged};
use crate::files::read_staged;
use crate::icons::{self, Gallery};
use crate::label::trim;
use crate::recipe::Core;
use crate::record::Update;
use crate::schema::ICON_SETS;
use crate::updates::downloads::Mark;
use crate::updates::Item;
use crate::Error;

impl<C: Core> Fetch<'_, C> {
    pub async fn icon_set(&self, mark: &Mark<'_>, id: i64, change: Change<'_>) -> Answer<bool> {
        let Some((row, url)) = self.source(&ICON_SETS, id, change.url).await? else {
            return Ok(false);
        };
        let icons = self.gallery(&url, None).await?.icons;
        let mut set = Map::from_iter([
            ("url".to_owned(), url.into()),
            ("icons".into(), icons),
            ("last_update_time".into(), now().into()),
        ]);
        set.extend(change.name.map(|name| ("name".into(), name.into())));
        let edit = edit(row["url"].clone(), set);
        let file = None;
        self.land(mark, move |tx, _| {
            icons::update(tx, Update { id, edit, file })
        })
        .await
    }

    /// Updates the one that is there already for its URL, keeping its name
    /// unless given another.
    pub async fn new_icon_set(
        &self,
        mark: &Mark<'_>,
        mut row: Map<String, Json>,
        file: Option<&str>,
        fallback: &str,
    ) -> Answer<bool> {
        let text = |column| row.get(column).and_then(Json::as_str).unwrap_or_default();
        let (url, name) = (text("url").to_owned(), trim(text("name")).to_owned());
        if file.is_none() {
            let url = url.clone();
            let known = self.state.run(move |state| {
                let sql = "SELECT id FROM icon_sets WHERE url = ? LIMIT 1";
                let known = state.database.conn.query_row(sql, [url], |row| row.get(0));
                Ok(known.optional().map_err(Error::from)?)
            });
            if let Some(known) = known.await? {
                let name = Some(name.as_str()).filter(|name| !name.is_empty());
                let change = Change {
                    name,
                    ..Change::default()
                };
                let mark = Mark::start(self.state, Item::IconSet(known)).await?;
                return self.icon_set(&mark, known, change).await;
            }
        }
        let gallery = self.gallery(&url, file).await?;
        let names = [name, gallery.name, fallback.to_owned()];
        let name = names.into_iter().find(|name| !name.is_empty());
        row.insert("name".into(), name.into());
        row.insert("icons".into(), gallery.icons);
        row.insert("last_update_time".into(), now().into());
        self.land(mark, move |tx, _| {
            icons::create(tx, &row)?;
            Ok(true)
        })
        .await
    }

    async fn gallery(&self, url: &str, file: Option<&str>) -> Answer<Gallery> {
        let staged = Staged::new(&self.host.home)?;
        match file {
            Some(file) => staged.write(&read_staged(&self.host.home, file)?)?,
            None => drop(staged.download(self.net, url).await?),
        }
        let (_staged, text) = staged.into_text()?;
        let gallery = Gallery::read(&text);
        gallery.ok_or_else(|| ApiError::invalid_field("icon_set", "not an icon set"))
    }
}

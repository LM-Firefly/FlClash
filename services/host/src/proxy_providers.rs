//! A custom profile's proxy providers: the entries of `overrides/proxy-providers`,
//! each taking the nodes of the profile its `source` names, or else of the one
//! its own name names. The app reads them the same way, as the samples in
//! `tests/proxy_providers.json` hold both to.

use concord_proto::ApiError;
use rusqlite::Connection;
use serde::Deserialize;
use serde_json::{json, Map, Value as Json};

use crate::label::trim;
use crate::queries;
use crate::recipe::{self, group_options, texts};
use crate::record::{self, Record};
use crate::references::{Change, Rename};
use crate::schema::{PROFILES, PROXY_GROUPS};
use crate::Result;

pub(crate) const ENTRIES: &str = "proxy-providers";
const GROUPS: &str = "SELECT id FROM proxy_groups WHERE profile_id = ?
                      ORDER BY \"order\" NULLS LAST, id";

#[derive(Debug, PartialEq)]
pub(crate) struct Provider<'a> {
    pub name: &'a str,
    pub source: &'a str,
}

/// The entries with a source and the names in `uses`, in the order they were
/// added. An entry that is neither is what an earlier version left behind.
pub(crate) fn listed<'a>(
    entries: &'a Json,
    uses: impl IntoIterator<Item = &'a str>,
) -> Vec<Provider<'a>> {
    let mut used: Vec<&str> = vec![];
    for name in uses {
        if !used.contains(&name) {
            used.push(name);
        }
    }
    let entries = entries.as_object();
    let own = entries.into_iter().flatten();
    let own = own.filter_map(|(name, entry)| {
        let source = source(entry);
        let provider = Provider {
            name,
            source: source.unwrap_or(name),
        };
        (source.is_some() || used.contains(&name.as_str())).then_some(provider)
    });
    let bare = used.iter().copied();
    let bare = bare.filter(|name| entries.is_none_or(|entries| !entries.contains_key(*name)));
    let bare = bare.map(|name| Provider { name, source: name });
    own.chain(bare).collect()
}

/// Those the config of `groups` declares.
pub(crate) fn written<'a>(entries: &'a Json, groups: &'a [Json]) -> Vec<Provider<'a>> {
    let uses = groups.iter().flat_map(|group| texts(&group["use"]));
    let mut written = listed(entries, uses);
    written.retain(|provider| {
        let takes = |group: &Json| takes(&group["use"], &group["definition"], provider.name);
        groups.iter().any(takes)
    });
    written
}

/// Whether a group takes the listed provider `name`, by naming it or all of them.
fn takes(uses: &Json, definition: &Json, name: &str) -> bool {
    texts(uses).any(|used| used == name)
        || group_options(definition)["include-all-providers"] == true
}

/// Those a provider can take nodes from, by label.
pub(crate) fn sources(conn: &Connection) -> Result<Map<String, Json>> {
    let rows = queries::all(&PROFILES)(conn, queries::Empty {})?;
    Ok(recipe::providers(&recipe::rows(rows)))
}

/// Whether a group that takes every provider finds one the config declares.
pub(crate) fn provides_any(entries: &Json, groups: &[Record], sources: &Map<String, Json>) -> bool {
    let used: Vec<_> = groups.iter().flat_map(uses_of).collect();
    let listed = listed(entries, used.iter().map(String::as_str));
    listed
        .iter()
        .any(|provider| sources.contains_key(provider.source))
}

/// Gives each name the groups of `profile` use the source it stands for, so it
/// is still there once no group uses it.
pub(crate) fn adopt(tx: &Connection, profile: i64) -> Result<()> {
    let mut listing = Listing::read(tx, profile)?;
    let used: Vec<_> = listing.groups.iter().flat_map(uses_of).collect();
    for name in used {
        let entry = listing.entry(&name);
        if source(entry).is_none() {
            entry["source"] = name.into();
        }
    }
    listing.write(tx)
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Save {
    profile: i64,
    /// Absent for one that is new.
    from: Option<String>,
    name: String,
    source: String,
    options: Map<String, Json>,
}

pub(crate) fn save(tx: &Connection, save: Save) -> Result<()> {
    adopt(tx, save.profile)?;
    let mut listing = Listing::read(tx, save.profile)?;
    let (from, name) = (save.from.as_deref(), trim(&save.name));
    match name {
        "" => return Err(ApiError::invalid_field("name", "a provider needs a name").into()),
        "default" => return Err(taken("name_reserved", "the Core keeps this name")),
        _ => {}
    }
    if save.source.is_empty() {
        return Err(record::refused("source"));
    }
    if let Some(from) = from {
        if !listing.lists(from) {
            return Err(ApiError::not_found(ENTRIES, from).into());
        }
    }
    let renamed = from != Some(name);
    if renamed {
        if listing.lists(name) {
            return Err(taken("name_taken", "another provider has this name"));
        }
        if listing
            .groups
            .iter()
            .any(|group| group.text("name") == name)
        {
            return Err(taken("name_of_group", "a group has this name"));
        }
        listing.entries().shift_remove(name);
        if let Some(from) = from {
            listing.rename(Rename { from, to: name })?;
        }
    }
    let mut entry = Map::from_iter([("source".to_owned(), save.source.into())]);
    let options = save.options.into_iter();
    entry.extend(options.filter(|(key, _)| key != "source"));
    *listing.entry(name) = entry.into();
    listing.write(tx)
}

#[derive(Deserialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct Named {
    profile: i64,
    name: String,
}

pub(crate) fn delete(tx: &Connection, named: Named) -> Result<()> {
    let mut listing = Listing::read(tx, named.profile)?;
    listing.change(&Change::Remove(&[named.name.clone()].into()))?;
    if let Some(entries) = listing.existing() {
        entries.shift_remove(&named.name);
    }
    listing.write(tx)
}

/// Follows the new label of a profile in the custom profile `profile`.
pub(crate) fn follow(tx: &Connection, profile: i64, rename: Rename) -> Result<()> {
    let Rename { from, to } = rename;
    let mut listing = Listing::read(tx, profile)?;
    let entry = listing.overrides[ENTRIES].get(from);
    let is_own = entry.and_then(source).is_none_or(|source| source == from);
    let has_entry = entry.is_some();
    let (is_listed, is_taken) = (listing.lists(from), listing.lists(to));
    for (_, entry) in listing.existing().into_iter().flatten() {
        if source(entry) == Some(from) {
            entry["source"] = to.into();
        }
    }
    if is_own && !is_taken && (is_listed || has_entry) {
        if let Some(entries) = listing.existing() {
            entries.shift_remove(to);
        }
        listing.rename(rename)?;
    } else if is_own && is_listed {
        listing.entry(from)["source"] = to.into();
    }
    listing.write(tx)
}

/// A profile's entries and the groups that may name them.
struct Listing {
    profile: Record,
    groups: Vec<Record>,
    overrides: Json,
    before: Json,
}

impl Listing {
    fn read(conn: &Connection, profile: i64) -> Result<Self> {
        let mut query = conn.prepare(GROUPS)?;
        let ids = query.query_map([profile], |row| row.get(0))?;
        let ids = ids.collect::<rusqlite::Result<Vec<i64>>>()?;
        let groups = ids.into_iter();
        let groups = groups.map(|id| Record::read(conn, &PROXY_GROUPS, id));
        let profile = Record::read(conn, &PROFILES, profile)?;
        let overrides = profile.json("overrides").unwrap_or_default();
        Ok(Listing {
            groups: groups.collect::<Result<_>>()?,
            profile,
            before: overrides.clone(),
            overrides,
        })
    }

    fn lists(&self, name: &str) -> bool {
        let used: Vec<_> = self.groups.iter().flat_map(uses_of).collect();
        let listed = listed(&self.overrides[ENTRIES], used.iter().map(String::as_str));
        listed.iter().any(|provider| provider.name == name)
    }

    /// None where the profile has none, which leaves its overrides as they are.
    fn existing(&mut self) -> Option<&mut Map<String, Json>> {
        self.overrides.get_mut(ENTRIES)?.as_object_mut()
    }

    fn entries(&mut self) -> &mut Map<String, Json> {
        if !self.overrides[ENTRIES].is_object() {
            self.overrides[ENTRIES] = json!({});
        }
        self.overrides[ENTRIES]
            .as_object_mut()
            .expect("just made one")
    }

    fn entry(&mut self, name: &str) -> &mut Json {
        let entry = self.entries().entry(name).or_insert(Json::Null);
        if !entry.is_object() {
            *entry = json!({});
        }
        entry
    }

    fn rename(&mut self, rename: Rename) -> Result<()> {
        let change = Change::Rename(rename);
        change.keys(self.overrides.get_mut(ENTRIES));
        self.change(&change)
    }

    fn change(&mut self, change: &Change) -> Result<()> {
        for group in &mut self.groups {
            if let Some(mut used) = group.json("use") {
                change.list(Some(&mut used));
                group.put_json("use", &used)?;
            }
            if let Some(mut definition) = group.json("definition") {
                change.keys(definition.get_mut("use-position"));
                group.put_json("definition", &definition)?;
            }
        }
        Ok(())
    }

    fn write(self, tx: &Connection) -> Result<()> {
        for group in self.groups {
            group.write(tx)?;
        }
        let mut profile = self.profile;
        if self.overrides != self.before {
            profile.put_json("overrides", &self.overrides)?;
        }
        profile.write(tx)
    }
}

fn source(entry: &Json) -> Option<&str> {
    entry["source"].as_str().filter(|source| !source.is_empty())
}

fn uses_of(group: &Record) -> Vec<String> {
    let used = group.json("use").unwrap_or_default();
    texts(&used).map(str::to_owned).collect()
}

fn taken(state: &str, message: &str) -> crate::Error {
    ApiError::conflict(state, message).into()
}

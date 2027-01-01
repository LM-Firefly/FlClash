//! The profiles themselves: their text, which one is current, and their updates.

use std::collections::HashSet;
use std::sync::Arc;

use concord_proto::ApiError;
use query::offered::Needs;
use query::status::Profile;
use query::View;
use rusqlite::Connection;
use serde_json::{json, Value as Json};
use url::Url;

use super::given::{
    AddProfile, Changed, CreateProfile, DeleteProfile, EditProfile, Name, Named, NotRefreshed,
    Refreshed, RenameProfile, NOT_A_SUBSCRIPTION,
};
use super::items::{not_blank, unused};
use super::plain::{of_download, saying};
use super::updates::{within, Ended, Reply, Updated};
use super::writing::{applied, basis, expected, not_current, profile_version, write};
use super::writing::{Guard, Of, Over, Write};
use super::{name_taken, no, told, Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::previews;
use crate::fetch::Staged;
use crate::files::{profile_entries, read_text, resolve, write_staged};
use crate::label::unique;
use crate::listed_profiles::{listed, Listed, ProfileKind};
use crate::making::config_of;
use crate::named_profiles::{one, Content};
use crate::net::web;
use crate::profiles::{fresh, shown};
use crate::queries::{self, provider_users, Empty, Named as Called};
use crate::recipe::{id, row, rows, text, Setup};
use crate::run::status::{now, CoreState};
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::state::State;
use crate::updates::downloads::Mark;
use crate::updates::{no_core, Item, Still};
use crate::Result;

const NONE_TO_UPDATE: &str = "There are no subscriptions.";
pub(super) const ASK_LATER: &str = "Ask list_items in a while, with FlClash open.";

/// What became of an update by name, with what the app's own answer has no room for.
#[derive(Default)]
pub(in crate::engine) struct Refresh {
    pub refreshed: Refreshed,
    started: Option<Vec<String>>,
    already_updating: Vec<String>,
    note: Option<&'static str>,
}

impl Refresh {
    fn told(self) -> Answer<Json> {
        let mut answer = match self.started {
            Some(names) => json!({"started": true, "names": names}),
            None => told(self.refreshed)?,
        };
        if !self.already_updating.is_empty() {
            answer["already_updating"] = json!(self.already_updating);
        }
        if let Some(note) = self.note {
            answer["note"] = note.into();
        }
        Ok(answer)
    }
}

impl Engine {
    /// Refuses what the Core would, while the one before still runs, and answers once the Core
    /// runs the new one.
    async fn use_named(self: Arc<Self>, asker: Asker, of: Name) -> Answer<Profile> {
        let all = self.profiles(asker.sees(&self)?).await?;
        let found = one(&all, &of.name)?;
        let profile = Profile::from(found);
        self.check_stored(found.id, found.kind)
            .await
            .map_err(|error| {
                let (name, why) = (&found.name, &error.message);
                let told = format!("\"{name}\" cannot be used, so nothing was switched: {why}");
                saying(error, told)
            })?;
        let (engine, id) = (self.clone(), profile.id);
        let permit = asker.permit(Needs::Nothing);
        let applied = self.sources.state.change(move |state| {
            let core = engine.while_open()?;
            if core.run().shown().status().core != CoreState::Connected {
                return Err(no_core().into());
            }
            if row(&state.database.conn, &PROFILES, id)?.is_none() {
                return Err(ApiError::not_found("profile", of.name).into());
            }
            permit.check(state)?;
            let before = state.settings();
            let effects = state.edit(Edits::default().set("/currentProfileId", id))?;
            engine.settings_changed(state, &before, effects.beside_the_config());
            Ok(core.apply(false))
        });
        applied.await?.await.map_err(|error| {
            let (name, why) = (&profile.name, &error.message);
            let told = format!("\"{name}\" is the current profile now, but does not run: {why}");
            saying(error, told)
        })?;
        Ok(profile)
    }

    /// Whether the Core would run it. One that was never downloaded is first.
    async fn check_stored(&self, profile: i64, kind: ProfileKind) -> Answer<()> {
        let [entry, _] = profile_entries(profile);
        let is_there = resolve(&self.sources.host.home, &entry).exists();
        if matches!(kind, ProfileKind::Url) && !is_there {
            let mark = Mark::start(&self.sources.state, Item::Profile(profile)).await?;
            let downloaded = self.updates.update_file(mark).await;
            downloaded.map_err(|error| {
                let why = of_download(error.clone());
                saying(error, why)
            })?;
        }
        let read = self.sources.state.run(move |state| {
            let settings = state.settings();
            Ok(Setup::read(&state.database.conn, settings, Some(profile))?)
        });
        previews::check(&self.sources, read.await?, None).await
    }

    /// Why a profile that was added is of no use as it is.
    async fn useless(&self, profile: i64, kind: ProfileKind) -> Option<String> {
        if let Err(error) = self.check_stored(profile, kind).await {
            return Some(format!("It cannot be used as it is: {}", error.message));
        }
        let outbounds = previews::dialers(&*self.sources, profile).await.ok()?;
        let why = "It has neither proxies nor groups, so it may be no config at all.";
        outbounds.is_empty().then(|| why.to_owned())
    }

    async fn refresh_named(self: Arc<Self>, asker: Asker, of: Named) -> Answer<Refresh> {
        let view = asker.sees(&self)?;
        let permit = asker.permit(Needs::Nothing);
        let read = self.sources.state.run(move |state| {
            permit.check(state)?;
            Ok(listed(state)?)
        });
        let all = view.row(read.await?);
        let is_subscription = |profile: &&Listed| matches!(profile.kind, ProfileKind::Url);
        let chosen: Vec<&Listed> = match &of.name {
            None => all.iter().filter(is_subscription).collect(),
            Some(name) => vec![one(&all, name)?],
        };
        if let Some(file) = chosen.iter().find(|profile| !is_subscription(profile)) {
            let what = match file.kind {
                ProfileKind::Custom => "a custom profile",
                _ => "a file",
            };
            let why = format!("\"{}\" is {what}, not a subscription", file.name);
            return Err(ApiError::rejected_because(NOT_A_SUBSCRIPTION, why));
        }
        let mut refresh = Refresh::default();
        if chosen.is_empty() {
            refresh.note = Some(NONE_TO_UPDATE);
            return Ok(refresh);
        }
        let updated = |profile: &Listed| Updated::Item(Item::Profile(profile.id));
        let each = chosen.iter().map(|profile| updated(profile)).collect();
        match within(&self, asker, each).await? {
            Reply::Started(accepted) => {
                let (begun, left): (Vec<_>, Vec<_>) = chosen
                    .into_iter()
                    .partition(|profile| accepted.contains(&updated(profile)));
                let names = |all: Vec<&Listed>| -> Vec<String> {
                    all.into_iter().map(|one| one.name.clone()).collect()
                };
                refresh.started = Some(names(begun));
                refresh.already_updating = names(left);
                refresh.note = Some(ASK_LATER);
            }
            Reply::Finished(ended) => {
                for (one, ended) in ended {
                    let Some(profile) = chosen.iter().find(|profile| updated(profile) == one)
                    else {
                        continue;
                    };
                    match ended {
                        Ended::Well => refresh.refreshed.updated.push((*profile).into()),
                        Ended::Failed(message) => refresh.refreshed.failed.push(NotRefreshed {
                            id: profile.id,
                            name: profile.name.clone(),
                            message,
                        }),
                        Ended::Superseded => {}
                        Ended::Already => refresh.already_updating.push(profile.name.clone()),
                    }
                }
            }
        }
        Ok(refresh)
    }
}

pub(super) async fn switch_to(engine: &Arc<Engine>, asker: Asker, of: Name) -> Answer<Profile> {
    engine.clone().use_named(asker, of).await
}

pub(super) async fn refresh(engine: &Arc<Engine>, asker: Asker, of: Named) -> Answer<Json> {
    engine.clone().refresh_named(asker, of).await?.told()
}

/// Whole: what of it an assistant is shown is up to who hands it out.
pub(super) async fn content(engine: &Arc<Engine>, asker: Asker, of: Named) -> Answer<Content> {
    engine.stored_profile(of.name, asker.sees(engine)?).await
}

pub(super) async fn add(engine: &Arc<Engine>, asker: Asker, given: AddProfile) -> Answer<Json> {
    let permit = asker.permit(Needs::Trust);
    let label = given.name.as_deref();
    let (new, kind, why_not) = match (given.url, given.content) {
        (Some(url), None) => {
            let url = link(&url)?.to_owned();
            let row = fresh("url", &url, label);
            let new = row["id"].as_i64().unwrap_or_default();
            if let Some(label) = label.map(str::to_owned) {
                let state = &engine.sources.state;
                let known =
                    state.run(move |state| Ok(is_free(&state.database.conn, &label, "", new)?));
                known.await?;
            }
            let may_be = permit.still();
            let still: Still = Arc::new(move |state, label| {
                may_be(state, label)?;
                Ok(is_free(&state.database.conn, label, &url, new)?)
            });
            let left = engine.subscribe(row, still).await.map_err(|error| {
                let why = of_download(error.clone());
                saying(error, why)
            })?;
            let why_not = left.err().map(|error| error.message);
            (new, ProfileKind::Url, why_not)
        }
        (None, Some(content)) => {
            let row = fresh("file", "", label);
            let new = row["id"].as_i64().unwrap_or_default();
            // Links of nodes are made the config they stand for.
            let made = config_of(content.clone().into_bytes(), "").await?;
            let home = &engine.sources.host.home;
            let staged = Staged::new(home)?;
            write_staged(home, &staged.entry, &made.unwrap_or(content))?;
            let create = json!({"row": row, "file": staged.entry});
            let change = Write {
                permit,
                over: Over::Adds(Of::Whole(new)),
                basis: None,
                guard: guard(given.name.unwrap_or_default(), new),
                commands: vec![("profiles.create", create)],
            };
            write(engine, change).await?;
            (new, ProfileKind::File, None)
        }
        _ => return Err(ApiError::invalid_params("give either url or content")),
    };
    let why_not = match why_not {
        None => engine.useless(new, kind).await,
        why_not => why_not,
    };
    told_new(engine, new, why_not).await
}

pub(super) async fn create(
    engine: &Arc<Engine>,
    asker: Asker,
    given: CreateProfile,
) -> Answer<Json> {
    let label = not_blank("name", &given.name)?;
    let mut row = fresh("custom", "", Some(label));
    row.insert("auto_update".into(), 0.into());
    row.insert("last_update_date".into(), (now() / 1000).into());
    let new = row["id"].as_i64().unwrap_or_default();
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Adds(Of::Whole(new)),
        basis: None,
        guard: guard(label.to_owned(), new),
        commands: vec![("profiles.create", json!({ "row": row }))],
    };
    write(engine, change).await?;
    told_new(engine, new, None).await
}

async fn told_new(engine: &Engine, new: i64, why_not: Option<String>) -> Answer<Json> {
    let read = engine.sources.state.run(move |state| {
        let name = called(state, new)?;
        let is_current = state.settings().current_profile() == Some(new);
        Ok((name, is_current, Of::Whole(new).version(state)?))
    });
    let (name, is_current, version) = read.await?;
    let mut added = json!({
        "saved": true, "id": new.to_string(), "name": name, "current": is_current,
        "version": version,
    });
    if let Some(why) = why_not {
        added["why_not"] = why.into();
    }
    Ok(added)
}

pub(super) fn link(given: &str) -> Answer<&str> {
    let url = not_blank("url", given)?;
    web(Url::parse(url)).map(|_| url).map_err(|_| {
        let why = format!("\"{url}\" is not a link, which starts with http:// or https://");
        ApiError::invalid_field("url", why)
    })
}

/// Refuses a name that another profile has, where the app gives the new one a number.
fn is_free(conn: &Connection, label: &str, url: &str, own: i64) -> Result<()> {
    let name = unique(&shown(own, label, url), "", &HashSet::new());
    let all = rows(queries::all(&PROFILES)(conn, Empty {})?);
    let mut others = all.iter().filter(|row| id(row) != own);
    if others.any(|row| shown(id(row), text(row, "label"), text(row, "url")) == name) {
        let why = format!("There is already a profile called \"{name}\"");
        return Err(name_taken(why).into());
    }
    Ok(())
}

fn guard(label: String, own: i64) -> Guard {
    Box::new(move |state| is_free(&state.database.conn, &label, "", own))
}

/// None once it is gone.
fn called(state: &State, profile: i64) -> Result<Option<String>> {
    let row = row(&state.database.conn, &PROFILES, profile)?;
    Ok(row.map(|row| shown(id(&row), text(&row, "label"), text(&row, "url"))))
}

pub(super) async fn rename(
    engine: &Arc<Engine>,
    asker: Asker,
    given: RenameProfile,
) -> Answer<Changed> {
    let label = not_blank("new_name", &given.new_name)?;
    let (id, _) = engine.profile_named(Some(&given.name), View::Whole).await?;
    let read = engine.sources.state.run(move |state| {
        let settings = state.settings();
        let current = settings.current_profile();
        let current = Setup::read(&state.database.conn, settings, current)?;
        Ok((whole(state, id)?, current.takes_nodes_of(id)))
    });
    let (now, is_provider) = read.await?;
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Stored {
            of: Of::Whole(id),
            expected: expected(asker, given.version, now)?,
        },
        basis: None,
        guard: guard(label.to_owned(), id),
        commands: vec![(
            "profiles.update",
            json!({"id": id, "set": {"label": label}}),
        )],
    };
    let saved = write(engine, change).await?;
    let why_not = not_current(engine, id)?.filter(|_| !is_provider);
    let changed = applied(engine, saved, why_not, false).await;
    let name = engine
        .sources
        .state
        .run(move |state| Ok(called(state, id)?));
    Ok(changed.with("name", name.await?))
}

pub(super) async fn delete(
    engine: &Arc<Engine>,
    asker: Asker,
    given: DeleteProfile,
) -> Answer<Changed> {
    let (id, name) = engine.profile_named(Some(&given.name), View::Whole).await?;
    let read = engine.sources.state.run(move |state| whole(state, id));
    let now = read.await?;
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Stored {
            of: Of::Whole(id),
            expected: expected(asker, given.version, now)?,
        },
        basis: None,
        guard: Box::new(move |state| {
            let conn = &state.database.conn;
            // Only what has a text of its own gives others its nodes.
            let gives = row(conn, &PROFILES, id)?.is_some_and(|row| row["type"] != "custom");
            match called(state, id)?.filter(|_| gives) {
                Some(name) => unused(conn, &provider_users(conn, Called::of(name))?),
                None => Ok(()),
            }
        }),
        commands: vec![("profiles.delete", json!({"id": id}))],
    };
    // The next one takes its place where it is the current one.
    let why_not = not_current(engine, id)?;
    let saved = write(engine, change).await?;
    let changed = applied(engine, saved, why_not, false).await;
    let current = engine.profiles(View::Whole).await?.into_iter();
    let mut current = current.filter(|profile| profile.current);
    let current = current.next().map(|profile| profile.name);
    Ok(changed.with("was", name).with("current", current))
}

fn whole(state: &State, profile: i64) -> Answer<String> {
    let version = Of::Whole(profile).version(state)?;
    version.ok_or_else(|| ApiError::not_found("profile", profile.to_string()))
}

pub(super) async fn edit(
    engine: &Arc<Engine>,
    asker: Asker,
    given: EditProfile,
) -> Answer<Changed> {
    let named = engine.profile_named(given.name.as_deref(), View::Whole);
    let (id, name) = named.await?;
    let [entry, _] = profile_entries(id);
    let home = engine.sources.host.home.clone();
    let path = resolve(&home, &entry);
    let read = engine.sources.state.run(move |state| {
        let (conn, settings) = (&state.database.conn, state.settings());
        let current = Setup::read(conn, settings.clone(), settings.current_profile())?;
        let own = Setup::read(conn, settings, Some(id))?;
        let row = row(conn, &PROFILES, id)?.ok_or_else(|| no("The profile is gone"))?;
        let stored = read_text(&path)?.unwrap_or_default();
        let basis = basis(state, Some(id), None)?;
        Ok((row, stored, basis, own, current.takes_nodes_of(id)))
    });
    let (row, stored, basis, setup, is_provider) = read.await?;
    if row["type"] == "custom" {
        return Err(no(format!(
            "\"{name}\" is a custom profile, which has no text to edit. Change its rules and its \
             groups one by one."
        )));
    }
    let expected = expected(asker, given.version, profile_version(id, &stored))?;
    let edited = match &given.old_text {
        None => given.content,
        Some(old) if old.is_empty() => return Err(no("The text to replace is empty")),
        Some(old) => match stored.matches(old.as_str()).count() {
            0 => return Err(no("The text to replace is not in the profile")),
            1 => stored.replacen(old.as_str(), &given.content, 1),
            count => {
                return Err(no(format!(
                    "The text to replace is in the profile {count} times. Give more of what is \
                     around it."
                )))
            }
        },
    };
    let staged = Staged::new(&home)?;
    write_staged(&home, &staged.entry, &edited)?;
    previews::check(&engine.sources, setup, Some(&staged.entry)).await?;
    let is_subscription = row["type"] == "url";
    let stops = is_subscription && given.stop_auto_update;
    let set = match stops {
        true => json!({"auto_update": 0}),
        false => json!({}),
    };
    let update = json!({"id": id, "set": set, "file": staged.entry});
    let change = Write {
        permit: asker.permit(Needs::Trust),
        over: Over::Stored {
            of: Of::Text(id),
            expected,
        },
        basis: Some(basis),
        guard: Box::new(|_| Ok(())),
        commands: vec![("profiles.update", update)],
    };
    let saved = write(engine, change).await?;
    let why_not = not_current(engine, id)?.filter(|_| !is_provider);
    let changed = applied(engine, saved, why_not, is_provider).await;
    let changed = changed.with("profile", name);
    if !is_subscription {
        return Ok(changed);
    }
    let when = match !stops && row["auto_update"] == 1 {
        true => "It updates by itself, and each update",
        false => "It no longer updates by itself, but an update by hand",
    };
    let lost = "replaces this text, the edit with it. Added rules stay.";
    Ok(changed.with("subscription", format!("{when} {lost}")))
}

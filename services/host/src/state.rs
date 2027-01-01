use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::future::Future;
use std::mem;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Instant;

use concord_common::sync::lock;
use concord_proto::ApiError;
use rusqlite::{Connection, TransactionBehavior};
use serde::Serialize;
use serde_json::{Map, Value as Json};
use tokio::sync::watch;

use crate::backup::CONFIG;
use crate::database::{finish_erase, FILE};
use crate::files::Changes;
use crate::remembered::REMEMBERED;
use crate::restore::{self, Restore, Source};
use crate::rows;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::settings::effects::Effects;
use crate::settings::held::{self, Held};
use crate::settings::pending::{self, Pending};
use crate::settings::store::{Log, SettingsStore};
use crate::settings::Settings;
use crate::topics::Topics;
use crate::updates::downloads::{Downloads, UPDATE_FAILURES, UPDATING};
use crate::worker::{Owned, Worker};
use crate::{collected, remembered, Database, Error, Home, Result};

/// Everything a command may change. What it commits is shown after, so a
/// failed one leaves both as they were.
pub(crate) struct State {
    pub(crate) database: Database,
    pub(crate) downloads: Downloads,
    topics: Arc<Topics>,
    written: Arc<Mutex<Written>>,
    unshown_profiles: Option<String>,
    writes: BTreeMap<String, u64>,
    settings: Option<Held>,
    pending: bool,
    shown: Shown,
}

/// The settings and the credential for those who cannot wait for the state's
/// thread.
pub(crate) type Shown = Arc<watch::Sender<Option<(Settings, String)>>>;

#[derive(Default)]
struct Written {
    pending: BTreeSet<String>,
    committed: BTreeSet<String>,
}

impl State {
    pub fn open(home: &Home, topics: Arc<Topics>) -> Result<Self> {
        let mut database = Database::open(home)?;
        let written = Arc::default();
        note_writes(&mut database.conn, &written)?;
        lock(&written).committed.insert(remembered::TABLE.into());
        let mut state = State {
            unshown_profiles: Some(profiles(&database.conn)?),
            database,
            downloads: Downloads::default(),
            topics,
            written,
            writes: BTreeMap::new(),
            settings: None,
            pending: false,
            shown: Shown::default(),
        };
        state.show();
        Ok(state)
    }

    /// Reads `store` before it opens the database, so that a damaged one leaves
    /// both as they are.
    pub fn open_with(
        home: &Home,
        topics: Arc<Topics>,
        store: SettingsStore,
        log: Log,
        shown: Shown,
    ) -> Result<Self> {
        finish_erase(home, &store.own, &log)?;
        let mut opened = held::open(store, log)?;
        let mut state = State::open(home, topics)?;
        if let Some(pending) = Pending::read(&state.database.conn)? {
            opened.resume(&pending);
            state.pending = true;
        }
        let (mut settings, rows) = opened.upgrade(&state.database.conn, home)?;
        if let Some(rows) = rows {
            let former = Restore {
                from: held::STAGING.into(),
                source: Source::Rows(rows),
                settings: Some(settings.pending(&settings.settings)),
            };
            let restored = restore::run(&mut state, former);
            let _ = fs::remove_dir_all(home.files.join(held::STAGING));
            restored?;
            state.pending = true;
        }
        settings.saver.save();
        state.settings = Some(settings);
        state.settle_pending();
        state.shown = shown;
        state.show();
        Ok(state)
    }

    fn show_settings(&self) {
        let held = self.settings.as_ref();
        let shown = held.map(|held| (held.settings.clone(), held.credential.clone()));
        self.shown.send_replace(shown);
    }

    /// Rows and files change together or not at all.
    pub fn write<R>(
        &mut self,
        change: impl FnOnce(&Connection, &mut Changes) -> Result<R>,
    ) -> Result<R> {
        let mut files = Changes::new(&self.database.home.files);
        match self.commit(|tx| change(tx, &mut files)) {
            Ok(result) => {
                self.downloads.end_replaced(&files);
                files.settle();
                Ok(result)
            }
            Err(cause) => Err(files.put_back(cause)),
        }
    }

    /// What `change` reads of the rows as it leaves them, none of which is kept.
    pub fn tried<R>(&mut self, change: impl FnOnce(&Connection) -> Result<R>) -> Result<R> {
        let conn = &mut self.database.conn;
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let read = change(&tx);
        tx.rollback()?;
        read
    }

    fn commit<R>(&mut self, change: impl FnOnce(&Connection) -> Result<R>) -> Result<R> {
        let conn = &mut self.database.conn;
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let result = change(&tx)?;
        // Read before the commit, so that nothing can fail after it.
        let changed = lock(&self.written).pending.contains(PROFILES.name);
        let profiles = changed.then(|| profiles(&tx)).transpose()?;
        tx.commit()?;
        self.unshown_profiles = profiles.or(self.unshown_profiles.take());
        Ok(result)
    }

    pub fn run(
        &mut self,
        command: impl FnOnce(&mut Self) -> std::result::Result<Vec<u8>, ApiError>,
    ) -> std::result::Result<Vec<u8>, ApiError> {
        let result = command(self);
        let rev = self.show();
        Ok(answer(rev, &result?))
    }

    fn show(&mut self) -> u64 {
        let mut tables = mem::take(&mut *lock(&self.written)).committed;
        tables.remove(PROFILES.name);
        tables.remove(collected::TABLE);
        let remembered = tables.remove(remembered::TABLE).then(|| {
            remembered::all(&self.database.conn).unwrap_or_else(|error| {
                self.log(&format!("what was found before is not read: {error}"));
                BTreeMap::new()
            })
        });
        for table in tables {
            *self.writes.entry(table).or_default() += 1;
        }
        let mut changes = BTreeMap::from([
            ("tables", text(&self.writes)),
            UPDATING.showing(&self.downloads.keys()),
            UPDATE_FAILURES.showing(&self.downloads.failures()),
        ]);
        changes.extend(
            self.unshown_profiles
                .take()
                .map(|rows| (PROFILES.name, rows)),
        );
        changes.extend(remembered.map(|found| REMEMBERED.showing(&found)));
        if let Some(held) = &self.settings {
            self.show_settings();
            changes.extend(held.topics());
        }
        self.topics.publish(changes)
    }
}

impl Worker<State> {
    pub fn change<R: Send + 'static>(
        &self,
        change: impl FnOnce(&mut State) -> Result<R> + Send + 'static,
    ) -> impl Future<Output = std::result::Result<R, ApiError>> + Send + 'static {
        self.run(|state| {
            let result = change(state);
            state.show();
            Ok(result?)
        })
    }
}

impl State {
    fn held(&mut self) -> std::result::Result<&mut Held, ApiError> {
        let none = || ApiError::unavailable("settings", "the host was given none");
        self.settings.as_mut().ok_or_else(none)
    }

    /// Answers what the change asks for and does none of it.
    pub fn edit(&mut self, edits: Edits) -> std::result::Result<Effects, ApiError> {
        let (settings, effects) = self.held()?.edit(&edits)?;
        self.replace(settings)?;
        self.show();
        Ok(effects)
    }

    /// Fails unless every change so far is saved.
    pub fn flush(&mut self) -> Result<()> {
        let saved = self.held()?.saver.flush();
        self.settle_pending();
        saved
    }

    /// Takes the settings of a backup over with what `change` does. Answers
    /// the port it had if nothing can listen on that.
    pub fn restore(
        &mut self,
        config: Map<String, Json>,
        change: impl FnOnce(&Connection, &mut Changes) -> Result<()>,
    ) -> Result<Option<Json>> {
        self.flush()?;
        let held = self.held()?;
        let (settings, port_reset) = held.restored(config);
        let pending = held.pending(&settings);
        self.write(|tx, files| {
            change(tx, files)?;
            pending.put(tx)
        })?;
        self.pending = true;
        let held = self.held()?;
        held.replace(settings);
        held.saver.save();
        self.settle_pending();
        Ok(port_reset)
    }

    /// Writes a copy of the rows and the settings into the directory `copy`.
    /// Answers the files that belong to them.
    pub fn back_up(&mut self, copy: &Path) -> Result<Vec<String>> {
        if self.pending {
            return Err(ApiError::unavailable("settings", "a restore is not saved yet").into());
        }
        let entries = self.database.back_up(&copy.join(FILE))?;
        let path = copy.join(CONFIG);
        let text = self.held()?.backed_up().to_string();
        fs::write(&path, text).map_err(Error::io(&path))?;
        Ok(entries)
    }

    pub fn log(&self, line: &str) {
        if let Some(held) = &self.settings {
            held.saver.log(line);
        }
    }

    fn settle_pending(&mut self) {
        let Some(held) = self.settings.as_ref().filter(|_| self.pending) else {
            return;
        };
        if held.saver.is_saved() {
            match pending::forget(&self.database.conn) {
                Ok(()) => self.pending = false,
                Err(error) => held
                    .saver
                    .log(&format!("saved settings stay pending: {error}")),
            }
        }
    }

    pub fn settings(&self) -> Settings {
        let held = self.settings.as_ref();
        held.expect("opened with its settings").settings.clone()
    }

    pub fn write_with<R>(
        &mut self,
        edits: Edits,
        change: impl FnOnce(&Connection, &mut Changes) -> Result<R>,
    ) -> Result<(R, Effects)> {
        let (settings, effects) = self.held()?.edit(&edits)?;
        let result = self.write(change)?;
        self.replace(settings)?;
        self.show();
        Ok((result, effects))
    }

    fn replace(&mut self, settings: Settings) -> std::result::Result<(), ApiError> {
        let held = self.held()?;
        let links = |settings: &Settings| settings.patch()["geox-url"].clone();
        let (former, now) = (links(&held.settings), links(&settings));
        held.replace(settings);
        self.downloads.forget_moved(&former, &now);
        Ok(())
    }
}

impl Owned for State {
    fn due(&self) -> Option<Instant> {
        self.settings.as_ref()?.saver.due()
    }

    fn wake(&mut self) {
        if let Some(held) = &mut self.settings {
            held.saver.save();
        }
        self.settle_pending();
        self.show();
    }
}

impl Drop for State {
    fn drop(&mut self) {
        if let Some(held) = &mut self.settings {
            held.saver.save();
        }
        self.settle_pending();
        self.shown.send_replace(None);
    }
}

pub(crate) fn answer(rev: u64, result: &[u8]) -> Vec<u8> {
    let head = format!("{{\"rev\":{rev},\"result\":");
    [head.as_bytes(), result, b"}"].concat()
}

fn profiles(conn: &Connection) -> Result<String> {
    let clause = "ORDER BY \"order\" NULLS LAST, id";
    Ok(text(&rows::read(conn, &PROFILES, clause, [])?))
}

fn text(value: &impl Serialize) -> String {
    serde_json::to_string(value).expect("a topic has text keys")
}

/// Also sees the rows a foreign key deletes, but not a `DELETE` without a
/// `WHERE`, which SQLite may do without visiting them.
fn note_writes(conn: &mut Connection, written: &Arc<Mutex<Written>>) -> Result<()> {
    let pending = written.clone();
    conn.update_hook(Some(move |_, _: &str, table: &str, _| {
        lock(&pending).pending.insert(table.to_owned());
    }))?;
    let committed = written.clone();
    conn.commit_hook(Some(move || {
        let mut written = lock(&committed);
        let pending = mem::take(&mut written.pending);
        written.committed.extend(pending);
        false
    }))?;
    Ok(())
}

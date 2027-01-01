use std::fs::{self, File};
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::time::Duration;

use concord_proto::ApiError;
use rusqlite::{Connection, OpenFlags};

use crate::schema::{self, Table};
use crate::settings::store::Own;
use crate::snapshot::Snapshot;
use crate::upgrade;
use crate::{files, icon_cache, remembered};
use crate::{Error, Home, Result};

pub(crate) const FILE: &str = "database.sqlite";
pub(crate) const ERASING: &str = "erasing";
/// What is unavailable when the settings of an erase that was cut short stay.
const UNERASED: &str = "erase";
const BUSY: Duration = Duration::from_secs(5);

fn database_of(home: &Home) -> [PathBuf; 3] {
    [FILE, "database.sqlite-wal", "database.sqlite-shm"].map(|name| home.data.join(name))
}

/// No other copy of SQLite in the process, such as the app's own, may open the
/// file: closing it there drops the locks held here.
pub struct Database {
    pub(crate) conn: Connection,
    pub(crate) home: Home,
}

impl Database {
    pub fn open(home: &Home) -> Result<Self> {
        let mut conn = Connection::open(home.data.join(FILE))?;
        conn.busy_timeout(BUSY)?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        upgrade::run(&mut conn)?;
        Ok(Database {
            conn,
            home: home.clone(),
        })
    }

    /// Answers the files a backup carries, by their path below the data directory.
    pub fn back_up(&self, path: &Path) -> Result<Vec<String>> {
        let target = path
            .to_str()
            .ok_or_else(|| Error::io(path)(io::ErrorKind::InvalidFilename.into()))?;
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(Error::io(parent))?;
        }
        self.conn.execute("VACUUM INTO ?", [target])?;
        remembered::forget(&Connection::open(target)?)?;
        let naming = |table: &Table| {
            [
                schema::PROFILES.name,
                schema::SCRIPTS.name,
                schema::CLASH_PROVIDERS.name,
                schema::MITM_MODULES.name,
            ]
            .contains(&table.name)
        };
        let (snapshot, _) = Snapshot::read(&self.conn, naming)?;
        Ok(files::carried(&snapshot).into_iter().collect())
    }

    pub fn sweep(&self) -> Result<()> {
        for path in files::unnamed(&self.conn, &self.home.files)? {
            files::remove(&path)?;
        }
        Ok(())
    }
}

/// Reads what is committed, beside a running write.
pub(crate) fn read_only(home: &Home) -> Result<Connection> {
    let existing = OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn = Connection::open_with_flags(home.data.join(FILE), existing)?;
    conn.busy_timeout(BUSY)?;
    conn.pragma_update(None, "query_only", true)?;
    Ok(conn)
}

/// All else is erased, as a profile may name any directory for a node's state.
pub(crate) const KEPT: [&str; 12] = [
    "asn.mmdb",
    "country.mmdb",
    "geoip.dat",
    "geoip.db",
    "geoip.metadb",
    "geosite.dat",
    "flclash.lock",
    "host.json",
    "shared_preferences.json",
    "usage.sqlite",
    "usage.sqlite-shm",
    "usage.sqlite-wal",
];

/// Works on a database that could not be opened, but not on an open one.
pub(crate) fn erase(home: &Home, settings: &Own, log: impl Fn(&str)) -> Result<()> {
    let mark = home.data.join(ERASING);
    files::mark(&mark)?;
    let [database, ..] = database_of(home);
    if let Err(error) = files::remove(&database) {
        let _ = files::remove(&mark);
        return Err(error);
    }
    let left = erase_files(home, &log)?;
    settings.clear()?;
    if let Some(error) = left.into_iter().next() {
        return Err(error);
    }
    files::remove(&mark)
}

pub(crate) fn finish_erase(home: &Home, settings: &Own, log: impl Fn(&str)) -> Result<()> {
    let there = |path: &Path| path.try_exists().map_err(Error::io(path));
    let mark = home.data.join(ERASING);
    if !there(&mark)? {
        return Ok(());
    }
    let [database, ..] = database_of(home);
    if !there(&database)? {
        for error in erase_files(home, &log)? {
            log(&format!("not erased: {error}"));
        }
        let cleared = settings.clear();
        cleared.map_err(|error| ApiError::unavailable(UNERASED, error.to_string()))?;
    }
    files::remove(&mark)
}

/// Answers why some are left.
fn erase_files(home: &Home, log: &impl Fn(&str)) -> Result<Vec<Error>> {
    // The log of one that is gone must not stay beside the next database.
    for path in database_of(home) {
        files::remove(&path)?;
    }
    // On Windows an icon being read stays, and others with it. None tells a URL,
    // and those that nothing uses go in time.
    if let Err(error) = files::remove(&icon_cache::directory(home)) {
        log(&format!("some icons are left: {error}"));
    }
    let usage = KEPT.iter().filter(|name| name.starts_with("usage."));
    let mut paths: Vec<_> = usage.map(|name| home.data.join(name)).collect();
    match fs::read_dir(&home.files) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => {}
        entries => {
            for entry in entries.map_err(Error::io(&home.files))? {
                let entry = entry.map_err(Error::io(&home.files))?;
                let name = entry.file_name().to_string_lossy().to_lowercase();
                if !KEPT.contains(&name.as_str()) && name != ERASING {
                    paths.push(entry.path());
                }
            }
        }
    }
    let left = paths.iter().filter_map(|path| files::remove(path).err());
    Ok(left.collect())
}

pub(crate) fn read_backup(staging: &Path, icon_sets: bool) -> Result<Snapshot> {
    let path = &staging.join(FILE);
    let version = header_version(path)?;
    if version < 1 {
        return Err(Error::InvalidBackup);
    }
    if version > schema::VERSION {
        return Err(Error::NewerBackup);
    }
    let mut conn = Connection::open(path)?;
    // The upgrade may add an empty table the backup never had.
    let icon_sets = icon_sets && !upgrade::columns_of(&conn, "icon_sets")?.is_empty();
    upgrade::run(&mut conn)?;
    let read = Snapshot::read(&conn, |table| {
        icon_sets || table.name != schema::ICON_SETS.name
    });
    let whole = read.and_then(|(snapshot, left_out)| left_out.map_or(Ok(snapshot), Err));
    whole.map_err(|error| match error {
        Error::Unreadable { .. } => {
            ApiError::rejected_because("unreadable_backup", error.to_string()).into()
        }
        error => error,
    })
}

/// SQLite keeps `user_version` as a big-endian integer at byte 60.
fn header_version(path: &Path) -> Result<i32> {
    let mut header = [0; 64];
    let mut file = File::open(path).map_err(Error::io(path))?;
    file.read_exact(&mut header)
        .map_err(|_| Error::InvalidBackup)?;
    let version = header[60..].try_into().expect("the last four bytes");
    Ok(i32::from_be_bytes(version))
}

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::ops::Deref;
use std::path::{Component, Path, PathBuf};
use std::thread;
use std::time::{Duration, SystemTime};

use concord_config::mitm::module::ModuleLimit;
use concord_config::Platform;
use concord_proto::ApiError;
use md5::{Digest, Md5};
use rusqlite::types::Value;
use rusqlite::Connection;
use serde_json::Value as Json;

use crate::schema::{self, Table};
use crate::snapshot::{position, Row, Snapshot};
use crate::{Error, Result};

const RULE_SETS: &str = "providers/rules";
const MODULES: &str = "mitm/modules";
/// Of the providers in a config, for each profile.
pub(crate) const PROVIDERS: &str = "profiles/providers";
/// What the Core runs, nodes' passwords included. A backup leaves it out.
pub(crate) const FINAL_CONFIG: &str = "profiles/final.yaml";

/// The files a backup carries for `snapshot`, by their path below the data
/// directory. What the Core or a module downloads comes back by itself.
pub(crate) fn carried(snapshot: &Snapshot) -> BTreeSet<String> {
    let mut entries = BTreeSet::new();
    for id in ids(snapshot, &schema::PROFILES) {
        let [config, _] = profile_entries(id);
        entries.insert(config);
    }
    for id in ids(snapshot, &schema::SCRIPTS) {
        entries.insert(script_entry(id));
    }
    for row in rows(snapshot, &schema::CLASH_PROVIDERS) {
        let (id, url) = (
            id(&schema::CLASH_PROVIDERS, row),
            text(&schema::CLASH_PROVIDERS, row, "url").unwrap_or_default(),
        );
        if url.is_empty() {
            entries.insert(rule_set_entry(id, url));
        }
    }
    let table = &schema::MITM_MODULES;
    for row in rows(snapshot, table) {
        let url = text(table, row, "url");
        if url.is_none() {
            entries.insert(module_entry(id(table, row)));
        }
        let resources = text(table, row, "resources").unwrap_or_default();
        let names = attachments(url, resources).into_iter();
        entries.extend(names.map(|name| resource_entry(&name)));
    }
    entries
}

/// The files given to a module by hand, which only one without a source keeps.
pub(crate) fn attachments(url: Option<&str>, resources: &str) -> BTreeSet<String> {
    let resources = match (url, serde_json::from_str(resources)) {
        (None, Ok(Json::Object(resources))) => resources,
        _ => return BTreeSet::new(),
    };
    let given = resources.into_iter().filter(|(key, _)| is_attachment(key));
    let names = given.filter_map(|(_, name)| name.as_str().map(str::to_owned));
    names.filter(|name| is_plain_name(name)).collect()
}

fn rows<'a>(snapshot: &'a Snapshot, table: &Table) -> &'a [Row] {
    snapshot.of(table).unwrap_or_default()
}

fn ids(snapshot: &Snapshot, table: &Table) -> Vec<i64> {
    rows(snapshot, table)
        .iter()
        .map(|row| id(table, row))
        .collect()
}

fn id(table: &Table, row: &Row) -> i64 {
    match row[position(table, "id")] {
        Value::Integer(id) => id,
        _ => unreachable!("an id is NOT NULL and an integer"),
    }
}

fn text<'a>(table: &Table, row: &'a Row, column: &str) -> Option<&'a str> {
    match &row[position(table, column)] {
        Value::Text(text) => Some(text),
        _ => None,
    }
}

pub(crate) fn profile_entries(id: i64) -> [String; 2] {
    ["profiles", "profiles/sources"].map(|directory| format!("{directory}/{id}.yaml"))
}

pub(crate) fn script_entry(id: i64) -> String {
    format!("scripts/{id}.js")
}

pub(crate) fn resource_entry(name: &str) -> String {
    format!("mitm/resources/{name}")
}

pub(crate) fn rule_set_entry(id: i64, url: &str) -> String {
    format!("{RULE_SETS}/{}", rule_set_name(id, url))
}

pub(crate) fn module_entry(id: i64) -> String {
    format!("{MODULES}/{id}.txt")
}

pub(crate) fn rule_set_name(id: i64, url: &str) -> String {
    hex(&Md5::digest(format!("{id}@{url}")))
}

pub(crate) type Stamp = Option<(SystemTime, u64)>;

pub(crate) fn stamp(path: &Path) -> Stamp {
    let file = path.metadata().ok()?;
    Some((file.modified().ok()?, file.len()))
}

pub(crate) fn hex(digest: &[u8]) -> String {
    digest.iter().map(|byte| format!("{byte:02x}")).collect()
}

pub(crate) fn is_attachment(key: &str) -> bool {
    let lower = key.to_ascii_lowercase();
    !["http://", "https://"]
        .iter()
        .any(|scheme| lower.starts_with(scheme))
        && !key.starts_with("inline:")
}

/// One that climbed out of the resources directory could carry the CA key.
pub(crate) fn is_plain_name(name: &str) -> bool {
    let mut parts = Path::new(name).components();
    matches!(parts.next(), Some(Component::Normal(part)) if part == name) && parts.next().is_none()
}

pub(crate) fn resolve(root: &Path, entry: &str) -> PathBuf {
    entry
        .split('/')
        .fold(root.to_path_buf(), |path, part| path.join(part))
}

/// None without the file. Dart leaves out a byte order mark.
pub(crate) fn read_text(path: &Path) -> Result<Option<String>> {
    match fs::read_to_string(path) {
        Ok(text) => {
            let unmarked = text.strip_prefix('\u{feff}').map(str::to_owned);
            Ok(Some(unmarked.unwrap_or(text)))
        }
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(Error::io(path)(error)),
    }
}

pub(crate) fn module_limit() -> ModuleLimit {
    ModuleLimit::of(Platform::TARGET)
}

pub(crate) fn read_module_text(home: &Path, id: i64) -> Result<Option<String>> {
    let path = resolve(home, &module_entry(id));
    let limit = module_limit().bytes();
    if fs::metadata(&path).is_ok_and(|file| file.len() > limit) {
        let size = limit >> 20;
        let source = io::Error::other(format!("larger than {size} MiB"));
        return Err(Error::io(&path)(source));
    }
    read_text(&path)
}

/// None also where it cannot be read.
pub(crate) fn text_of_module(home: &Path, id: i64) -> Option<String> {
    read_module_text(home, id).ok().flatten()
}

#[cfg(not(test))]
pub(crate) fn step() -> io::Result<()> {
    Ok(())
}
#[cfg(test)]
pub(crate) use crate::tests::step;

/// `target` is what it was or all of `source`, whenever this breaks off.
fn replace(target: &Path, source: Option<&Path>) -> Result<()> {
    let Some(source) = source else {
        return remove(target);
    };
    step().map_err(Error::io(target))?;
    if let Some(parent) = target.parent() {
        fs::create_dir_all(parent).map_err(Error::io(parent))?;
    }
    let copy = target.with_added_extension("tmp");
    let replaced = fs::copy(source, &copy)
        .and_then(|_| File::options().write(true).open(&copy)?.sync_all())
        .and_then(|()| step())
        .and_then(|()| rename(&copy, target));
    replaced.map_err(|error| {
        let _ = fs::remove_file(&copy);
        Error::io(target)(error)
    })
}

/// Windows refuses while another program, such as a scanner, has `to` open.
pub(crate) fn rename(from: &Path, to: &Path) -> io::Result<()> {
    let mut attempts = if cfg!(windows) { 10 } else { 1 };
    loop {
        attempts -= 1;
        match fs::rename(from, to) {
            Err(_) if attempts > 0 => thread::sleep(Duration::from_millis(50)),
            result => return result,
        }
    }
}

pub(crate) fn write_text(path: &Path, text: &str) -> Result<()> {
    if fs::read(path).is_ok_and(|held| held == text.as_bytes()) {
        return Ok(());
    }
    write(path, text.as_bytes(), &File::options())
}

/// Only the user may read it, also where a copy was left behind.
pub(crate) fn write_private(path: &Path, bytes: &[u8]) -> Result<()> {
    #[cfg_attr(not(unix), expect(unused_mut, reason = "only Unix sets a mode"))]
    let mut options = File::options();
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    write(path, bytes, &options)
}

/// Lets only the user enter a directory, whatever it was before.
#[cfg(any(test, queried))]
#[cfg_attr(not(unix), expect(unused_variables, reason = "only Unix has modes"))]
pub(crate) fn keep_private(directory: &Path) -> io::Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;

        fs::set_permissions(directory, fs::Permissions::from_mode(0o700))?;
        // A file system without modes may take one and keep its own.
        if fs::metadata(directory)?.permissions().mode() & 0o077 != 0 {
            return Err(io::ErrorKind::Unsupported.into());
        }
    }
    Ok(())
}

fn write(path: &Path, bytes: &[u8], options: &OpenOptions) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(Error::io(parent))?;
    }
    let copy = path.with_added_extension("tmp");
    let _ = fs::remove_file(&copy);
    let written = options.clone().write(true).create_new(true).open(&copy);
    let written = written.and_then(|mut file| {
        file.write_all(bytes)?;
        file.sync_all()
    });
    written.and_then(|()| rename(&copy, path)).map_err(|error| {
        let _ = fs::remove_file(&copy);
        Error::io(path)(error)
    })
}

pub(crate) const TEMP: &str = "temp";
/// Holds what a command replaced until it is done. What stays here could not be
/// put back, or belongs to a command the process did not outlive.
const REPLACED: &str = "temp/replaced";

pub(crate) fn staged(home: &Path, name: &str) -> Result<PathBuf> {
    let mut parts = name.split('/');
    if parts.next() == Some(TEMP) && parts.clone().count() > 0 && parts.all(is_plain_name) {
        return Ok(resolve(home, name));
    }
    let message = "not in the data directory's temp/";
    Err(ApiError::invalid_field("file", message).into())
}

pub(crate) fn read_staged(home: &Path, name: &str) -> Result<Vec<u8>> {
    let path = staged(home, name)?;
    fs::read(&path).map_err(Error::io(&path))
}

pub(crate) fn write_staged(home: &Path, name: &str, text: &str) -> Result<()> {
    let path = staged(home, name)?;
    fs::write(&path, text).map_err(Error::io(&path))
}

pub(crate) fn clear_temp(home: &Path) -> io::Result<()> {
    let kept = resolve(home, REPLACED);
    for entry in fs::read_dir(home.join(TEMP))? {
        let path = entry?.path();
        if path != kept {
            let _ = remove(&path);
        }
    }
    Ok(())
}

/// Files put in place before the rows that name them, and how to take them
/// back out when those rows fail.
pub(crate) struct Changes {
    home: PathBuf,
    originals: Vec<(PathBuf, Option<PathBuf>)>,
    dropped: Vec<PathBuf>,
}

impl Changes {
    pub fn new(home: &Path) -> Self {
        Changes {
            home: home.to_path_buf(),
            originals: vec![],
            dropped: vec![],
        }
    }

    pub fn place(&mut self, file: &str, entry: &str) -> Result<()> {
        let staged = staged(&self.home, file)?;
        self.change(entry, Some(&staged))
    }

    pub fn restore(&mut self, tx: &Connection, staging: &Path, snapshot: &Snapshot) -> Result<()> {
        let mut changes = BTreeMap::new();
        for entry in carried(snapshot) {
            let staged = resolve(staging, &entry);
            if staged.is_file() {
                changes.insert(entry, Some(staged));
            }
        }
        for entry in superseded_modules(tx, snapshot)? {
            changes.entry(entry).or_insert(None);
        }
        for (entry, staged) in changes {
            self.change(&entry, staged.as_deref())?;
        }
        Ok(())
    }

    fn change(&mut self, entry: &str, staged: Option<&Path>) -> Result<()> {
        let target = resolve(&self.home, entry);
        let replaced = target.exists();
        if replaced && !target.is_file() {
            return Err(Error::io(&target)(io::ErrorKind::IsADirectory.into()));
        }
        let original = replaced.then(|| self.free_original(entry));
        if let Some(original) = &original {
            replace(original, Some(&target))?;
        }
        self.originals.push((target.clone(), original));
        replace(&target, staged)
    }

    fn free_original(&self, entry: &str) -> PathBuf {
        let path = resolve(&resolve(&self.home, REPLACED), entry);
        let others = (1..).map(|n: u32| path.with_added_extension(n.to_string()));
        let mut paths = std::iter::once(path.clone()).chain(others);
        paths.find(|path| !path.exists()).expect("a free number")
    }

    pub fn has(&self, entry: &str) -> bool {
        resolve(&self.home, entry).exists()
    }

    pub fn changes(&self, entry: &str) -> bool {
        let path = resolve(&self.home, entry);
        let mut placed = self.originals.iter();
        placed.any(|(target, _)| *target == path) || self.dropped.contains(&path)
    }

    /// Deletes `entry` once the rows are committed.
    pub fn drop(&mut self, entry: &str) {
        self.dropped.push(resolve(&self.home, entry));
    }

    pub fn drop_rule_set(&mut self, name: &str) {
        let entry = format!("{RULE_SETS}/{name}");
        self.drop(&entry);
        self.drop(&format!("{entry}.mrs"));
    }

    /// What cannot be deleted here has no row, so a sweep finds it.
    pub fn settle(self) {
        for original in self.originals.iter().filter_map(|(_, path)| path.as_ref()) {
            remove_original(original);
        }
        for path in self.dropped {
            let _ = remove(&path);
        }
    }

    pub fn put_back(self, cause: Error) -> Error {
        let mut files = vec![];
        for (target, original) in self.originals.into_iter().rev() {
            if replace(&target, original.as_deref()).is_err() {
                files.push((target, original));
            } else if let Some(original) = original {
                remove_original(&original);
            }
        }
        if files.is_empty() {
            return cause;
        }
        Error::NotPutBack {
            cause: Box::new(cause),
            files,
        }
    }
}

fn remove_original(path: &Path) {
    let _ = remove(path);
    let _only_empty = path.parent().map(fs::remove_dir);
}

/// Leaves an empty file that outlasts a power cut.
pub(crate) fn mark(path: &Path) -> Result<()> {
    let marked = step().and_then(|()| File::create(path)?.sync_all());
    marked.map_err(Error::io(path))
}

/// What is made at this path goes with this, unless it is kept.
pub(crate) struct Temporary {
    path: PathBuf,
    is_kept: bool,
}

impl Temporary {
    pub fn new(path: PathBuf) -> Self {
        let is_kept = false;
        Temporary { path, is_kept }
    }

    pub fn keep(mut self) -> PathBuf {
        self.is_kept = true;
        self.path.clone()
    }
}

impl Deref for Temporary {
    type Target = Path;

    fn deref(&self) -> &Path {
        &self.path
    }
}

impl Drop for Temporary {
    fn drop(&mut self) {
        if !self.is_kept {
            let _ = remove(&self.path);
        }
    }
}

pub(crate) fn remove(path: &Path) -> Result<()> {
    step().map_err(Error::io(path))?;
    let removed = match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_dir() => fs::remove_dir_all(path),
        Ok(_) => fs::remove_file(path),
        Err(error) => Err(error),
    };
    match removed {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(Error::io(path)(error)),
        _ => Ok(()),
    }
}

/// A module's file is named by its id, not by the source its consent was given
/// to, so one restored over another source must not keep that source's file.
fn superseded_modules(conn: &Connection, snapshot: &Snapshot) -> Result<Vec<String>> {
    let sources: BTreeMap<i64, Option<String>> = conn
        .prepare("SELECT id, url FROM mitm_modules")?
        .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
        .collect::<rusqlite::Result<_>>()?;
    let table = &schema::MITM_MODULES;
    let entries = rows(snapshot, table).iter().filter_map(|row| {
        let (id, url) = (id(table, row), text(table, row, "url"));
        let kept = url.is_some() && sources.get(&id).map(Option::as_deref) == Some(url);
        (!kept).then(|| module_entry(id))
    });
    Ok(entries.collect())
}

pub(crate) fn rule_set_names(conn: &Connection) -> Result<BTreeSet<String>> {
    let mut query = conn.prepare("SELECT id, url FROM clash_providers WHERE kind = 'rule'")?;
    let names = query.query_map([], |row| {
        Ok(rule_set_name(row.get(0)?, &row.get::<_, String>(1)?))
    })?;
    Ok(names.collect::<rusqlite::Result<_>>()?)
}

/// Reads the ids alone, so a row this build cannot read keeps its files.
pub(crate) fn unnamed(conn: &Connection, home: &Path) -> Result<Vec<PathBuf>> {
    let live = |table: &str| -> Result<BTreeSet<String>> {
        let mut query = conn.prepare(&format!("SELECT CAST(id AS TEXT) FROM {table}"))?;
        let names = query.query_map([], |row| row.get(0))?;
        Ok(names.collect::<rusqlite::Result<_>>()?)
    };
    let profiles = live("profiles")?;
    let (mut sources, mut configs) = (profiles.clone(), profiles.clone());
    sources.insert("empty".into());
    configs.insert("final".into());
    let mut found = vec![];
    for (directory, live, directories) in [
        ("profiles", &configs, false),
        ("profiles/sources", &sources, false),
        ("profiles/providers", &profiles, true),
        (RULE_SETS, &rule_set_names(conn)?, false),
        ("scripts", &live("scripts")?, false),
        (MODULES, &live("mitm_modules")?, false),
    ] {
        let directory = resolve(home, directory);
        let entries = match fs::read_dir(&directory) {
            Err(error) if error.kind() == io::ErrorKind::NotFound => continue,
            entries => entries.map_err(Error::io(&directory))?,
        };
        for entry in entries {
            let entry = entry.map_err(Error::io(&directory))?;
            let kind = entry.file_type().map_err(Error::io(&directory))?;
            let path = entry.path();
            let stem = path.file_stem().and_then(|stem| stem.to_str());
            if (kind.is_file() || directories && kind.is_dir())
                && !stem.is_some_and(|stem| live.contains(stem))
            {
                found.push(path);
            }
        }
    }
    Ok(found)
}

//! Where the settings are kept: the app's preferences on macOS, else a file.

#[cfg(target_os = "macos")]
mod domain;

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use concord_proto::ApiError;
use serde_json::{Map, Value as Json};

use crate::{files, Error, Result};

type Values = Map<String, Json>;

const PREFIX: &str = "flutter.";
/// Dragging a window edge changes its size many times a second.
const DELAY: Duration = Duration::from_millis(600);
const RETRY: Duration = Duration::from_secs(5);

pub struct SettingsStore {
    pub own: Own,
    pub former: Former,
}

/// What the app itself kept, which stays for a return to that version.
pub enum Former {
    None,
    Unreadable,
    Read(Values),
}

#[derive(Clone, Debug)]
pub enum Own {
    File(PathBuf),
    #[cfg(target_os = "macos")]
    Domain(String),
}

impl From<Own> for SettingsStore {
    fn from(own: Own) -> Self {
        let former = Former::None;
        SettingsStore { own, former }
    }
}

impl Own {
    /// Of the desktop app with `data`, which on macOS is named by its bundle's id.
    pub fn of(data: &Path) -> Self {
        #[cfg(target_os = "macos")]
        let own = Own::Domain(
            data.file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .into(),
        );
        #[cfg(not(target_os = "macos"))]
        let own = Own::File(data.join("shared_preferences.json"));
        own
    }

    /// As it is stored, for what shows before a host answers.
    pub fn config(&self) -> Option<Json> {
        serde_json::from_str(self.read().ok()?.get("config")?.as_str()?).ok()
    }

    fn is_there(&self) -> Result<bool> {
        match self {
            Own::File(path) => path.try_exists().map_err(Error::io(path)),
            #[cfg(target_os = "macos")]
            Own::Domain(_) => Ok(true),
        }
    }

    pub(crate) fn read(&self) -> Result<Values> {
        let values = match self {
            Own::File(path) => read(path)?,
            #[cfg(target_os = "macos")]
            Own::Domain(domain) => domain::read(domain)?,
        };
        let named = values.into_iter();
        let named =
            named.filter_map(|(key, value)| Some((key.strip_prefix(PREFIX)?.into(), value)));
        Ok(named.collect())
    }

    pub(crate) fn write(&self, changes: &Values) -> Result<()> {
        let named = changes.iter();
        let changes = named.map(|(key, value)| (format!("{PREFIX}{key}"), value.clone()));
        match self {
            Own::File(path) => write(path, changes.collect()),
            #[cfg(target_os = "macos")]
            Own::Domain(domain) => domain::write(domain, &changes.collect()),
        }
    }

    pub(crate) fn clear(&self) -> Result<()> {
        match self {
            Own::File(path) => files::remove(path),
            #[cfg(target_os = "macos")]
            Own::Domain(_) => {
                let held = self.read()?;
                let gone = held.keys().map(|key| (key.clone(), Json::Null));
                // What was not saved is gone for this process alone, which would
                // find nothing to clear the next time.
                self.write(&gone.collect())
                    .inspect_err(|_| drop(self.write(&held)))
            }
        }
    }
}

pub(crate) type Log = Box<dyn Fn(&str) + Send>;

/// What is unavailable when a client can offer to reset the settings.
pub(crate) const DAMAGED: &str = "settings";

pub(crate) fn damaged(message: impl Into<String>) -> Error {
    ApiError::unavailable(DAMAGED, message.into()).into()
}

pub(crate) struct Saver {
    own: Own,
    log: Log,
    /// The `config` the store holds, to the letter.
    config: Option<String>,
    unsaved: Values,
    due: Option<Instant>,
    retried: bool,
    fault: Option<ApiError>,
}

impl Saver {
    pub fn open(store: SettingsStore, log: Log) -> Result<(Self, Values)> {
        let SettingsStore { own, former } = store;
        let unsaved = match former {
            Former::None => Values::new(),
            _ if own.is_there()? => Values::new(),
            Former::Read(values) => values,
            Former::Unreadable => {
                let message = "the settings the app kept cannot be read";
                return Err(ApiError::unavailable("storage", message).into());
            }
        };
        let values = match unsaved.is_empty() {
            true => own.read()?,
            false => unsaved.clone(),
        };
        let saver = Saver {
            own,
            log,
            config: text(values.get("config")),
            unsaved,
            due: None,
            retried: false,
            fault: None,
        };
        Ok((saver, values))
    }

    pub fn put(&mut self, key: &str, value: Json) {
        self.unsaved.insert(key.into(), value);
        self.retried = false;
        let soon = Instant::now() + DELAY;
        self.due = Some(self.due.map_or(soon, |due| due.min(soon)));
    }

    pub fn due(&self) -> Option<Instant> {
        self.due
    }

    pub fn is_saved(&self) -> bool {
        self.unsaved.is_empty()
    }

    pub fn config(&self) -> Option<&str> {
        self.config.as_deref()
    }

    pub fn log(&self, line: &str) {
        (self.log)(line);
    }

    pub fn fault(&self) -> Option<&str> {
        self.fault.as_ref().map(|fault| fault.message.as_str())
    }

    pub fn save(&mut self) {
        self.due = None;
        if self.is_saved() {
            return;
        }
        let error = self.own.write(&self.unsaved).err().map(ApiError::from);
        if let Some(error) = &error {
            self.log(&format!("the settings were not saved: {error}"));
            if !self.retried {
                self.retried = true;
                self.due = Some(Instant::now() + RETRY);
            }
        } else {
            let config = text(self.unsaved.get("config"));
            self.config = config.or(self.config.take());
            self.unsaved.clear();
        }
        self.fault = error;
    }

    pub fn flush(&mut self) -> Result<()> {
        self.save();
        self.fault.clone().map_or(Ok(()), |fault| Err(fault.into()))
    }
}

fn text(value: Option<&Json>) -> Option<String> {
    value.and_then(Json::as_str).map(str::to_owned)
}

fn read(path: &Path) -> Result<Values> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(Values::new()),
        Err(error) if error.kind() == io::ErrorKind::InvalidData => {
            return Err(damaged(error.to_string()));
        }
        Err(error) => return Err(Error::io(path)(error)),
    };
    if text.is_empty() {
        return Ok(Values::new());
    }
    match serde_json::from_str(&text) {
        Ok(Json::Object(values)) => Ok(values),
        Ok(_) => Ok(Values::new()),
        Err(error) => Err(damaged(error.to_string())),
    }
}

/// `path` is what it was or all of the new values, whenever this breaks off.
fn write(path: &Path, changes: Values) -> Result<()> {
    let mut values = read(path)?;
    for (key, value) in changes {
        match value {
            Json::Null => values.remove(&key),
            value => values.insert(key, value),
        };
    }
    let text = serde_json::to_string(&values).expect("values have text keys");
    files::write_text(path, &text)
}

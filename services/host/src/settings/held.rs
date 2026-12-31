use std::fs;

use concord_proto::ApiError;
use rand::distr::Alphanumeric;
use rand::RngExt;
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use super::edits::Edits;
use super::effects::Effects;
use super::pending::Pending;
use super::salvage::{decode, overlay};
use super::store::{damaged, Log, Saver, SettingsStore};
use super::{former, fresh, legacy, mixed_port, password, read, upgrades, Settings, SETTINGS};
use crate::{Home, Result};

pub(crate) const VERSION: i64 = 1;
pub(crate) const STAGING: &str = "temp/settings";

pub(crate) struct Held {
    pub settings: Settings,
    pub saver: Saver,
    /// Not a setting, so a backup never carries it.
    pub credential: String,
    port_reset: Option<Json>,
    /// As stored, with what this build does not know.
    stored: Json,
}

pub(crate) struct Opened {
    saver: Saver,
    config: Option<Map<String, Json>>,
    clash: Option<Json>,
    version: i64,
    upgrade: i64,
    credential: String,
    resumed: bool,
}

/// Changes nothing, so a damaged store is still as it was when this fails.
pub(crate) fn open(store: SettingsStore, log: Log) -> Result<Opened> {
    let (saver, values) = Saver::open(store, log)?;
    let number = |key: &str| values.get(key).and_then(Json::as_i64).unwrap_or(0);
    let version = number("version");
    if version > VERSION {
        let message = format!("version {version} is newer than {VERSION}");
        return Err(ApiError::unavailable("newer_settings", message).into());
    }
    let parsed = |key: &str| {
        let text = values.get(key).map(|value| value.as_str());
        let text = text.map(|text| text.ok_or_else(|| damaged(format!("{key} is no text"))));
        let json = text.transpose()?.map(serde_json::from_str::<Json>);
        let json = json
            .transpose()
            .map_err(|error| damaged(format!("{key}: {error}")))?;
        Ok::<_, crate::Error>(json.filter(|json| !json.is_null()))
    };
    let config = match parsed("config")? {
        Some(Json::Object(config)) => Some(config),
        Some(_) => return Err(damaged("config is no object")),
        None => None,
    };
    let credential = values.get("host_credential").and_then(Json::as_str);
    Ok(Opened {
        saver,
        config,
        clash: parsed("clash_config").ok().flatten(),
        version,
        upgrade: number("upgradeVersion"),
        credential: credential.unwrap_or_default().to_owned(),
        resumed: false,
    })
}

impl Opened {
    /// Leaves them where something else has written the settings since.
    pub fn resume(&mut self, pending: &Pending) {
        let config = serde_json::from_str(&pending.config).ok();
        if let Some(config) = config.filter(|_| pending.replaces(self.saver.config())) {
            self.config = Some(config);
            self.resumed = true;
        }
    }

    /// Answers the rows as well. They have to be in the database before the
    /// settings are saved, or a start cut short between would lose them.
    pub fn upgrade(mut self, conn: &Connection, home: &Home) -> Result<(Held, Option<Json>)> {
        let installed = self.config.is_some();
        let mut rows = None;
        let mut config = self.config.take();
        let reads = |config: &Map<String, Json>| {
            let renamed = former::renamed(config.clone());
            decode(SETTINGS, &Json::Object(renamed)).is_some()
        };
        let is_legacy = config.as_ref().is_some_and(legacy::is);
        let first = self.version < VERSION || is_legacy && !config.as_ref().is_some_and(reads);
        let clash = self.clash.take().filter(|_| first);
        let merged = clash.is_some();
        if let Some(clash) = clash {
            let config = config.get_or_insert_default();
            if is_legacy {
                config.insert("patchClashConfig".into(), clash);
            } else {
                config.entry("patchClashConfig").or_insert(clash);
            }
        }
        if let Some(config) = config.as_mut().filter(|_| first && is_legacy) {
            let staging = home.files.join(STAGING);
            let _ = fs::remove_dir_all(&staging);
            rows = legacy::split(conn, config, &home.files, &staging)?;
        }
        let mut config = config.map(former::renamed).unwrap_or_default();
        legacy::forget(&mut config);
        let mut settings = match config.is_empty() && !installed {
            true => fresh(),
            false => read(SETTINGS, &Json::Object(config.clone())),
        };
        if installed {
            upgrades::run(&mut settings, self.upgrade);
        }
        let unguarded = guard_controller(&mut settings) | guard_mcp(&mut settings);
        let port_reset = unusable_port(&config);
        let password = |settings: &Json| settings["davProps"]["password"].clone();
        let shows = password(&settings) != password(&json!(config));
        let mut held = Held {
            stored: overlay(SETTINGS, &Json::Object(config), &settings),
            settings: Settings::new(settings),
            credential: self.credential,
            port_reset,
            saver: self.saver,
        };
        let changed = unguarded || shows || held.port_reset.is_some();
        if first || self.upgrade < upgrades::LATEST || self.resumed || changed {
            held.put();
        }
        if merged {
            held.saver.put("clash_config", Json::Null);
        }
        if held.credential.is_empty() {
            held.credential = format!("{}:{}", secret(16), secret(32));
            held.saver
                .put("host_credential", held.credential.clone().into());
        }
        if first {
            held.saver.put("version", VERSION.into());
        }
        if self.upgrade < upgrades::LATEST {
            held.saver.put("upgradeVersion", upgrades::LATEST.into());
        }
        Ok((held, rows))
    }
}

impl Held {
    fn put(&mut self) {
        self.saver.put("config", self.stored.to_string().into());
    }

    /// The settings `edits` leave, for [`Held::replace`] once all else has worked.
    pub fn edit(&self, edits: &Edits) -> Result<(Settings, Effects)> {
        let mut edited = edits.apply(self.settings.json())?;
        guard_controller(&mut edited);
        guard_mcp(&mut edited);
        let effects = Effects::between(self.settings.json(), &edited);
        Ok((Settings::new(edited), effects))
    }

    pub fn replace(&mut self, settings: Settings) {
        if settings.json() == self.settings.json() {
            return;
        }
        self.stored = self.stored_with(&settings);
        self.settings = settings;
        self.put();
    }

    fn stored_with(&self, settings: &Settings) -> Json {
        overlay(SETTINGS, &self.stored, settings.json())
    }

    pub fn pending(&self, settings: &Settings) -> Pending {
        let config = self.stored_with(settings).to_string();
        Pending::new(config, self.saver.config())
    }

    pub fn restored(&self, config: Map<String, Json>) -> (Settings, Option<Json>) {
        let mut config = former::renamed(config);
        legacy::forget(&mut config);
        let port_reset = unusable_port(&config);
        let mut settings = read(SETTINGS, &config.into());
        let own = self.settings.json();
        let access = &settings["vpnProps"]["accessControlProps"];
        let listed = |list: &str| access[list].as_array().is_some_and(|apps| !apps.is_empty());
        if !listed("acceptList") && !listed("rejectList") {
            settings["vpnProps"]["accessControlProps"] =
                own["vpnProps"]["accessControlProps"].clone();
        }
        if settings["davProps"].is_null() {
            settings["davProps"] = own["davProps"].clone();
        }
        for name in ["authKey", "inbound"] {
            settings["tailscale"][name] = own["tailscale"][name].clone();
        }
        settings["mcp"] = own["mcp"].clone();
        guard_controller(&mut settings);
        (Settings::new(settings), port_reset)
    }

    pub fn backed_up(&self) -> Json {
        let mut config = self.settings.json().clone();
        config["tailscale"]["authKey"] = "".into();
        config["mcp"] = super::defaults()["mcp"].clone();
        config["version"] = VERSION.into();
        config
    }

    pub fn topics(&self) -> impl Iterator<Item = (&'static str, String)> + '_ {
        let groups = SETTINGS
            .iter()
            .map(|(name, ..)| (*name, told(name, &self.settings.json()[*name])));
        groups.chain([
            ("unsaved", json!(self.saver.fault()).to_string()),
            ("port_reset", json!(self.port_reset).to_string()),
        ])
    }
}

/// The app is told the password as the user typed it.
fn told(name: &str, group: &Json) -> String {
    match (name, group["password"].as_str()) {
        ("davProps", Some(stored)) => {
            let mut group = group.clone();
            group["password"] = password::shown(stored).into();
            group.to_string()
        }
        _ => group.to_string(),
    }
}

fn unusable_port(config: &Map<String, Json>) -> Option<Json> {
    let port = config.get("patchClashConfig")?.get("mixed-port")?;
    let used = mixed_port(port)?;
    (!port.is_null() && port.as_f64() != used.as_f64()).then(|| port.clone())
}

/// A controller that is open has a secret, and answers whether that was made.
fn guard_controller(settings: &mut Json) -> bool {
    let patch = &mut settings["patchClashConfig"];
    let closed = patch["external-controller"] == "";
    let blank = patch["secret"] == "";
    if closed == blank {
        return false;
    }
    patch["secret"] = if closed { String::new() } else { secret(32) }.into();
    true
}

fn guard_mcp(settings: &mut Json) -> bool {
    let mcp = &mut settings["mcp"];
    let is_bare = mcp["enable"] == true && mcp["token"] == "";
    if is_bare {
        mcp["token"] = secret(32).into();
    }
    is_bare
}

fn secret(length: usize) -> String {
    let letters = rand::rng().sample_iter(Alphanumeric);
    letters.take(length).map(char::from).collect()
}

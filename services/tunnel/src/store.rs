//! `<shared>/tunnel`, where only this process writes `run.json`.

use std::fs::{self, File};
use std::io::{self, ErrorKind, Write};
use std::path::{Path, PathBuf};

use serde::de::IgnoredAny;
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;

use crate::error::{Result, RunError};
use crate::rules::{Network, Rule};

const KEPT_ENDS: usize = 16;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub(crate) struct Record {
    #[serde(default)]
    pub run: Option<Run>,
    pub ends: Vec<End>,
    #[serde(default)]
    pub failure: Option<Failure>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Run {
    pub epoch: u64,
    pub request: Option<String>,
    pub token: String,
    pub started_at: u64,
    /// The revision of the network this run was set up from.
    pub network: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on_demand: Option<Pause>,
    /// Why MCP does not listen, though the user has it on.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mcp_fault: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct Pause {
    pub paused: bool,
    pub network: Option<Network>,
    /// Goes on in a network whose rule pauses the run, until the device leaves.
    pub resumed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Reason {
    Stopped,
    Lost,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub(crate) struct End {
    pub epoch: u64,
    pub reason: Reason,
    pub code: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub(crate) struct Failure {
    pub request: Option<String>,
    pub code: String,
    pub message: String,
}

#[derive(Clone, Debug, Default, Deserialize)]
pub(crate) struct OnDemandInput {
    /// In order: the first that holds decides. None while on-demand is off.
    pub rules: Option<Vec<Rule>>,
    pub mode: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Standing {
    pub network: Box<RawValue>,
    pub revision: String,
    pub statistics: bool,
    #[serde(default)]
    pub on_demand: OnDemandInput,
}

/// What the run itself reads of `Standing::network`.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Device {
    pub mtu: u32,
    pub addresses: Vec<String>,
    pub hijacked_dns: Vec<String>,
    #[serde(default)]
    pub refuse_ipv6: bool,
    pub congestion_controller: String,
    /// The addresses the interface resolves with.
    #[serde(default)]
    pub dns: Vec<String>,
    /// There is one when the system is to be told the Core's port.
    #[serde(default)]
    pub http_proxy: Option<IgnoredAny>,
}

#[derive(Deserialize)]
struct StartInput {
    apply: Box<RawValue>,
}

pub(crate) struct Store {
    directory: PathBuf,
    record: Record,
}

impl Store {
    pub fn new(shared: &Path) -> Self {
        let directory = shared.join("tunnel");
        let record = Record::default();
        Self { directory, record }
    }

    /// Allocates this run's epoch. A run still on record had no chance to write
    /// how it ended.
    pub fn open(&mut self, now: u64) -> Result<u64> {
        let saved = match fs::read(self.record_path()) {
            Err(error) if error.kind() == ErrorKind::NotFound => None,
            read => serde_json::from_slice(&read?).ok(),
        };
        self.record = saved.unwrap_or_default();
        let left = self.record.run.as_ref().map(|run| run.epoch);
        let ended = self.record.ends.iter().map(|end| end.epoch);
        let last = ended.chain(left).max();
        if let Some(epoch) = left {
            self.end(epoch, Reason::Lost, Some("killed"))?;
        }
        Ok(last.map_or(now, |last| now.max(last + 1)))
    }

    /// None when the system started this run itself.
    pub fn take_request(&self) -> Result<Option<String>> {
        let taken = self.directory.join("taken");
        match fs::rename(self.directory.join("next"), &taken) {
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
            renamed => renamed?,
        }
        let request = fs::read_to_string(&taken);
        let _ = fs::remove_file(&taken);
        let request = request.ok().filter(|request| is_request(request));
        let unusable = || RunError::new("input", "The start request has no usable id");
        request.map(Some).ok_or_else(unusable)
    }

    /// The start the app left for the system to make, of which it keeps one.
    pub fn held_start(&self) -> Option<String> {
        let entries = fs::read_dir(&self.directory).ok()?;
        entries.flatten().find_map(|entry| {
            let name = entry.file_name();
            let request = name.to_str()?.strip_prefix("start-")?;
            let request = request.strip_suffix(".json")?;
            is_request(request).then(|| request.to_owned())
        })
    }

    /// The `config.apply` parameters the app left, which no later start can read.
    pub fn take_start(&self, request: &str) -> Result<Box<RawValue>> {
        let path = self.directory.join(format!("start-{request}.json"));
        let text = fs::read(&path);
        let _ = fs::remove_file(&path);
        let input = text.ok();
        let input = input.and_then(|text| serde_json::from_slice::<StartInput>(&text).ok());
        let apply = input.map(|input| input.apply);
        let unusable = || RunError::new("input", "The start request left no usable config");
        apply
            .filter(|apply| apply.get().starts_with('{'))
            .ok_or_else(unusable)
    }

    pub fn is_on_demand(&self) -> bool {
        let standing = self.standing();
        standing.is_ok_and(|standing| standing.on_demand.rules.is_some())
    }

    pub fn standing(&self) -> Result<Standing> {
        let missing = |_| RunError::new("input", "The app has not saved the tunnel network");
        let text = fs::read(self.directory.join("standing.json")).map_err(missing)?;
        Ok(serde_json::from_slice(&text)?)
    }

    pub fn up(&mut self, run: Run) -> Result<()> {
        let ends = self.record.ends.clone();
        self.save(Record {
            run: Some(run),
            ends,
            failure: None,
        })
    }

    /// Whether that is news of a run on record.
    pub fn pause(&mut self, pause: &Pause) -> Result<bool> {
        self.edit(|run| run.on_demand = Some(pause.clone()))
    }

    pub fn mcp_fault(&mut self, fault: Option<&str>) -> Result<bool> {
        self.edit(|run| run.mcp_fault = fault.map(str::to_owned))
    }

    fn edit(&mut self, edit: impl FnOnce(&mut Run)) -> Result<bool> {
        let mut record = self.record.clone();
        let Some(run) = &mut record.run else {
            return Ok(false);
        };
        edit(run);
        if record.run == self.record.run {
            return Ok(false);
        }
        self.save(record)?;
        Ok(true)
    }

    pub fn end(&mut self, epoch: u64, reason: Reason, code: Option<&str>) -> Result<()> {
        let code = code.map(str::to_owned);
        let mut ends = self.record.ends.clone();
        ends.push(End {
            epoch,
            reason,
            code,
        });
        ends.drain(..ends.len().saturating_sub(KEPT_ENDS));
        let failure = self.record.failure.clone();
        self.save(Record {
            run: None,
            ends,
            failure,
        })
    }

    pub fn fail(&mut self, failure: Failure) -> Result<()> {
        let run = self.record.run.clone();
        let ends = self.record.ends.clone();
        let failure = Some(failure);
        self.save(Record { run, ends, failure })
    }

    fn save(&mut self, record: Record) -> Result<()> {
        write_atomic(&self.record_path(), &serde_json::to_vec(&record)?)?;
        self.record = record;
        Ok(())
    }

    fn record_path(&self) -> PathBuf {
        self.directory.join("run.json")
    }
}

/// The file appears whole or not at all, and is on disk when this returns.
pub(crate) fn write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if let Some(directory) = path.parent() {
        fs::create_dir_all(directory)?;
    }
    let mut temporary = path.as_os_str().to_owned();
    temporary.push(".tmp");
    let written = File::create(&temporary).and_then(|mut file| {
        file.write_all(bytes)?;
        file.sync_all()
    });
    written
        .and_then(|()| fs::rename(&temporary, path))
        .inspect_err(|_| {
            let _ = fs::remove_file(&temporary);
        })
}

fn is_request(text: &str) -> bool {
    let is_digit = |byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f');
    text.len() == 32 && text.bytes().all(is_digit)
}

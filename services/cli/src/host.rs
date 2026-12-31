use std::env::consts::EXE_SUFFIX;
use std::path::PathBuf;
use std::{env, fs, io};

use concord_ipc::{FramedReader, FramedWriter, Socket};
use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter};
#[cfg(target_os = "macos")]
use door::resident::Bundle;
use door::resident::{portable, Builds, Directories, Door, Given};
use door::Launch;
use serde_json::{json, Value as Json};

use crate::Failure;

/// Where the app this program is in has its programs and its data.
pub struct Place {
    pub programs: PathBuf,
    /// None where no app has made any.
    pub data: Option<PathBuf>,
}

pub struct Host {
    reader: FramedReader<Socket>,
    writer: FramedWriter<Socket>,
    last: u64,
    client: Json,
    /// The number of the password this client is to ask the user for.
    pub question: Option<Json>,
}

impl Place {
    pub fn own() -> io::Result<Self> {
        let program = env::current_exe()?;
        let misplaced = || io::Error::other("flc only works inside the app it came with");
        #[cfg(target_os = "macos")]
        {
            // The one in the PATH is a link.
            let bundle = Bundle::around(&fs::canonicalize(program)?).ok_or_else(misplaced)?;
            Ok(Place {
                programs: bundle.programs(),
                data: bundle.data(),
            })
        }
        #[cfg(not(target_os = "macos"))]
        Ok(Place {
            programs: program.ancestors().nth(2).ok_or_else(misplaced)?.into(),
            data: door::resident::data_directory(),
        })
    }

    /// None where the app was never opened.
    pub fn launch(&self) -> Option<Launch> {
        let data = match portable(&self.programs) {
            Some(folder) => Directories::within(&folder).data,
            None => self.data.clone()?,
        };
        serde_json::from_slice(&fs::read(data.join(Launch::FILE)).ok()?).ok()
    }
}

impl Host {
    /// None where there is none, also where one has left its door behind.
    pub async fn enter(place: &Place) -> Result<Option<Self>, Failure> {
        let Some((door, _)) = Door::find(&place.programs, place.data.as_deref()) else {
            return Ok(None);
        };
        let channel = match door.enter().await {
            Ok(channel) => channel,
            Err(error) if error.kind() == io::ErrorKind::TimedOut => return Err(error.into()),
            Err(_) => return Ok(None),
        };
        let (reader, writer) = channel.split();
        let mut host = Host {
            reader,
            writer,
            last: 0,
            client: Json::Null,
            question: None,
        };
        let hello = json!({
            "protocol": {"min": 1, "max": 1},
            "client": {"name": "flc", "version": ""},
        });
        host.client = host.send("host.hello", hello).await?["client"].take();
        Ok(Some(host))
    }

    pub async fn enter_or_start(place: &Place) -> Result<Self, Failure> {
        if let Some(host) = Host::enter(place).await? {
            return Ok(host);
        }
        let Some(launch) = place.launch() else {
            return Err(Failure::absent(place));
        };
        let programs = place.programs.clone();
        let app = programs.join(format!("FlClash{EXE_SUFFIX}"));
        let (version, device) = (launch.version, Some(launch.device));
        let given = Given::new(launch.home, version, app, programs, device);
        // Where data is still to be copied there is no `Launch` yet.
        let started = given.enter_or_start(Builds::Any, || ()).await;
        started.map_err(|refusal| Failure::failed("not_started", refusal.reason))?;
        Host::enter(place).await?.ok_or_else(Failure::not_running)
    }

    /// What the host answers a call of its own with.
    pub async fn call(&mut self, method: &str, params: Json) -> Result<Json, Failure> {
        Ok(self.send(method, params).await?["result"].take())
    }

    async fn send(&mut self, method: &str, params: Json) -> Result<Json, Failure> {
        self.last += 1;
        let call = json!({"jsonrpc": "2.0", "id": self.last, "method": method, "params": params});
        let sent = self.writer.send(call.to_string().into_bytes()).await;
        sent.map_err(|_| Failure::gone())?;
        loop {
            let mut message = self.receive().await?;
            if message["id"] != self.last {
                continue;
            }
            return match message["error"].take() {
                Json::Null => Ok(message["result"].take()),
                error => Err(Failure::of(method, &params, &error)),
            };
        }
    }

    pub async fn watch(&mut self) -> Result<(), Failure> {
        let mut opened = self
            .send("state.watch", json!({"credit": u32::MAX}))
            .await?;
        self.look(&opened["snapshot"].take());
        Ok(())
    }

    async fn receive(&mut self) -> Result<Json, Failure> {
        let Ok(Some(Incoming::Message(message))) = self.reader.recv().await else {
            return Err(Failure::gone());
        };
        let message: Json = serde_json::from_slice(&message).unwrap_or_default();
        let events = message["params"]["data"].as_array();
        events
            .into_iter()
            .flatten()
            .for_each(|event| self.look(event));
        Ok(message)
    }

    fn look(&mut self, change: &Json) {
        if let Some(asked) = change["topics"].get("password") {
            let is_own = asked["client"] == self.client && !asked.is_null();
            self.question = is_own.then(|| asked["number"].clone());
        }
    }
}

use std::future::pending;
use std::io;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Duration, UNIX_EPOCH};

use concord_ipc::{FramedChannel, Socket};
use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter, SendError};
use serde_json::{json, Value as Json};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::process::{Child, ChildStdout, Command};
use tokio::time::{sleep, timeout, Instant};

use super::door::{own, Directories, Door};
use super::{program, Fault, Given, Refusal, ENDS_WITHIN};

const STARTS_WITHIN: Duration = Duration::from_secs(10);
const ANSWERS_WITHIN: Duration = Duration::from_secs(5);
const CHECKED_EVERY: Duration = Duration::from_millis(5);
const TRIED_AGAIN_AFTER: Duration = Duration::from_millis(100);

pub struct Link {
    channel: FramedChannel<Socket>,
    door: Door,
    at: PathBuf,
}

impl Link {
    /// The directories beside the programs, if the data is there.
    pub fn portable(&self) -> Option<&Directories> {
        self.door.portable.as_ref()
    }

    /// Until either end is gone. True where the host quit, and was not ended.
    pub async fn carry(self, app: impl MessageChannel) -> bool {
        let (mut from_app, mut to_app) = app.split();
        let (mut from_host, mut to_host) = self.channel.split();
        let up = async {
            while let Ok(Some(Incoming::Message(message))) = from_app.recv().await {
                if let Err(SendError::Broken(_)) = to_host.send(message).await {
                    return pending().await;
                }
            }
        };
        let down = async {
            while let Ok(Some(Incoming::Message(message))) = from_host.recv().await {
                if to_app.send(message).await.is_err() {
                    return;
                }
            }
        };
        // Only `down` tells how the host ended, so `up` leaves that to it.
        tokio::select! {
            () = up => false,
            () = down => Door::read(&self.at).as_ref() != Some(&self.door),
        }
    }
}

/// Whose resident will do.
#[derive(Clone, Copy, PartialEq)]
pub enum Builds {
    Own,
    Any,
}

impl Given {
    /// Starts the resident where there is none, and one of this build in place of
    /// another's. `copies` is called once where it says that it copies first.
    pub async fn connect(mut self, copies: impl FnOnce() + Send) -> Result<Link, Refusal> {
        self.replace_other_build().await?;
        self.enter_or_start(Builds::Own, copies).await
    }

    async fn replace_other_build(&mut self) -> Result<(), Refusal> {
        self.name_build()?;
        let found = Door::find(&self.programs, &*self.home.data);
        if let Some((door, at)) = found.filter(|(door, _)| !self.is_behind(door)) {
            self.resumes = ask_to_quit(&at, &door).await.unwrap_or(false);
        }
        Ok(())
    }

    fn name_build(&mut self) -> Result<(), Refusal> {
        if !self.build.is_empty() {
            return Ok(());
        }
        let program = program(&self.programs);
        let changed = std::fs::metadata(&program).and_then(|program| program.modified());
        let changed = changed.map_err(|error| {
            let error = format!("{}: {error}", program.display());
            io::Error::other(error)
        })?;
        let changed = changed.duration_since(UNIX_EPOCH).unwrap_or_default();
        self.build = format!("{}+{}", self.version, changed.as_secs());
        Ok(())
    }

    /// Asks no resident to quit: one that `builds` leaves out is waited for.
    pub async fn enter_or_start(
        mut self,
        builds: Builds,
        copies: impl FnOnce() + Send,
    ) -> Result<Link, Refusal> {
        self.name_build()?;
        let (programs, data) = (self.programs.clone(), self.home.data.clone());
        let program = program(&programs);
        let enters = |door: &Door| builds == Builds::Any || self.is_behind(door);
        let mut copies = Some(copies);
        let mut started_at = Instant::now();
        let mut held_since = None;
        let mut started: Option<Started> = None;
        while started_at.elapsed() < STARTS_WITHIN {
            let found = Door::find(&programs, &*data);
            if let Some((door, at)) = found.filter(|(door, _)| enters(door)) {
                let within = STARTS_WITHIN.saturating_sub(started_at.elapsed());
                match timeout(within, door.enter())
                    .await
                    .map_err(io::Error::from)?
                {
                    Ok(channel) => return Ok(Link { channel, door, at }),
                    Err(error) if error.kind() == io::ErrorKind::TimedOut => {
                        return Err(error.into())
                    }
                    Err(_) => {}
                }
            }
            let Some(Started {
                child,
                stdout,
                told,
            }) = &mut started
            else {
                started_at = Instant::now();
                started = Some(start(&program, &self)?);
                continue;
            };
            if let Some(status) = child.try_wait()? {
                let _ = stdout.read_to_end(told).await;
                let why = String::from_utf8_lossy(told).trim().to_owned();
                let fault = Fault::of(status);
                let waits = matches!(fault, Some(Fault::InUse))
                    && held_since.get_or_insert_with(Instant::now).elapsed() <= ENDS_WITHIN;
                if !waits {
                    let reason = match fault {
                        Some(_) => why,
                        None => format!("the host ended: {status} {why}"),
                    };
                    return Err(Refusal { fault, reason });
                }
                started = None;
                sleep(TRIED_AGAIN_AFTER).await;
                continue;
            }
            match timeout(CHECKED_EVERY, stdout.read_buf(told)).await {
                Ok(Ok(0) | Err(_)) => sleep(CHECKED_EVERY).await,
                Ok(Ok(_)) if told.starts_with(b"\n") => {
                    started_at = Instant::now();
                    if let Some(copies) = copies.take() {
                        copies();
                    }
                }
                _ => {}
            }
        }
        Err(io::Error::from(io::ErrorKind::TimedOut).into())
    }

    /// The host of an app that was moved has the programs where they no longer are.
    fn is_behind(&self, door: &Door) -> bool {
        let is_moved = cfg!(target_os = "macos") && door.programs != own(&self.programs);
        door.build == self.build && !is_moved
    }
}

struct Started {
    child: Child,
    stdout: ChildStdout,
    told: Vec<u8>,
}

fn start(program: &Path, given: &Given) -> io::Result<Started> {
    let mut command = Command::new(program);
    command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use windows_sys::Win32::System::Threading::{CREATE_NEW_PROCESS_GROUP, DETACHED_PROCESS};

        command.creation_flags(CREATE_NEW_PROCESS_GROUP | DETACHED_PROCESS);
    }
    // SAFETY: `setsid` may be called between `fork` and `exec`.
    #[cfg(unix)]
    unsafe {
        command.pre_exec(|| match libc::setsid() {
            -1 => Err(io::Error::last_os_error()),
            _ => Ok(()),
        })
    };
    let mut child = command.spawn()?;
    let (stdin, given) = (child.stdin.take(), serde_json::to_vec(given)?);
    if let Some(mut stdin) = stdin {
        tokio::spawn(async move { stdin.write_all(&given).await });
    }
    let stdout = child.stdout.take().ok_or(io::ErrorKind::BrokenPipe)?;
    Ok(Started {
        child,
        stdout,
        told: vec![],
    })
}

/// Once it returns, the app there is stays, or one about to end has ended.
pub async fn make_way(programs: &Path, data: &Path) -> io::Result<()> {
    if let Some((door, _)) = Door::find(programs, data) {
        timeout(ANSWERS_WITHIN, ask(&door, "ui.open")).await??;
    }
    Ok(())
}

async fn ask(door: &Door, method: &str) -> io::Result<Json> {
    let (mut reader, mut writer) = door.enter().await?.split();
    let hello = json!({
        "protocol": {"min": 1, "max": 1},
        "client": {"name": "flclash", "version": ""},
    });
    let mut answer = Json::Null;
    for (id, method, params) in [(1, "host.hello", hello), (2, method, json!({}))] {
        let call = json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params});
        let sent = writer.send(call.to_string().into_bytes()).await;
        sent.map_err(|_| io::ErrorKind::BrokenPipe)?;
        answer = match reader.recv().await? {
            Some(Incoming::Message(answer)) => serde_json::from_slice(&answer)?,
            _ => return Err(io::ErrorKind::UnexpectedEof.into()),
        };
    }
    Ok(answer["result"]["result"].take())
}

/// True where it was running. Fails where nobody is behind the door.
pub async fn ask_to_quit(at: &Path, door: &Door) -> io::Result<bool> {
    let asked = async {
        let answer = ask(door, "host.quit").await?;
        while Door::read(at).as_ref() == Some(door) {
            sleep(CHECKED_EVERY).await;
        }
        Ok(answer["running"] == true)
    };
    timeout(ANSWERS_WITHIN + ENDS_WITHIN, asked).await?
}

#[cfg(test)]
mod tests {
    use std::fs;

    use concord_ipc::{respond, Token};
    use tokio::net::TcpListener;

    use super::*;
    use crate::Home;

    #[tokio::test]
    async fn a_host_of_another_build_is_entered_and_not_asked_to_quit() {
        let home = tempfile::tempdir().unwrap();
        let programs = home.path().join("MacOS");
        let program = program(&programs);
        fs::create_dir_all(program.parent().unwrap()).unwrap();
        fs::write(&program, "").unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let token = "a".repeat(32);
        let door = Door {
            address: listener.local_addr().unwrap().port().to_string(),
            token: token.clone(),
            build: "other".into(),
            programs: own(&programs),
            portable: None,
        };
        let at = home.path().join("data");
        fs::create_dir(&at).unwrap();
        fs::write(Door::path(&at), serde_json::to_vec(&door).unwrap()).unwrap();
        let asked = tokio::spawn(async move {
            let (mut peer, _) = listener.accept().await.unwrap();
            let token = Token::parse(&token).unwrap();
            respond(&mut peer, &token).await.unwrap();
            let mut asked = vec![];
            peer.read_to_end(&mut asked).await.unwrap();
            asked
        });

        let dirs = Home {
            files: at.clone(),
            data: at.clone(),
            cache: at,
        };
        let given = Given::new(dirs, "1".into(), programs.clone(), programs, None);
        let entered = given.enter_or_start(Builds::Any, || ()).await;
        let link = entered.unwrap_or_else(|refusal| panic!("{refusal:?}"));
        assert_eq!(link.door.build, "other");
        drop(link);
        let asked = timeout(ANSWERS_WITHIN, asked).await.unwrap().unwrap();
        assert!(asked.is_empty(), "{asked:?}");
    }
}

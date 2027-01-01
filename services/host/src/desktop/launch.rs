use std::fmt;
use std::future::Future;
use std::io;
use std::path::PathBuf;
use std::pin::Pin;
use std::process::Stdio;
use std::sync::Arc;
use std::time::Duration;

use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::process::{Child, Command};
use tokio::time::timeout;

use super::authorization::Demand;
use super::helper::{Helper, HelperError, Readiness, READY_WITHIN};
use super::platform::Platform;

pub(crate) type Boxed<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Owner {
    Direct,
    Helper,
}

#[derive(Clone, Debug)]
pub(crate) enum LaunchError {
    Spawn {
        message: String,
        os_error: Option<i32>,
    },
    Helper(HelperError),
}

/// What Windows answers when a policy, and not the file, refused the program:
/// a virus found, an invalid image hash, or access disabled.
const POLICY_REFUSALS: [i32; 3] = [225, 577, 1260];

impl LaunchError {
    fn os_error(&self) -> Option<i32> {
        let details = match self {
            LaunchError::Spawn { os_error, .. } => return *os_error,
            LaunchError::Helper(HelperError::Refused { code, details, .. })
                if code == "processLaunchFailed" =>
            {
                details
            }
            LaunchError::Helper(_) => return None,
        };
        details["osError"].as_i64()?.try_into().ok()
    }

    /// The system's error where it was a policy that refused.
    pub fn policy_error(&self) -> Option<i32> {
        let code = self.os_error();
        code.filter(|code| POLICY_REFUSALS.contains(code))
    }
}

impl fmt::Display for LaunchError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            LaunchError::Spawn { message, .. } => f.write_str(message),
            LaunchError::Helper(error) => error.fmt(f),
        }
    }
}

pub(crate) trait Lease: Send {
    fn owner(&self) -> Owner;

    fn pid(&self) -> Option<u32>;

    /// Whether its process is known to have ended `within` that time.
    fn stop(&mut self, within: Duration, force: bool) -> Boxed<'_, Result<bool, LaunchError>>;
}

pub(crate) struct NotStarted {
    pub error: LaunchError,
    pub left: Option<Box<dyn Lease>>,
}

pub(crate) trait Launch: Send + Sync + 'static {
    /// With a `demand`, a Helper that is still starting is waited for.
    fn choose(&mut self, demand: Option<Demand>) -> Boxed<'_, Owner>;

    fn start(
        &mut self,
        by: Owner,
        session: String,
    ) -> Boxed<'_, Result<Box<dyn Lease>, NotStarted>>;

    /// Ends the Core that a start dropped halfway may have left.
    fn undo(&self, by: Owner, session: String) -> Option<Box<dyn Lease>>;
}

pub(crate) struct Launchers<P> {
    pub platform: Arc<P>,
    pub helper: Arc<Helper<P>>,
    pub core: PathBuf,
    pub address: String,
    /// False where the system has none and in a developer's build.
    pub by_helper: bool,
}

impl<P: Platform> Launch for Launchers<P> {
    fn choose(&mut self, demand: Option<Demand>) -> Boxed<'_, Owner> {
        Box::pin(async move {
            let ready = self.by_helper
                && match demand {
                    Some(_) => self.helper.wait(READY_WITHIN).await,
                    None => self.helper.readiness().await == Readiness::Ready,
                };
            match ready {
                true => Owner::Helper,
                false => Owner::Direct,
            }
        })
    }

    fn start(
        &mut self,
        by: Owner,
        session: String,
    ) -> Boxed<'_, Result<Box<dyn Lease>, NotStarted>> {
        Box::pin(async move {
            if by == Owner::Helper {
                match self.helper.start(&self.address, &session).await {
                    Ok(pid) => return Ok(self.by_helper(session, Some(pid))),
                    Err(error) if never_started(&error) => {
                        let message = format!("{error}; the Core is started without the Helper");
                        self.platform.log(&message);
                    }
                    Err(error) => {
                        return Err(NotStarted {
                            error: LaunchError::Helper(error),
                            left: self.undo(by, session),
                        });
                    }
                }
            }
            let started = self.start_directly(&session).await;
            started.map_err(|error| NotStarted { error, left: None })
        })
    }

    fn undo(&self, by: Owner, session: String) -> Option<Box<dyn Lease>> {
        match by {
            Owner::Helper => Some(self.by_helper(session, None)),
            // Without its token or its connection the Core ends by itself.
            Owner::Direct => None,
        }
    }
}

/// The Helper says these before it starts a Core, and it ends the one it ran
/// first, so none is left behind.
fn never_started(error: &HelperError) -> bool {
    let HelperError::Refused { code, .. } = error else {
        return false;
    };
    ["coreVerificationFailed", "processLaunchFailed"].contains(&code.as_str())
}

impl<P: Platform> Launchers<P> {
    fn by_helper(&self, session: String, pid: Option<u32>) -> Box<dyn Lease> {
        Box::new(ByHelper {
            platform: self.platform.clone(),
            helper: self.helper.clone(),
            session,
            pid,
        })
    }

    async fn start_directly(&self, session: &str) -> Result<Box<dyn Lease>, LaunchError> {
        let mut command = Command::new(&self.core);
        command
            .arg(&self.address)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped());
        #[cfg(windows)]
        command.creation_flags(CREATE_NO_WINDOW);
        let failed = |error: io::Error| LaunchError::Spawn {
            message: error.to_string(),
            os_error: error.raw_os_error(),
        };
        let mut child = command.spawn().map_err(failed)?;
        let pid = child.id();
        if let Some(errors) = child.stderr.take() {
            let platform = self.platform.clone();
            tokio::spawn(async move {
                let mut lines = BufReader::new(errors).split(b'\n');
                while let Ok(Some(line)) = lines.next_segment().await {
                    platform.log(String::from_utf8_lossy(&line).trim_end());
                }
            });
        }
        // One that ended before it read this is noticed by its end.
        if let Some(mut input) = child.stdin.take() {
            let _ = input.write_all(format!("{session}\n").as_bytes()).await;
        }
        let platform = self.platform.clone();
        Ok(Box::new(Direct {
            platform,
            child,
            pid,
        }))
    }
}

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

struct Direct<P> {
    platform: Arc<P>,
    child: Child,
    pid: Option<u32>,
}

impl<P: Platform> Lease for Direct<P> {
    fn owner(&self) -> Owner {
        Owner::Direct
    }

    fn pid(&self) -> Option<u32> {
        self.pid
    }

    fn stop(&mut self, within: Duration, force: bool) -> Boxed<'_, Result<bool, LaunchError>> {
        Box::pin(async move {
            if matches!(self.child.try_wait(), Ok(None)) {
                #[cfg(unix)]
                if !force {
                    self.terminate();
                }
                if force || cfg!(windows) {
                    let _ = self.child.start_kill();
                }
            }
            let (ended, how) = match timeout(within, self.child.wait()).await {
                Ok(Ok(status)) => (true, format!("ended: {status}")),
                Ok(Err(error)) if was_told_to_another(&error) => (true, "ended".into()),
                Ok(Err(error)) => (false, format!("cannot be waited for: {error}")),
                Err(_) => return Ok(false),
            };
            let pid = self.pid.unwrap_or_default();
            self.platform.log(&format!("Core {pid} {how}"));
            Ok(ended)
        })
    }
}

pub(super) fn was_told_to_another(error: &io::Error) -> bool {
    #[cfg(unix)]
    return error.raw_os_error() == Some(libc::ECHILD);
    #[cfg(windows)]
    {
        let _ = error;
        false
    }
}

#[cfg(unix)]
impl<P> Direct<P> {
    fn terminate(&self) {
        let Some(pid) = self.child.id() else {
            return;
        };
        // SAFETY: `kill` takes no pointers.
        unsafe { libc::kill(pid as libc::pid_t, libc::SIGTERM) };
    }
}

struct ByHelper<P> {
    platform: Arc<P>,
    helper: Arc<Helper<P>>,
    session: String,
    pid: Option<u32>,
}

impl<P: Platform> Lease for ByHelper<P> {
    fn owner(&self) -> Owner {
        Owner::Helper
    }

    fn pid(&self) -> Option<u32> {
        self.pid
    }

    /// The Helper has its own limits and kills what does not end by itself.
    fn stop(&mut self, within: Duration, _: bool) -> Boxed<'_, Result<bool, LaunchError>> {
        Box::pin(async move {
            let error = match timeout(within, self.helper.stop(&self.session)).await {
                Ok(Ok(())) => return Ok(true),
                Ok(Err(error)) => Some(error),
                Err(_) => None,
            };
            // A Helper that died took its Core with it.
            let ended = match (&error, self.pid) {
                (Some(HelperError::Refused { .. } | HelperError::Unexpected(_)), _) => false,
                (_, Some(pid)) => !self.platform.is_alive(pid).await,
                (error, None) => matches!(error, Some(HelperError::Absent(_))),
            };
            match error {
                Some(error) if !ended => Err(LaunchError::Helper(error)),
                _ => Ok(ended),
            }
        })
    }
}

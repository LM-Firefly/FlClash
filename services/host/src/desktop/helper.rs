use std::fmt;
use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use http_body_util::{BodyExt, Full};
use hyper::body::Bytes;
use hyper::client::conn::http1;
use hyper::{Method, Request, StatusCode};
use hyper_util::rt::TokioIo;
use serde::Deserialize;
use serde_json::{json, Value as Json};
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::time::{sleep_until, timeout, timeout_at, Instant};

use super::platform::{Places, Platform};

/// The Helper's protocol; it is versioned apart on Windows.
const PROTOCOL: &str = if cfg!(windows) {
    env!("HELPER_PROTOCOL_WINDOWS")
} else {
    env!("HELPER_PROTOCOL_LINUX")
};
const PROTOCOL_HEADER: &str = env!("HELPER_PROTOCOL_HEADER");

const DIAL_WITHIN: Duration = Duration::from_millis(300);
const PING_WITHIN: Duration = Duration::from_secs(2);
const PING_EVERY: Duration = Duration::from_secs(1);
/// How long a Helper that was just installed or started may take.
pub(super) const READY_WITHIN: Duration = Duration::from_secs(6);
/// The Helper hashes the Core first, and Windows may look it up online.
const START_WITHIN: Duration = Duration::from_secs(15);
/// The Core may take a while to take its TUN down before it is killed.
const STOP_WITHIN: Duration = Duration::from_secs(6);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Readiness {
    Ready,
    NotReady,
    /// This build does not say which Core it came with, so no Helper is asked.
    NoManifest,
}

#[derive(Clone, Debug)]
pub(crate) enum HelperError {
    /// Nothing listens where it does, so it does not run.
    Absent(String),
    /// No answer, so what became of the call is not known.
    Unreachable(String),
    Refused {
        code: String,
        message: String,
        details: Json,
    },
    Unexpected(String),
}

impl fmt::Display for HelperError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            HelperError::Absent(error) => write!(f, "the Helper does not run: {error}"),
            HelperError::Unreachable(error) => write!(f, "the Helper did not answer: {error}"),
            HelperError::Refused { code, message, .. } => write!(f, "{code}: {message}"),
            HelperError::Unexpected(answer) => write!(f, "the Helper answered {answer}"),
        }
    }
}

struct Answer {
    status: StatusCode,
    protocol: Option<String>,
    body: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Started {
    session_id: String,
    pid: u32,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Stopped {
    session_id: String,
    stopped: bool,
    reason: Option<String>,
}

#[derive(Deserialize)]
struct Refusal {
    code: Option<String>,
    message: Option<String>,
    #[serde(default)]
    details: Json,
    /// What a refused `/stop` says instead.
    reason: Option<String>,
}

/// The service that runs the Core as an administrator.
pub(crate) struct Helper<P> {
    platform: Arc<P>,
    places: Places,
    hash: OnceLock<String>,
}

impl<P: Platform> Helper<P> {
    pub fn new(platform: Arc<P>, places: Places) -> Self {
        Helper {
            platform,
            places,
            hash: OnceLock::new(),
        }
    }

    pub async fn readiness(&self) -> Readiness {
        let (readiness, problem) = self.look().await;
        if let Some(problem) = problem {
            self.platform
                .log(&format!("the Helper is not ready: {problem}"));
        }
        readiness
    }

    /// Whether it is ready before `within` is over.
    pub async fn wait(&self, within: Duration) -> bool {
        let end = Instant::now() + within;
        while Instant::now() < end {
            let next = (Instant::now() + PING_EVERY).min(end);
            match timeout_at(end, self.look()).await {
                Ok((Readiness::Ready, _)) => return true,
                Ok(_) => sleep_until(next).await,
                Err(_) => return false,
            }
        }
        false
    }

    async fn look(&self) -> (Readiness, Option<String>) {
        let Some(hash) = self.core_hash() else {
            let problem = "this build does not say which Core it came with";
            return (Readiness::NoManifest, Some(problem.into()));
        };
        let path = format!("/ping?coreSha256={hash}");
        let answer = self.ask(Method::GET, &path, None, DIAL_WITHIN);
        let problem = match timeout(PING_WITHIN, answer).await {
            Ok(Ok(answer)) => self.problem(answer).await,
            Ok(Err((_, error))) => Some(error.to_string()),
            Err(_) => Some("no answer in time".into()),
        };
        match problem {
            None => (Readiness::Ready, None),
            problem => (Readiness::NotReady, problem),
        }
    }

    async fn problem(&self, answer: Answer) -> Option<String> {
        let Answer {
            status,
            protocol,
            body,
        } = answer;
        if status != StatusCode::OK {
            return Some(format!("{status}, protocol {protocol:?}: {body}"));
        }
        if protocol.as_deref() != Some(PROTOCOL) {
            return Some(format!("it speaks protocol {protocol:?}"));
        }
        let running = PathBuf::from(body.trim());
        if !is_same_path(&running, &self.places.installed_helper) {
            return Some(format!("it runs from {}", running.display()));
        }
        // Only Windows runs a copy, which an update of the app leaves behind.
        let packaged = self.places.packaged_helper.clone();
        if packaged == self.places.installed_helper {
            return None;
        }
        let same = tokio::task::spawn_blocking(move || is_same_file(&packaged, &running));
        let same = matches!(same.await, Ok(Ok(true)));
        (!same).then(|| "it is not the one this build came with".into())
    }

    /// Starts the Core as `session` and answers its process id.
    pub async fn start(&self, address: &str, session: &str) -> Result<u32, HelperError> {
        let call = json!({"address": address, "sessionId": session});
        let answer = self.command("/start", call, START_WITHIN).await?;
        match serde_json::from_str::<Started>(&answer) {
            Ok(started) if started.session_id == session && started.pid > 0 => Ok(started.pid),
            _ => Err(HelperError::Unexpected(answer)),
        }
    }

    /// Returns once the Core of `session` is gone, also when it already was.
    pub async fn stop(&self, session: &str) -> Result<(), HelperError> {
        let call = json!({"sessionId": session});
        let answer = match self.command("/stop", call, STOP_WITHIN).await {
            // It runs another's, and it ends the one it has before the next.
            Err(HelperError::Refused { code, .. }) if code == "sessionMismatch" => return Ok(()),
            answer => answer?,
        };
        match serde_json::from_str::<Stopped>(&answer) {
            Ok(done)
                if done.session_id == session
                    && match done.reason.as_deref() {
                        None => done.stopped,
                        Some(reason) => !done.stopped && reason == "notRunning",
                    } =>
            {
                Ok(())
            }
            _ => Err(HelperError::Unexpected(answer)),
        }
    }

    async fn command(
        &self,
        path: &str,
        call: Json,
        within: Duration,
    ) -> Result<String, HelperError> {
        // Windows takes seconds to say that nothing listens.
        let answer = timeout(within, self.ask(Method::POST, path, Some(call), within)).await;
        let answer = answer.unwrap_or_else(|_| Err((Reached::Maybe, ErrorKind::TimedOut.into())));
        let Answer { status, body, .. } = answer.map_err(|(reached, error)| match reached {
            Reached::Nobody => HelperError::Absent(error.to_string()),
            Reached::Maybe => HelperError::Unreachable(error.to_string()),
        })?;
        if status == StatusCode::OK {
            return Ok(body);
        }
        Err(match serde_json::from_str(&body) {
            Ok(Refusal {
                code: Some(code),
                message: Some(message),
                details,
                ..
            }) => HelperError::Refused {
                code,
                message,
                details,
            },
            Ok(Refusal {
                reason: Some(code), ..
            }) if status == StatusCode::CONFLICT => HelperError::Refused {
                code,
                message: "not the Core it runs".into(),
                details: Json::Null,
            },
            _ => HelperError::Unexpected(format!("{status}: {body}")),
        })
    }

    async fn ask(
        &self,
        method: Method,
        path: &str,
        call: Option<Json>,
        dial_within: Duration,
    ) -> Result<Answer, (Reached, io::Error)> {
        let stream = timeout(dial_within, self.platform.dial_helper()).await;
        let stream = stream.unwrap_or_else(|_| Err(ErrorKind::TimedOut.into()));
        let stream = stream.map_err(|error| match error.kind() {
            ErrorKind::ConnectionRefused | ErrorKind::NotFound => (Reached::Nobody, error),
            _ => (Reached::Maybe, error),
        })?;
        let answer = exchange(stream, method, path, call).await;
        answer.map_err(|error| (Reached::Maybe, error))
    }

    pub fn has_manifest(&self) -> bool {
        self.core_hash().is_some()
    }

    /// Read again until it is there, and then kept.
    fn core_hash(&self) -> Option<&str> {
        if self.hash.get().is_none() {
            if let Some(hash) = read_hash(&self.places.core_manifest) {
                let _ = self.hash.set(hash);
            }
        }
        self.hash.get().map(String::as_str)
    }
}

enum Reached {
    Nobody,
    Maybe,
}

async fn exchange(
    stream: impl AsyncRead + AsyncWrite + Send + Unpin + 'static,
    method: Method,
    path: &str,
    call: Option<Json>,
) -> io::Result<Answer> {
    let (mut sender, connection) = http1::handshake(TokioIo::new(stream))
        .await
        .map_err(io::Error::other)?;
    let request = Request::builder()
        .method(method)
        .uri(path)
        .header("host", "localhost")
        .header("content-type", "application/json")
        .body(Full::new(Bytes::from(
            call.map(|call| call.to_string()).unwrap_or_default(),
        )))
        .map_err(io::Error::other)?;
    let answering = async {
        let answer = sender.send_request(request).await?;
        let status = answer.status();
        let protocol = answer.headers().get(PROTOCOL_HEADER);
        let protocol = protocol.and_then(|value| Some(value.to_str().ok()?.to_owned()));
        let body = answer.into_body().collect().await?.to_bytes();
        Ok::<_, hyper::Error>(Answer {
            status,
            protocol,
            body: String::from_utf8_lossy(&body).into_owned(),
        })
    };
    let mut answering = std::pin::pin!(answering);
    tokio::select! {
        answer = &mut answering => answer,
        // The connection may end with the answer already read from it.
        _ = connection => answering.await,
    }
    .map_err(io::Error::other)
}

fn read_hash(manifest: &Path) -> Option<String> {
    let manifest: Json = serde_json::from_str(&std::fs::read_to_string(manifest).ok()?).ok()?;
    let hash = manifest["coreSha256"].as_str()?;
    let is_hex = |byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f');
    (hash.len() == 64 && hash.bytes().all(is_hex)).then(|| hash.to_owned())
}

pub(super) fn is_same_path(left: &Path, right: &Path) -> bool {
    if !cfg!(windows) {
        return left.components().eq(right.components());
    }
    let plain = |path: &Path| path.to_string_lossy().replace('/', "\\").to_lowercase();
    plain(left) == plain(right)
}

fn is_same_file(left: &Path, right: &Path) -> io::Result<bool> {
    let length = |path: &Path| Ok::<_, io::Error>(std::fs::metadata(path)?.len());
    Ok(length(left)? == length(right)? && std::fs::read(left)? == std::fs::read(right)?)
}

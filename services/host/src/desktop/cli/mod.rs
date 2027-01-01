#[cfg(unix)]
mod link;
#[cfg(any(windows, test))]
#[cfg_attr(not(windows), allow(dead_code))]
mod path;
#[cfg(windows)]
mod windows;

#[cfg(test)]
mod tests;

use std::path::Path;

use concord_proto::ApiError;
use serde::Serialize;

use super::platform::Platform;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
#[serde(rename_all = "snake_case")]
pub(crate) enum CliState {
    Absent,
    /// By the package, which also takes it away.
    Packaged,
    Installed,
    /// By another program, which on Windows is not looked for.
    #[cfg_attr(windows, allow(dead_code))]
    Taken,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct CliInstall {
    pub state: CliState,
    pub path: String,
    /// The session's PATH lacks that directory, though a shell may add it.
    pub unlisted: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum CliStep {
    Check,
    Install,
    Remove,
}

pub(crate) async fn take<P: Platform>(
    platform: &P,
    programs: &Path,
    step: CliStep,
) -> Result<CliInstall, ApiError> {
    #[cfg(unix)]
    return link::Link::of(programs)?.take(platform, step).await;
    #[cfg(windows)]
    {
        let _ = platform;
        let programs = programs.to_owned();
        let taken = tokio::task::spawn_blocking(move || windows::take(&programs, step)).await;
        let taken = taken.map_err(|error| ApiError::internal(error.to_string()))?;
        taken.map_err(|error| failed(error.to_string()))
    }
}

fn failed(why: impl Into<String>) -> ApiError {
    ApiError::rejected_because("cli_failed", why)
}

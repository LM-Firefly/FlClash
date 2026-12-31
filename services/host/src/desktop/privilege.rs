use std::io;
use std::path::Path;
use std::time::Duration;

use super::helper::{Helper, Readiness, READY_WITHIN};
use super::platform::{Means, Output, Places, Platform, Unix};
use crate::passwords::Password;

/// What asking for the rights a TUN needs came to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Authorized {
    Already,
    /// The user agreed, so a Core started from now on has them.
    Now,
    Refused,
    /// The data directory is not this user's, which the Helper's Core refuses.
    NotOwnData,
    /// This build does not say which Core it came with, so it is damaged.
    NoManifest,
}

const STARTED_WITHIN: Duration = Duration::from_secs(30);

/// Asks the user for whatever a Core started from now on needs for a TUN.
pub(crate) async fn authorize<P: Platform>(
    platform: &P,
    places: &Places,
    helper: &Helper<P>,
) -> io::Result<Authorized> {
    let unix = match platform.means() {
        Means::Helper => return Ok(install_helper(platform, places, helper).await),
        Means::Setuid(unix) => unix,
        Means::Direct { elevated: true } => return Ok(Authorized::Already),
        Means::Direct { elevated: false } => return Ok(Authorized::NotOwnData),
        Means::Unavailable => {
            platform.log("an AppImage cannot give its Core the rights a TUN needs");
            return Ok(Authorized::Refused);
        }
    };
    if is_setuid(platform, &places.core, unix).await? {
        return Ok(Authorized::Already);
    }
    let core = quoted(&places.core);
    let agreed = match unix {
        Unix::MacOs => {
            let groups = platform.run("id", &["-Gn"], None).await?;
            if !groups
                .stdout
                .split_whitespace()
                .any(|group| group == "admin")
            {
                platform.log("a TUN needs an administrator's account");
                return Ok(Authorized::Refused);
            }
            let script = apple_script(&macos_shell(&core));
            let done = platform.run("osascript", &["-e", &script], None).await?;
            may_be_done("osascript", platform, &done)
        }
        Unix::Linux => elevate(platform, &["/bin/sh", "-c", &linux_shell(&core)]).await,
    };
    Ok(
        match agreed && is_setuid(platform, &places.core, unix).await? {
            true => Authorized::Now,
            false => Authorized::Refused,
        },
    )
}

/// Whether `authorize` would find the rights there without asking.
pub(crate) async fn is_authorized<P: Platform>(
    platform: &P,
    places: &Places,
    helper: &Helper<P>,
) -> bool {
    match platform.means() {
        Means::Helper => helper.readiness().await == Readiness::Ready,
        Means::Setuid(unix) => is_setuid(platform, &places.core, unix)
            .await
            .unwrap_or(false),
        Means::Direct { elevated } => elevated,
        Means::Unavailable => false,
    }
}

async fn is_setuid<P: Platform>(platform: &P, core: &Path, unix: Unix) -> io::Result<bool> {
    let core = core.to_string_lossy();
    let (arguments, owner) = match unix {
        Unix::MacOs => (["-f", "%Su:%Sg %Sp", &core], "root:admin"),
        Unix::Linux => (["-c", "%U:%G %A", &core], "root:"),
    };
    let found = platform.run("stat", &arguments, None).await?;
    Ok(runs_as_root(&found.stdout, owner))
}

/// One that others may start too, as older builds made it, does not count.
fn runs_as_root(found: &str, owner: &str) -> bool {
    let found = found.trim();
    let mode = found.split_whitespace().last().unwrap_or_default();
    let mode = mode.as_bytes();
    found.starts_with(owner)
        && mode.len() >= 10
        && mode[3] == b's'
        && !matches!(mode[9], b'x' | b't')
}

pub(super) fn quoted(path: &Path) -> String {
    format!("'{}'", path.to_string_lossy().replace('\'', r"'\''"))
}

fn macos_shell(core: &str) -> String {
    format!("[ -f {core} ] && [ ! -L {core} ] && chown -h root:admin {core} && chmod 4750 {core}")
}

pub(super) fn apple_script(shell: &str) -> String {
    let shell = shell.replace('\\', r"\\").replace('"', "\\\"");
    format!("do shell script \"{shell}\" with administrator privileges")
}

fn linux_shell(core: &str) -> String {
    format!(
        "group=$(id -g \"${{PKEXEC_UID:-$SUDO_UID}}\") && [ -f {core} ] && [ ! -L {core} ] && \
         chown -h \"root:$group\" {core} && chmod 4750 {core}"
    )
}

/// `pkexec` answers this when it has nobody to ask with, as without a polkit
/// agent, but 126 when the user declined.
const NOBODY_TO_ASK: i32 = 127;

/// True also where it is not known, so the caller looks at what it was to do.
pub(super) async fn elevate<P: Platform>(platform: &P, command: &[&str]) -> bool {
    match platform.run("pkexec", command, None).await {
        Ok(done) if done.code != Some(NOBODY_TO_ASK) => {
            return may_be_done("pkexec", platform, &done);
        }
        Ok(done) => platform.log(&format!("pkexec: {}", done.stderr.trim())),
        Err(error) => platform.log(&format!("pkexec: {error}")),
    }
    match sudo(platform, command).await {
        Ok(done) => done,
        Err(error) => {
            platform.log(&format!("sudo: {error}"));
            false
        }
    }
}

fn may_be_done<P: Platform>(program: &str, platform: &P, done: &Output) -> bool {
    let may = matches!(done.code, Some(0) | None);
    if !may {
        platform.log(&format!(
            "{program}: {:?} {}",
            done.code,
            done.stderr.trim()
        ));
    }
    may
}

async fn sudo<P: Platform>(platform: &P, command: &[&str]) -> io::Result<bool> {
    let quiet = [&["-n", "--"], command].concat();
    let done = platform.run("sudo", &quiet, None).await?;
    if done.code == Some(0) {
        return Ok(true);
    }
    if platform.run("sudo", &["-n", "true"], None).await?.code == Some(0) {
        return Ok(may_be_done("sudo", platform, &done));
    }
    let Some(password) = platform.ask_sudo_password().await else {
        return Ok(false);
    };
    let asking = [&["-S", "-p", "", "--"], command].concat();
    // Never grown, which would leave a copy behind.
    let mut line = Password::new(String::with_capacity(password.len() + 1));
    line.push_str(&password);
    line.push('\n');
    let done = platform.run("sudo", &asking, Some(&line)).await?;
    Ok(may_be_done("sudo", platform, &done))
}

async fn install_helper<P: Platform>(
    platform: &P,
    places: &Places,
    helper: &Helper<P>,
) -> Authorized {
    // A session that starts by itself can come before the services do.
    if platform.services_starting().await && helper.wait(STARTED_WITHIN).await {
        return Authorized::Now;
    }
    match helper.readiness().await {
        Readiness::Ready => return Authorized::Already,
        Readiness::NoManifest => return Authorized::NoManifest,
        Readiness::NotReady => {}
    }
    let is_launched = if cfg!(windows) {
        platform.install_windows_helper().await
    } else {
        let program = places.packaged_helper.to_string_lossy();
        elevate(platform, &[&program, "install"]).await
    };
    if is_launched && helper.wait(READY_WITHIN).await {
        return Authorized::Now;
    }
    platform.log("the Helper was not installed");
    Authorized::Refused
}

use std::ffi::{CString, OsStr};
use std::fs::{self, File};
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::Arc;

use futures_util::future::{BoxFuture, FutureExt};
use tokio::process::Command;

use super::{Replaces, Update};
use crate::desktop::{Output, Platform};

const OPENER: &str = "/usr/bin/open";
/// Tenths of a second the app has to end in.
const TICKS: &str = "300";
pub(super) const SWAP: &str = include_str!("swap.sh");

pub(crate) struct Bundle<P> {
    platform: Arc<P>,
    bundle: PathBuf,
}

impl<P: Platform> Bundle<P> {
    pub fn of(platform: Arc<P>, app: &Path) -> Option<Self> {
        let programs = app.parent()?;
        let contents = programs.parent()?;
        let bundle = contents.parent()?;
        let is_bundle =
            programs.ends_with("Contents/MacOS") && bundle.extension() == Some(OsStr::new("app"));
        is_bundle.then(|| Bundle {
            platform,
            bundle: bundle.to_owned(),
        })
    }
}

impl<P: Platform> Replaces for Bundle<P> {
    /// Not the one a standard user has in `/Applications`, on a mounted image or
    /// moved by the system to a place of its own.
    fn can_replace(&self) -> bool {
        let is_writable = |path: &Path| {
            let path = CString::new(path.as_os_str().as_bytes());
            // SAFETY: the path is NUL-terminated and outlives the call.
            path.is_ok_and(|path| unsafe { libc::access(path.as_ptr(), libc::W_OK) } == 0)
        };
        is_writable(&self.bundle) && self.bundle.parent().is_some_and(is_writable)
    }

    fn unpack(&self, file: PathBuf) -> BoxFuture<'static, Result<PathBuf, String>> {
        unpack(self.platform.clone(), self.bundle.clone(), file).boxed()
    }

    fn install(&self, update: Update) -> BoxFuture<'static, Result<(), String>> {
        let started = start(&self.bundle, &update, OPENER);
        async { started.map_err(|error| error.to_string()) }.boxed()
    }
}

pub(super) async fn unpack<P: Platform>(
    platform: Arc<P>,
    bundle: PathBuf,
    image: PathBuf,
) -> Result<PathBuf, String> {
    let written = |error: io::Error| error.to_string();
    let mount = image.with_file_name("mount");
    let staged = image.with_file_name(bundle.file_name().unwrap_or_default());
    fs::create_dir_all(&mount).map_err(written)?;
    let (from, at, to) = (text(&image), text(&mount), text(&staged));
    let attach = [
        "attach",
        &from,
        "-nobrowse",
        "-readonly",
        "-noautoopen",
        "-mountpoint",
        &at,
    ];
    run(&*platform, "hdiutil", &attach).await?;
    let copied = async {
        let entries = fs::read_dir(&mount).map_err(written)?;
        let entries = entries.flatten().map(|entry| entry.path());
        let apps: Vec<_> = entries
            .filter(|path| path.extension() == Some(OsStr::new("app")))
            .collect();
        match &apps[..] {
            [app] => run(&*platform, "ditto", &[&text(app), &to]).await,
            _ => Err(format!("the image holds {} apps, not one", apps.len())),
        }
    };
    let copied = copied.await;
    let detached = run(&*platform, "hdiutil", &["detach", &at, "-force"]).await;
    copied?;
    if let Err(error) = detached {
        platform.log(&error);
    }
    fs::remove_file(&image).map_err(written)?;
    let (own, new) = (
        id(&*platform, &bundle).await?,
        id(&*platform, &staged).await?,
    );
    if own != new {
        return Err(format!("the update is {new}, not {own}"));
    }
    run(
        &*platform,
        "codesign",
        &["--verify", "--deep", "--strict", &to],
    )
    .await?;
    run(&*platform, "xattr", &["-dr", "com.apple.quarantine", &to]).await?;
    Ok(staged)
}

async fn id<P: Platform>(platform: &P, app: &Path) -> Result<String, String> {
    let list = text(&app.join("Contents/Info.plist"));
    let extract = ["-extract", "CFBundleIdentifier", "raw", "-o", "-", &list];
    let told = run(platform, "plutil", &extract).await?;
    Ok(told.stdout.trim().to_owned())
}

async fn run<P: Platform>(
    platform: &P,
    program: &str,
    arguments: &[&str],
) -> Result<Output, String> {
    let ended = platform.run(program, arguments, None).await;
    let ended = ended.map_err(|error| format!("{program}: {error}"))?;
    match ended.code {
        Some(0) => Ok(ended),
        code => {
            let (what, why) = (arguments[0], ended.stderr.trim());
            Err(format!("{program} {what} ended with {code:?}: {why}"))
        }
    }
}

/// The script goes on without this process, which may end with the app.
pub(super) fn start(bundle: &Path, update: &Update, opener: &str) -> io::Result<()> {
    // The system may refuse what `access` allows, and is to do so before the app ends.
    let probe = bundle.join("Contents/.update-check");
    File::create(&probe)?;
    fs::remove_file(probe)?;
    let mut script = Command::new("/bin/sh");
    script
        .args(["-c", SWAP, "flclash-update"])
        .arg(update.pid.to_string())
        .args([bundle, &update.file, &update.failure])
        .args([&update.tag, opener, TICKS])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    // SAFETY: `setsid` may be called between `fork` and `exec`.
    unsafe {
        script.pre_exec(|| match libc::setsid() {
            -1 => Err(io::Error::last_os_error()),
            _ => Ok(()),
        })
    };
    script.spawn().map(drop)
}

fn text(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

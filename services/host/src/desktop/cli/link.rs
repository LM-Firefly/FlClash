use std::io::ErrorKind;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::{fs, io};

use concord_proto::ApiError;

use super::{failed, CliInstall, CliState, CliStep};
#[cfg(target_os = "linux")]
use crate::desktop::autostart::started;
use crate::desktop::platform::Platform;
use crate::desktop::privilege::{apple_script, quoted};

/// How `osascript` tells that the user cancelled.
const CANCELLED: &str = "(-128)";

pub(super) struct Link {
    /// The program itself.
    pub program: PathBuf,
    /// What the link is to name: an AppImage is mounted elsewhere each time, and runs the program
    /// when it is called by its name.
    pub target: PathBuf,
    pub path: PathBuf,
    pub packaged: Option<PathBuf>,
    pub unlisted: bool,
}

impl Link {
    #[cfg(target_os = "macos")]
    pub fn of(programs: &Path) -> Result<Self, ApiError> {
        let program = programs.with_file_name("Helpers/flc");
        Ok(Link {
            target: program.clone(),
            program,
            path: "/usr/local/bin/flc".into(),
            packaged: None,
            // Shells there take it from `/etc/paths`, and an app does not.
            unlisted: false,
        })
    }

    #[cfg(target_os = "linux")]
    pub fn of(programs: &Path) -> Result<Self, ApiError> {
        let home = std::env::var_os("HOME").filter(|home| !home.is_empty());
        let home = home.ok_or_else(|| failed("HOME is not set"))?;
        let directory = Path::new(&home).join(".local/bin");
        let program = programs.join("bin/flc");
        let listed = std::env::var_os("PATH").unwrap_or_default();
        Ok(Link {
            target: started(&program.to_string_lossy()).into(),
            program,
            path: directory.join("flc"),
            packaged: Some("/usr/bin/flc".into()),
            unlisted: std::env::split_paths(&listed).all(|listed| listed != directory),
        })
    }

    pub async fn take<P: Platform>(
        &self,
        platform: &P,
        step: CliStep,
    ) -> Result<CliInstall, ApiError> {
        let found = self.find()?;
        let (changed, shell) = match (step, found.state) {
            (CliStep::Install, CliState::Absent) => {
                if !self.program.is_file() {
                    return Err(failed(format!("{} is missing", self.program.display())));
                }
                (self.make(), self.making())
            }
            (CliStep::Remove, CliState::Installed) => {
                (fs::remove_file(&self.path), self.removing())
            }
            _ => return Ok(found),
        };
        match changed {
            Err(error)
                if cfg!(target_os = "macos") && error.kind() == ErrorKind::PermissionDenied =>
            {
                self.elevate(platform, &shell, found).await
            }
            Err(error) => Err(failed(format!("{}: {error}", self.path.display()))),
            Ok(()) => self.find(),
        }
    }

    async fn elevate<P: Platform>(
        &self,
        platform: &P,
        shell: &str,
        before: CliInstall,
    ) -> Result<CliInstall, ApiError> {
        let script = apple_script(shell);
        let done = platform.run("osascript", &["-e", &script], None).await;
        let done = done.map_err(|error| failed(format!("osascript: {error}")))?;
        let after = self.find()?;
        if after.state != before.state || done.stderr.contains(CANCELLED) {
            return Ok(after);
        }
        platform.log(&format!(
            "osascript: {:?} {}",
            done.code,
            done.stderr.trim()
        ));
        Err(failed(match done.stderr.trim() {
            "" => "the system did not make the change",
            why => why,
        }))
    }

    pub fn find(&self) -> Result<CliInstall, ApiError> {
        let is_own = |path: &Path| {
            let found = fs::canonicalize(path);
            found.is_ok_and(|found| fs::canonicalize(&self.program).is_ok_and(|own| own == found))
        };
        if let Some(path) = self.packaged.as_deref().filter(|path| is_own(path)) {
            return Ok(CliInstall {
                state: CliState::Packaged,
                path: path.to_string_lossy().into_owned(),
                unlisted: false,
            });
        }
        let state = match fs::read_link(&self.path) {
            Ok(target) if target == self.target || is_own(&self.path) => CliState::Installed,
            Ok(target) if is_of_an_app(&target) => CliState::Absent,
            Ok(_) => CliState::Taken,
            // That is no link.
            Err(error) if error.kind() == ErrorKind::InvalidInput => CliState::Taken,
            Err(error) if error.kind() == ErrorKind::NotFound => CliState::Absent,
            Err(error) => return Err(failed(format!("{}: {error}", self.path.display()))),
        };
        Ok(CliInstall {
            state,
            path: self.path.to_string_lossy().into_owned(),
            unlisted: self.unlisted,
        })
    }

    fn make(&self) -> io::Result<()> {
        if let Some(directory) = self.path.parent() {
            fs::create_dir_all(directory)?;
        }
        match fs::remove_file(&self.path) {
            Err(error) if error.kind() != ErrorKind::NotFound => Err(error),
            _ => symlink(&self.target, &self.path),
        }
    }

    fn making(&self) -> String {
        let directory = quoted(self.path.parent().unwrap_or(Path::new("/")));
        let (target, path) = (quoted(&self.target), quoted(&self.path));
        format!(
            "mkdir -p {directory} && {{ [ -L {path} ] || [ ! -e {path} ]; }} && ln -sfh {target} {path}"
        )
    }

    fn removing(&self) -> String {
        let path = quoted(&self.path);
        format!("[ -L {path} ] && rm {path}")
    }
}

/// Of one that was moved, updated or is another copy.
fn is_of_an_app(target: &Path) -> bool {
    let name = target.file_name().unwrap_or_default().to_string_lossy();
    target.ends_with("FlClash.app/Contents/Helpers/flc")
        || (name.starts_with("FlClash") && name.ends_with(".AppImage"))
}

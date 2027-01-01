use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output};
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use tempfile::TempDir;

use crate::desktop::tests::Fake;
use crate::engine::app_update::macos::{start, unpack, Bundle, SWAP};
use crate::engine::app_update::{Replaces, Update};
use crate::run::tests::core::until;

const ID: &str = "com.follow.clash.rs";
const HOST: &str = "Contents/Library/LoginItems/FlClashHost.app/Contents/MacOS/FlClashHost";

fn app(path: PathBuf, marker: &str) -> PathBuf {
    let contents = path.join("Contents");
    fs::create_dir_all(&contents).unwrap();
    fs::write(contents.join("marker"), marker).unwrap();
    path
}

fn marker(app: &Path) -> Option<String> {
    fs::read_to_string(app.join("Contents/marker")).ok()
}

fn allow(path: &Path, mode: u32) {
    fs::set_permissions(path, fs::Permissions::from_mode(mode)).unwrap();
}

#[test]
fn only_a_bundle_the_user_may_write_is_replaced() {
    let home = tempfile::tempdir().unwrap();
    let folder = home.path().join("Applications");
    let bundle = app(folder.join("FlClash.app"), "old");
    let of = |program: &Path| Bundle::of(Arc::new(Fake::default()), program);
    let own = of(&bundle.join("Contents/MacOS/FlClash")).unwrap();
    assert!(own.can_replace());
    allow(&folder, 0o555);
    assert!(!own.can_replace());
    allow(&folder, 0o755);
    for other in ["/opt/flutter/flutter_tester", "/tmp/Contents/MacOS/FlClash"] {
        assert!(of(Path::new(other)).is_none(), "{other}");
    }
}

/// An image that is mounted already, whose app is copied already.
struct Image {
    home: TempDir,
    bundle: PathBuf,
    file: PathBuf,
}

impl Image {
    fn holding(apps: usize) -> Self {
        let home = tempfile::tempdir().unwrap();
        let bundle = app(home.path().join("FlClash RS.app"), "old");
        let own = home.path().join("update/1");
        for at in 0..apps {
            app(own.join(format!("mount/New {at}.app")), "new");
        }
        fs::create_dir_all(&own).unwrap();
        let file = own.join("FlClash.dmg");
        fs::write(&file, "dmg").unwrap();
        Image { home, bundle, file }
    }

    async fn unpacked(&self, platform: Fake) -> (Result<PathBuf, String>, Vec<String>) {
        let platform = Arc::new(platform);
        let unpacked = unpack(platform.clone(), self.bundle.clone(), self.file.clone()).await;
        let own = self.file.parent().unwrap().to_string_lossy().into_owned();
        let home = self.home.path().to_string_lossy().into_owned();
        let ran = lock(&platform.ran).clone().into_iter();
        let ran = ran.map(|line| line.replace(&own, "$OWN").replace(&home, "$HOME"));
        (unpacked, ran.collect())
    }
}

fn copies() -> Fake {
    Fake::default()
        .answers("hdiutil attach", 0, "")
        .answers("ditto", 0, "")
        .answers("hdiutil detach", 0, "")
}

#[tokio::test]
async fn an_update_is_checked_before_its_quarantine_is_lifted() {
    let image = Image::holding(1);
    let platform = copies()
        .answers("plutil", 0, "com.follow.clash.rs\n")
        .answers("plutil", 0, ID)
        .answers("codesign", 0, "")
        .answers("xattr", 0, "");
    let (unpacked, ran) = image.unpacked(platform).await;
    assert_eq!(
        unpacked.unwrap(),
        image.file.with_file_name("FlClash RS.app")
    );
    assert!(!image.file.exists());
    let plutil = "plutil -extract CFBundleIdentifier raw -o -";
    assert_eq!(
        ran,
        [
            "hdiutil attach $OWN/FlClash.dmg -nobrowse -readonly -noautoopen -mountpoint $OWN/mount",
            "ditto $OWN/mount/New 0.app $OWN/FlClash RS.app",
            "hdiutil detach $OWN/mount -force",
            &format!("{plutil} $HOME/FlClash RS.app/Contents/Info.plist"),
            &format!("{plutil} $OWN/FlClash RS.app/Contents/Info.plist"),
            "codesign --verify --deep --strict $OWN/FlClash RS.app",
            "xattr -dr com.apple.quarantine $OWN/FlClash RS.app",
        ]
    );
}

#[tokio::test]
async fn an_image_with_anything_else_is_refused() {
    let of = |ids: [&str; 2]| {
        copies()
            .answers("plutil", 0, ids[0])
            .answers("plutil", 0, ids[1])
    };
    for (apps, platform, last) in [
        (
            1,
            Fake::default().answers("hdiutil attach", 1, ""),
            "hdiutil attach",
        ),
        (0, copies(), "hdiutil detach"),
        (2, copies(), "hdiutil detach"),
        (1, of([ID, "com.example"]), "plutil"),
        (1, of([ID, ID]).answers("codesign", 1, ""), "codesign"),
    ] {
        let (unpacked, ran) = Image::holding(apps).unpacked(platform).await;
        assert!(unpacked.is_err(), "{last}");
        assert!(ran.last().unwrap().starts_with(last), "{ran:?}");
    }
}

struct Swap {
    home: TempDir,
    folder: PathBuf,
    app: PathBuf,
    staged: PathBuf,
    failure: PathBuf,
    opener: PathBuf,
}

fn program(path: &Path, body: &str) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, format!("#!/bin/sh\n{body}\n")).unwrap();
    allow(path, 0o755);
}

impl Drop for Swap {
    fn drop(&mut self) {
        let _ = Command::new("/bin/chmod")
            .arg("-R")
            .arg("u+w")
            .arg(self.home.path())
            .status();
    }
}

impl Swap {
    fn new() -> Self {
        let home = tempfile::tempdir().unwrap();
        let folder = home.path().join("Applications");
        let opener = home.path().join("open.sh");
        let opened = home.path().join("opened");
        program(
            &opener,
            &format!("printf %s \"$1\" > \"{}\"", opened.display()),
        );
        let app = self::app(folder.join("FlClash RS.app"), "old");
        // Stands in for the background process, which notes what it is asked.
        let asked = home.path().join("asked");
        program(
            &app.join(HOST),
            &format!("printf %s \"$*\" > \"{}\"", asked.display()),
        );
        Swap {
            app,
            staged: self::app(home.path().join("update/FlClash RS.app"), "new"),
            failure: home.path().join("update/install-failed"),
            home,
            folder,
            opener,
        }
    }

    fn refuses_to_move(self, sources: &str) -> Self {
        let body = format!(
            "case \"$1\" in {sources}) echo 'mv: refused' >&2; exit 1 ;; esac\nexec /bin/mv \"$@\""
        );
        program(&self.home.path().join("bin/mv"), &body);
        self
    }

    fn run(&self, pid: u32, ticks: &str) -> Output {
        let path = format!(
            "{}/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            self.home.path().display()
        );
        let mut script = Command::new("/bin/sh");
        script
            .args(["-c", SWAP, "flclash-update"])
            .arg(pid.to_string());
        script.args([&self.app, &self.staged, &self.failure]);
        script
            .arg("v1.0.0")
            .arg(&self.opener)
            .arg(ticks)
            .env("PATH", path);
        script.output().unwrap()
    }

    /// Whether it ended well, for an app that has ended.
    fn swaps(&self) -> bool {
        let mut ended = Command::new("/usr/bin/true").spawn().unwrap();
        ended.wait().unwrap();
        self.run(ended.id(), "300").status.success()
    }

    fn leftovers(&self) -> Vec<PathBuf> {
        let entries = fs::read_dir(&self.folder).unwrap().flatten();
        let hidden = entries.filter(|entry| entry.file_name().to_string_lossy().starts_with('.'));
        hidden.map(|entry| entry.path()).collect()
    }

    fn opened(&self) -> Option<PathBuf> {
        fs::read_to_string(self.home.path().join("opened"))
            .ok()
            .map(PathBuf::from)
    }

    fn why(&self) -> String {
        let told = fs::read_to_string(&self.failure).unwrap();
        told.strip_prefix("v1.0.0\n").unwrap().trim_end().to_owned()
    }

    fn is_unlocked(&self) -> bool {
        !self.failure.with_extension("lock").exists()
    }
}

#[test]
fn the_new_app_takes_the_place_of_the_old_and_is_opened() {
    let swap = Swap::new();
    app(swap.folder.join(".FlClash RS.app.old.1"), "left over");
    app(swap.folder.join(".FlClash RS.app.new.2"), "left over");
    assert!(swap.swaps());
    assert_eq!(marker(&swap.app).unwrap(), "new");
    assert!(swap.leftovers().is_empty() && swap.is_unlocked());
    assert!(!swap.failure.exists());
    assert_eq!(swap.opened().unwrap(), swap.app);
    let asked = fs::read_to_string(swap.home.path().join("asked"));
    assert_eq!(asked.unwrap(), "--quit");

    let swap = Swap::new();
    let stuck = app(swap.folder.join(".FlClash RS.app.old.1"), "stuck");
    allow(&stuck.join("Contents"), 0o555);
    assert!(swap.swaps(), "a leftover that stays is no matter");
    assert_eq!(marker(&swap.app).unwrap(), "new");
}

#[test]
fn the_old_app_is_opened_again_where_it_cannot_be_replaced() {
    let gone = Swap::new();
    fs::remove_dir_all(&gone.staged).unwrap();
    let closed = Swap::new();
    allow(&closed.folder, 0o555);
    let refused = Swap::new().refuses_to_move("*.new.*");
    for (what, swap) in [("gone", gone), ("closed", closed), ("refused", refused)] {
        assert!(!swap.swaps(), "{what}");
        assert_eq!(marker(&swap.app).unwrap(), "old", "{what}");
        assert_eq!(swap.opened().unwrap(), swap.app, "{what}");
        assert!(swap.leftovers().is_empty() && swap.is_unlocked(), "{what}");
        assert!(!swap.why().is_empty(), "{what}");
    }
}

#[test]
fn the_old_app_stays_while_its_background_process_goes_on() {
    let busy = Swap::new();
    program(&busy.app.join(HOST), "echo 'still at work' >&2; exit 1");
    let gone = Swap::new();
    fs::remove_file(gone.app.join(HOST)).unwrap();
    for (swap, reason) in [(busy, ": still at work"), (gone, "FlClashHost")] {
        assert!(!swap.swaps(), "{reason}");
        assert_eq!(marker(&swap.app).unwrap(), "old");
        assert_eq!(swap.opened().unwrap(), swap.app);
        assert!(swap.leftovers().is_empty() && swap.is_unlocked());
        let why = swap.why();
        assert!(why.starts_with("the background process did not exit"));
        assert!(why.contains(reason), "{why}");
    }
}

#[test]
fn an_old_app_that_cannot_come_back_is_told_of() {
    let swap = Swap::new().refuses_to_move("*.new.*|*.old.*");
    assert!(!swap.swaps());
    assert!(!swap.app.exists() && swap.opened().is_none());
    let old = swap
        .leftovers()
        .into_iter()
        .find(|path| marker(path).as_deref() == Some("old"));
    let old = old.unwrap();
    assert!(
        swap.why().contains(&*old.to_string_lossy()),
        "{}",
        swap.why()
    );
    assert!(swap.is_unlocked());
}

struct Running(Child);

impl Drop for Running {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

#[test]
fn an_app_that_does_not_end_is_left_alone() {
    let swap = Swap::new();
    let own = swap.app.join("Contents/MacOS/FlClash RS");
    fs::create_dir_all(own.parent().unwrap()).unwrap();
    // A copy of a system program is killed as it starts; `ps` names a link by its path.
    std::os::unix::fs::symlink("/bin/sleep", &own).unwrap();
    let running = Running(Command::new(&own).arg("30").spawn().unwrap());
    assert!(!swap.run(running.0.id(), "3").status.success());
    assert_eq!(marker(&swap.app).unwrap(), "old");
    assert_eq!(swap.why(), "the app did not exit");
    assert_eq!(swap.opened().unwrap(), swap.app);

    let swap = Swap::new();
    let other = Running(Command::new("/bin/sleep").arg("30").spawn().unwrap());
    assert!(
        swap.run(other.0.id(), "3").status.success(),
        "another has its pid"
    );
    assert_eq!(marker(&swap.app).unwrap(), "new");
}

#[test]
fn a_second_swap_leaves_everything_to_the_first() {
    let swap = Swap::new();
    fs::create_dir_all(swap.failure.with_extension("lock")).unwrap();
    assert!(swap.swaps());
    assert_eq!(marker(&swap.app).unwrap(), "old");
    assert_eq!(marker(&swap.staged).unwrap(), "new");
    assert!(!swap.failure.exists() && swap.opened().is_none());
}

#[tokio::test]
async fn the_swap_is_started_only_where_the_bundle_can_be_written() {
    let swap = Swap::new();
    let update = Update {
        file: swap.staged.clone(),
        tag: "v1.0.0".into(),
        pid: u32::MAX >> 1,
        failure: swap.failure.clone(),
    };
    let contents = swap.app.join("Contents");
    let opener = swap.opener.to_string_lossy();
    allow(&contents, 0o555);
    assert!(start(&swap.app, &update, &opener).is_err());
    allow(&contents, 0o755);
    start(&swap.app, &update, &opener).unwrap();
    until(|| swap.opened().is_some()).await;
    assert_eq!(marker(&swap.app).unwrap(), "new");
    tokio::time::sleep(Duration::from_millis(20)).await;
    assert!(!swap.app.join("Contents/.update-check").exists());
}

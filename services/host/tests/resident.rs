//! The resident as a process, without a Core. On macOS it takes no data and no
//! settings but the own ones of the app it is in, so a test cannot give it any.
#![cfg(any(windows, target_os = "linux"))]

use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

use host::resident::{quit, Fault, Given, Link, Refusal};
use host::{pipe, Home, Sender};
use serde_json::{json, Value as Json};
use tempfile::TempDir;
use tokio::sync::mpsc::{unbounded_channel, UnboundedReceiver};
use tokio::task::JoinHandle;
use tokio::time::{sleep, timeout};

const SOON: Duration = Duration::from_secs(10);

struct Bench {
    home: TempDir,
    programs: TempDir,
}

struct App {
    sender: Sender,
    inbox: UnboundedReceiver<Json>,
    /// Whether the resident quit.
    ended: JoinHandle<bool>,
}

impl Bench {
    fn new() -> Self {
        let programs = tempfile::tempdir().unwrap();
        let place = match cfg!(windows) {
            true => programs.path().join(r"host\FlClash.exe"),
            false => programs.path().join("FlClashHost"),
        };
        fs::create_dir_all(place.parent().unwrap()).unwrap();
        let built = env!("CARGO_BIN_EXE_FlClashHost");
        #[cfg(windows)]
        fs::copy(built, place).unwrap();
        // A copy still open for writing in a child of another test cannot be run.
        #[cfg(unix)]
        std::os::unix::fs::symlink(built, place).unwrap();
        let home = tempfile::tempdir().unwrap();
        Bench { home, programs }
    }

    fn data(&self) -> &Path {
        self.home.path()
    }

    async fn connect(&self, version: &str) -> Result<Link, Refusal> {
        self.given(version).connect(|| ()).await
    }

    async fn open(&self, version: &str) -> App {
        let link = self.connect(version).await.unwrap();
        let (outbox, inbox) = unbounded_channel();
        let (sender, app) = pipe(move |message| {
            outbox
                .send(serde_json::from_slice(&message).unwrap())
                .is_ok()
        });
        let ended = tokio::spawn(link.carry(app));
        let mut app = App {
            sender,
            inbox,
            ended,
        };
        let hello = json!({
            "protocol": {"min": 1, "max": 1},
            "client": {"name": "test", "version": "1"},
        });
        assert_eq!(
            app.call("host.hello", hello).await["result"]["build"],
            version
        );
        app
    }

    fn door(&self) -> PathBuf {
        self.data().join("host.json")
    }

    fn token_of_the_resident(&self) -> Option<Json> {
        let door = fs::read(self.door()).ok()?;
        let mut door: Json = serde_json::from_slice(&door).unwrap();
        Some(door["token"].take())
    }

    #[cfg(unix)]
    fn pid_with_the_lock(&self) -> i32 {
        use std::os::fd::AsRawFd;

        let file = fs::File::open(self.data().join("FlClash.lock")).unwrap();
        // SAFETY: every field may be zero, which is also the whole file.
        let mut whole: libc::flock = unsafe { std::mem::zeroed() };
        whole.l_type = libc::F_RDLCK as _;
        // SAFETY: the descriptor is open, and `whole` outlives the call.
        assert_ne!(
            unsafe { libc::fcntl(file.as_raw_fd(), libc::F_GETLK, &mut whole) },
            -1
        );
        let locked: libc::c_short = libc::F_WRLCK as _;
        assert_eq!(whole.l_type, locked, "nobody has it");
        whole.l_pid
    }

    fn given(&self, version: &str) -> Given {
        let home = Home {
            data: self.data().into(),
            files: self.data().into(),
            cache: self.data().join("cache"),
        };
        let programs = self.programs.path().to_owned();
        let app = programs.join("FlClash");
        Given::new(home, version.into(), app, programs, None)
    }

    async fn gone(&self) {
        let gone = async {
            while self.door().exists() {
                sleep(Duration::from_millis(5)).await;
            }
        };
        timeout(SOON, gone).await.expect("it quits in time");
    }
}

impl App {
    async fn call(&mut self, method: &str, params: Json) -> Json {
        let call = json!({"jsonrpc": "2.0", "id": 1, "method": method, "params": params});
        assert!(self.sender.send(call.to_string().into_bytes()));
        let answer = timeout(SOON, self.inbox.recv()).await;
        answer.expect("an answer in time").expect("an answer")
    }

    async fn hears_it_quit(self) -> bool {
        timeout(SOON, self.ended).await.expect("in time").unwrap()
    }
}

#[tokio::test]
async fn apps_share_one_resident_which_stays_until_it_is_to_quit() {
    let bench = Bench::new();
    let (first, second) = tokio::join!(bench.open("1"), bench.open("1"));
    let token = bench.token_of_the_resident();
    drop(first);
    drop(second);
    sleep(Duration::from_millis(100)).await;
    let mut app = bench.open("1").await;
    assert_eq!(bench.token_of_the_resident(), token);
    let answer = app.call("host.quit", json!({})).await;
    assert_eq!(answer["result"]["result"], json!({"running": false}));
    assert!(app.hears_it_quit().await);
    assert!(!bench.door().exists());

    drop(bench.open("1").await);
    assert_ne!(bench.token_of_the_resident(), token);
    quit(bench.programs.path(), bench.data()).await.unwrap();
    assert!(!bench.door().exists());
    quit(bench.programs.path(), bench.data()).await.unwrap();
}

#[tokio::test]
async fn another_build_takes_over() {
    let bench = Bench::new();
    let app = bench.open("1").await;
    let token = bench.token_of_the_resident();
    let next = bench.open("2").await;
    assert!(app.hears_it_quit().await);
    assert_ne!(bench.token_of_the_resident(), token);
    drop(next);
    quit(bench.programs.path(), bench.data()).await.unwrap();
}

#[tokio::test]
async fn one_that_was_erased_goes_with_its_app() {
    let bench = Bench::new();
    let mut app = bench.open("1").await;
    let answer = app.call("state.erase", json!({})).await;
    assert!(answer["error"].is_null(), "{answer}");
    assert!(!bench.data().join("database.sqlite").exists());
    drop(app);
    bench.gone().await;
}

#[tokio::test]
async fn one_that_cannot_start_says_why() {
    let bench = Bench::new();
    fs::create_dir(bench.data().join("FlClash.lock")).unwrap();
    let refusal = bench.connect("1").await.err().expect("no resident");
    let why = refusal.reason.rsplit("exit").next().unwrap_or_default();
    assert!(why.contains("os error"), "{refusal:?}");
}

#[cfg(unix)]
#[tokio::test]
async fn a_directory_from_before_is_closed_to_other_users() {
    use std::os::unix::fs::PermissionsExt;

    let bench = Bench::new();
    fs::set_permissions(bench.data(), fs::Permissions::from_mode(0o755)).unwrap();
    drop(bench.open("1").await);
    let mode = fs::metadata(bench.data()).unwrap().permissions().mode();
    assert_eq!(mode & 0o777, 0o700);
    quit(bench.programs.path(), bench.data()).await.unwrap();
}

/// Written by an app's shell, this one takes longer than any other start may.
#[cfg(unix)]
#[tokio::test]
async fn one_that_copies_for_long_is_waited_for_and_says_what_went_wrong() {
    use std::os::unix::fs::PermissionsExt;

    let programs = tempfile::tempdir().unwrap();
    let program = programs.path().join("FlClashHost");
    let script = "#!/bin/sh\necho x >> \"$0.starts\"\n\
        for i in 1 2 3 4 5 6 7 8 9 10 11; do echo; sleep 1; done\n\
        printf 'the disk is full'\nexit 5\n";
    fs::write(&program, script).unwrap();
    fs::set_permissions(&program, fs::Permissions::from_mode(0o755)).unwrap();
    let bench = Bench {
        home: tempfile::tempdir().unwrap(),
        programs,
    };
    let mut told = 0;
    let refused = bench.given("1").connect(|| told += 1).await;
    let refusal = refused.err().expect("no resident");
    assert_eq!(refusal.fault, Some(Fault::NotCopied));
    assert_eq!(refusal.reason, "the disk is full");
    assert_eq!(told, 1);
    let starts = program.with_extension("starts");
    assert_eq!(fs::read_to_string(starts).unwrap(), "x\n");
}

/// The data of the system's own FlClash, if there is any, is copied and stays.
#[cfg(windows)]
#[tokio::test]
async fn a_portable_one_keeps_all_beside_its_program_and_others_out() {
    let bench = Bench::new();
    let folder = bench.programs.path().join("portable");
    fs::create_dir(&folder).unwrap();
    let door = folder.join("host.json");
    let stale = json!({
        "address": r"\\.\pipe\flclash-nobody", "token": "0", "build": "1",
        "programs": fs::canonicalize(bench.programs.path()).unwrap(),
    });
    fs::write(&door, stale.to_string()).unwrap();

    let link = bench.connect("1").await.unwrap();
    let [data, cache] = ["user", "cache"].map(|name| folder.join(name));
    assert_eq!(
        link.portable(),
        Some(&host::resident::Directories { data, cache })
    );
    let token = || {
        let door: Json = serde_json::from_slice(&fs::read(&door).unwrap()).unwrap();
        door["token"].clone()
    };
    let first = token();
    drop(link);
    drop(bench.connect("1").await.unwrap());
    assert_eq!(token(), first);
    assert!(!bench.door().exists());
    quit(bench.programs.path(), bench.data()).await.unwrap();
    assert!(!door.exists());
}

#[cfg(windows)]
#[tokio::test]
async fn the_resident_of_an_app_elsewhere_is_not_entered() {
    let (bench, other) = (Bench::new(), Bench::new());
    drop(bench.open("1").await);
    let mut given = other.given("1");
    given.home = bench.given("1").home;
    let refusal = given.connect(|| ()).await.err().expect("it is another's");
    assert_eq!(refusal.fault, Some(Fault::InUse));
    quit(bench.programs.path(), bench.data()).await.unwrap();
}

#[cfg(unix)]
#[tokio::test]
async fn one_that_was_ended_did_not_quit_and_is_started_again() {
    let bench = Bench::new();
    let app = bench.open("1").await;
    let pid = bench.pid_with_the_lock();
    // SAFETY: it is the process this test started.
    unsafe { libc::kill(pid, libc::SIGKILL) };
    assert!(!app.hears_it_quit().await);
    assert!(bench.door().exists());
    drop(bench.open("1").await);
    assert_ne!(bench.pid_with_the_lock(), pid);

    // SAFETY: as above.
    unsafe { libc::kill(bench.pid_with_the_lock(), libc::SIGTERM) };
    bench.gone().await;
}

/// They would take 2 MB for the heap of each thread.
#[cfg(all(target_os = "linux", target_env = "gnu"))]
#[tokio::test]
async fn the_resident_has_no_huge_pages() {
    let bench = Bench::new();
    drop(bench.open("1").await);
    let status = format!("/proc/{}/status", bench.pid_with_the_lock());
    let status = fs::read_to_string(status).unwrap();
    quit(bench.programs.path(), bench.data()).await.unwrap();
    assert!(status.contains("THP_enabled:\t0\n"), "{status}");
}

/// As `RandomAccessFile.lock` does it in the released apps.
#[cfg(unix)]
#[tokio::test]
async fn an_app_that_is_its_own_host_and_the_resident_keep_each_other_out() {
    use std::os::fd::AsRawFd;

    let bench = Bench::new();
    let path = bench.data().join("FlClash.lock");
    let taken = || {
        let file = fs::File::create(&path).unwrap();
        // SAFETY: every field may be zero, which is also the whole file.
        let mut whole: libc::flock = unsafe { std::mem::zeroed() };
        whole.l_type = libc::F_WRLCK as _;
        // SAFETY: the descriptor is open, and `whole` outlives the call.
        let done = unsafe { libc::fcntl(file.as_raw_fd(), libc::F_SETLK, &whole) };
        (done != -1).then_some(file)
    };
    let held = taken().expect("nobody has it");
    let refusal = bench.connect("1").await.err().expect("it is taken");
    assert_eq!(refusal.fault, Some(Fault::InUse));
    assert!(!bench.door().exists());
    drop(held);
    drop(bench.open("1").await);
    assert!(taken().is_none());
    quit(bench.programs.path(), bench.data()).await.unwrap();
    assert!(taken().is_some());
}

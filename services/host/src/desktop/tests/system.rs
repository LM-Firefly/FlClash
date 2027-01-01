use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use concord_ipc::dial;
use futures_util::future::{ready, FutureExt};
#[cfg(target_os = "macos")]
use serde_json::json;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::mpsc::{self, UnboundedReceiver};
use tokio::sync::MutexGuard;
use tokio::time::{timeout, Instant};

use super::shared;
use crate::desktop::helper::{Helper, Readiness};
use crate::desktop::launch::{Launchers, Owner};
use crate::desktop::lifecycle::{Config, Failure, Lifecycle, Timeouts};
use crate::desktop::platform::Platform;
#[cfg(target_os = "macos")]
use crate::desktop::privilege::{authorize, is_authorized, Authorized};
use crate::desktop::{places, System};
use crate::passwords::Passwords;
#[cfg(target_os = "macos")]
use crate::recipe::Core;
use crate::relay::Relay;

const SOON: Duration = Duration::from_secs(5);

fn beside(directory: &Path) -> crate::desktop::Places {
    places(directory, &directory.join("FlClash"))
}

fn system(directory: &Path) -> (Arc<System>, Arc<Mutex<Vec<String>>>) {
    let logged = Arc::<Mutex<Vec<String>>>::default();
    let lines = logged.clone();
    let log = move |line: &str| lock(&lines).push(line.to_owned());
    let nobody = Passwords::new(Arc::default());
    (
        shared(System::new(beside(directory), directory, log, nobody)),
        logged,
    )
}

/// Where one test alone listens.
fn address(directory: &Path) -> String {
    match cfg!(windows) {
        true => crate::desktop::address(),
        false => format!("{}/run/core.sock", directory.display()),
    }
}

#[tokio::test]
async fn an_address_serves_one_session_after_another() {
    let home = tempfile::tempdir().unwrap();
    let (system, address) = (system(home.path()).0, address(home.path()));
    let mut last = None;
    for round in 0..3_u8 {
        // What the last peer never read is still on its way.
        drop(last.take());
        let mut door = system.listen(&address).await.unwrap();
        let mut peer = dial(&address).await.unwrap();
        let (mut stream, pid) = System::accept(&mut door).await.unwrap();
        drop(door);
        if !cfg!(target_os = "macos") {
            assert_eq!(pid, Some(std::process::id()));
        }
        peer.write_all(&[round]).await.unwrap();
        assert_eq!(stream.read_u8().await.unwrap(), round);
        stream.write_all(&[round; 512]).await.unwrap();
        assert_eq!(peer.read_u8().await.unwrap(), round);
        last = Some(stream);
        drop(peer);
    }
}

#[cfg(windows)]
#[tokio::test]
async fn a_name_in_use_is_not_shared() {
    let home = tempfile::tempdir().unwrap();
    let (system, address) = (system(home.path()).0, address(home.path()));
    let _door = system.listen(&address).await.unwrap();
    assert!(system.listen(&address).await.is_err());
}

#[cfg(unix)]
#[tokio::test]
async fn a_program_answers_what_it_wrote_and_how_it_ended() {
    let (system, _) = system(Path::new("/"));
    let script = "read line; echo \"got $line\"; echo oops >&2; exit 3";
    let done = system.run("sh", &["-c", script], Some("this\n")).await;
    let done = done.unwrap();
    assert_eq!(
        (done.code, done.stdout.trim(), done.stderr.trim()),
        (Some(3), "got this", "oops")
    );
    let unread = "x".repeat(1 << 20);
    let done = system.run("true", &[], Some(&unread)).await.unwrap();
    assert_eq!(done.code, Some(0));
    assert!(system.run("no such program", &[], None).await.is_err());
}

#[cfg(all(target_os = "linux", target_env = "gnu"))]
#[tokio::test]
async fn the_app_may_have_the_huge_pages_the_host_goes_without() {
    concord_platform::disable_thp();
    let home = tempfile::tempdir().unwrap();
    let (system, logged) = system(home.path());
    let app = beside(home.path()).app;
    let script =
        "#!/bin/sh\ngrep THP_enabled /proc/self/status > \"$0.new\"\nmv \"$0.new\" \"$0.told\"\n";
    // A child writes it, as what this process has open for writing cannot be run.
    let write = [
        "-c",
        "cat > \"$0\" && chmod +x \"$0\"",
        app.to_str().unwrap(),
    ];
    let written = system.run("sh", &write, Some(script)).await.unwrap();
    assert_eq!(written.code, Some(0), "{}", written.stderr);

    system.start_app();
    let told = async {
        loop {
            if let Ok(told) = std::fs::read_to_string(home.path().join("FlClash.told")) {
                return told;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    };
    let told = timeout(SOON, told).await;
    let told = told.unwrap_or_else(|_| panic!("the app did not run: {:?}", lock(&logged)));
    assert_eq!(told, "THP_enabled:\t1\n");
}

#[cfg(target_os = "macos")]
#[tokio::test]
async fn what_the_host_runs_outlasts_a_logout() {
    let (system, _) = system(Path::new("/"));
    let done = system.run("sh", &["-c", "kill -TERM $$; echo done"], None);
    let done = done.await.unwrap();
    assert_eq!((done.code, done.stdout.trim()), (Some(0), "done"));
}

#[cfg(unix)]
#[tokio::test]
async fn a_process_is_alive_until_it_ended() {
    let (system, _) = system(Path::new("/"));
    assert!(system.is_alive(std::process::id()).await);
    let mut child = std::process::Command::new("sleep").arg("60").spawn();
    let child = child.as_mut().unwrap();
    assert!(system.is_alive(child.id()).await);
    child.kill().unwrap();
    let ended = async {
        while system.is_alive(child.id()).await {
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    };
    timeout(SOON, ended)
        .await
        .expect("it was not waited for yet");
    child.wait().unwrap();
    assert!(!system.is_alive(child.id()).await);
}

#[cfg(windows)]
#[tokio::test]
async fn a_process_is_alive_until_it_ended() {
    let (system, _) = system(Path::new(r"C:\"));
    assert!(system.is_alive(std::process::id()).await);
    assert!(system.is_alive(4).await, "another user's");
    let mut child = std::process::Command::new("ping")
        .args(["-n", "60", "127.0.0.1"])
        .stdout(std::process::Stdio::null())
        .spawn()
        .unwrap();
    assert!(system.is_alive(child.id()).await);
    child.kill().unwrap();
    child.wait().unwrap();
    assert!(!system.is_alive(child.id()).await);
}

const HELLO: &str =
    r#"{"protocol":{"min":1,"max":1},"client":{"name":"FlClash","version":"test"}}"#;

/// `HOST_TEST_APP` is the directory of a built app. The Helper is tried too
/// where the one installed is that app's.
struct Built {
    _turn: MutexGuard<'static, ()>,
    system: Arc<System>,
    logged: Arc<Mutex<Vec<String>>>,
    helper: Arc<Helper<System>>,
    core: PathBuf,
    ways: Vec<bool>,
}

/// A Helper ends the Core it has when it is to start another.
static TURN: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

impl Built {
    async fn find() -> Self {
        let turn = TURN.lock().await;
        let app = std::env::var("HOST_TEST_APP").expect("HOST_TEST_APP");
        let (system, logged) = system(Path::new(&app));
        let places = beside(Path::new(&app));
        let helper = shared(Helper::new(system.clone(), places.clone()));
        let helped = helper.readiness().await == Readiness::Ready;
        eprintln!("the Helper is ready: {helped}");
        Built {
            _turn: turn,
            system,
            logged,
            helper,
            core: places.core,
            ways: [Some(false), helped.then_some(true)]
                .into_iter()
                .flatten()
                .collect(),
        }
    }

    fn open(&self, by_helper: bool) -> (Relay, Lifecycle, UnboundedReceiver<Failure>) {
        let address = crate::desktop::address();
        let (losses, lost) = mpsc::unbounded_channel();
        let (relay, port) = Relay::open();
        let config = Config {
            platform: self.system.clone(),
            launch: Launchers {
                platform: self.system.clone(),
                helper: self.helper.clone(),
                core: self.core.clone(),
                address: address.clone(),
                by_helper,
            },
            port,
            address,
            hello: HELLO.into(),
            check_pid: cfg!(windows),
            timeouts: Timeouts::default(),
            demand: Box::new(|| None),
            leaving: Box::new(|| ready(()).boxed()),
        };
        (relay, Lifecycle::start_worker(config, losses), lost)
    }

    #[cfg(target_os = "macos")]
    async fn open_tun(&self) -> Result<(), String> {
        let home = tempfile::tempdir().unwrap();
        let file = home.path().join("config.yaml");
        std::fs::write(&file, "tun: {auto-route: false}\n").unwrap();
        let (relay, lifecycle, _lost) = self.open(false);
        lifecycle.start().await.unwrap();
        let core = relay.caller().unwrap();
        let mut opened = Ok(());
        for (method, params) in [
            ("core.init", json!({"home": home.path()})),
            ("config.apply", json!({"source": {"whole": {"path": file}}})),
            ("engine.start", json!({})),
            ("tun.start", json!({"source": {"kind": "device"}})),
        ] {
            assert!(opened.is_ok(), "before {method}: {opened:?}");
            let answer = Core::call(&core, method, params).await;
            opened = answer.map(drop).map_err(|error| format!("{error:?}"));
        }
        lifecycle.close().await;
        opened
    }
}

#[tokio::test]
#[ignore = "needs a built app in HOST_TEST_APP"]
async fn a_real_core_starts_restarts_and_ends() {
    let built = Built::find().await;
    let (system, logged) = (&built.system, &built.logged);
    for &by_helper in &built.ways {
        let (_relay, lifecycle, mut lost) = built.open(by_helper);
        let began = Instant::now();
        let mut pids = vec![];
        for restart in [false, true, true] {
            let settled = match restart {
                false => lifecycle.start().await,
                true => lifecycle.restart().await,
            };
            let session = settled.unwrap_or_else(|failure| {
                panic!("{failure}\n{}", lock(logged).join("\n"));
            });
            let session = session.unwrap();
            assert_eq!(session.owner == Owner::Helper, by_helper);
            pids.push(session.pid.unwrap());
            for (index, pid) in pids.iter().enumerate() {
                let alive = system.is_alive(*pid).await;
                assert_eq!(alive, index + 1 == pids.len(), "{pids:?}");
            }
        }
        eprintln!(
            "by the Helper: {by_helper}, {pids:?}, {:?}",
            began.elapsed()
        );
        if !by_helper {
            end_from_outside(*pids.last().unwrap());
            let failure = timeout(SOON, lost.recv()).await.unwrap().unwrap();
            assert_eq!(failure.code, "unexpected_disconnect");
            let settled = lifecycle.start().await.unwrap();
            pids.push(settled.unwrap().pid.unwrap());
        }
        let began = Instant::now();
        lifecycle.close().await;
        assert!(began.elapsed() < Duration::from_millis(2600));
        for pid in pids {
            assert!(!system.is_alive(pid).await, "Core {pid} is left");
        }
    }
    eprintln!("{}", lock(logged).join("\n"));
}

/// Asks an administrator.
#[cfg(target_os = "macos")]
#[tokio::test]
#[ignore = "gives the Core of the built app in HOST_TEST_APP its rights"]
async fn a_core_opens_a_tun_once_it_is_given_its_rights() {
    let built = Built::find().await;
    let places = beside(built.core.parent().unwrap());
    let (system, helper) = (&*built.system, &*built.helper);
    assert!(!is_authorized(system, &places, helper).await);
    assert!(built.open_tun().await.is_err());
    let authorized = authorize(system, &places, helper).await.unwrap();
    let logged = lock(&built.logged).join("\n");
    assert_eq!(authorized, Authorized::Now, "{logged}");
    assert!(is_authorized(system, &places, helper).await);
    built.open_tun().await.unwrap();
    let again = authorize(system, &places, helper).await.unwrap();
    assert_eq!(again, Authorized::Already);
}

/// Asks an administrator, unless it runs as one.
#[cfg(windows)]
#[tokio::test]
#[ignore = "installs the Helper of the built app in HOST_TEST_APP"]
async fn the_packaged_helper_is_installed() {
    let app = std::env::var("HOST_TEST_APP").expect("HOST_TEST_APP");
    let (system, logged) = system(Path::new(&app));
    assert!(!system.helper_installed());
    assert!(system.install_windows_helper().await);
    let helper = Helper::new(system.clone(), beside(Path::new(&app)));
    let is_ready = helper.wait(Duration::from_secs(20)).await;
    assert!(is_ready, "{}", lock(&logged).join("\n"));
    assert!(system.helper_installed());
}

fn end_from_outside(pid: u32) {
    let pid = pid.to_string();
    let (program, arguments) = match cfg!(windows) {
        true => ("taskkill", ["/F", "/PID", &pid]),
        false => ("kill", ["-s", "KILL", &pid]),
    };
    let ended = std::process::Command::new(program).args(arguments).status();
    assert!(ended.unwrap().success());
}

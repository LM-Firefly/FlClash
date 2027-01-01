use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use tempfile::TempDir;

use super::{places, shared, Fake};
use crate::desktop::helper::Helper;
use crate::desktop::launch::{Launch, Launchers, Lease, Owner};

const TOKEN: &str = "0123456789abcdef0123456789abcdef";
const SOON: Duration = Duration::from_secs(10);

/// Starts `/bin/sh` as the Core, with `script` where the address goes.
async fn started(script: &str) -> (TempDir, Arc<Fake>, Box<dyn Lease>) {
    let home = tempfile::tempdir().unwrap();
    let address = home.path().join("script");
    fs::write(&address, script).unwrap();
    let platform = shared(Fake::default());
    let mut launchers = Launchers {
        platform: platform.clone(),
        helper: shared(Helper::new(platform.clone(), places(home.path()))),
        core: "/bin/sh".into(),
        address: address.display().to_string(),
        by_helper: false,
    };
    let lease = launchers.start(Owner::Direct, TOKEN.into()).await;
    (home, platform, lease.ok().unwrap())
}

async fn logs(platform: &Fake, line: &str) {
    while !lock(&platform.logged).iter().any(|logged| logged == line) {
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
}

fn read(path: &Path) -> String {
    fs::read_to_string(path).unwrap()
}

#[tokio::test]
async fn the_core_reads_its_token_and_no_one_else_does() {
    let script = "read token; echo \"$token\" > \"$0.token\"; echo \"$@\" > \"$0.arguments\"\n\
                  echo ready >&2; exec sleep 60";
    let (home, platform, mut lease) = started(script).await;
    logs(&platform, "ready").await;
    assert_eq!(read(&home.path().join("script.token")).trim(), TOKEN);
    assert_eq!(read(&home.path().join("script.arguments")).trim(), "");
    assert!(lease.stop(SOON, false).await.unwrap());
    let logged = lock(&platform.logged).join("\n");
    assert!(logged.contains("signal: 15"), "{logged}");
    assert!(!logged.contains(TOKEN), "{logged}");
}

#[tokio::test]
async fn a_core_that_ignores_being_asked_ends_when_forced() {
    let script = "trap '' TERM; echo ready >&2; while :; do sleep 0.2; done";
    let (_home, platform, mut lease) = started(script).await;
    logs(&platform, "ready").await;
    let short = Duration::from_millis(100);
    assert!(!lease.stop(short, false).await.unwrap());
    assert!(lease.stop(SOON, true).await.unwrap());
}

/// As the Dart VM does on Linux for every child of the process.
#[tokio::test]
async fn a_core_whose_end_was_told_to_another_has_ended() {
    let (_home, _, mut lease) = started("exit 0").await;
    let pid = lease.pid().unwrap() as libc::pid_t;
    // SAFETY: a null status is allowed.
    let told = unsafe { libc::waitpid(pid, std::ptr::null_mut(), 0) };
    assert_eq!(told, pid);
    for force in [false, true] {
        assert!(lease.stop(SOON, force).await.unwrap());
    }
}

#[tokio::test]
async fn a_core_that_ends_before_it_reads_its_token_was_still_started() {
    let (_home, _, mut lease) = started("exit 3").await;
    assert!(lease.stop(SOON, false).await.unwrap());
    assert!(
        lease.stop(SOON, true).await.unwrap(),
        "and asking again is fine"
    );
}

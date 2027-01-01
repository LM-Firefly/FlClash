use std::cell::Cell;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread::sleep;
use std::time::{Duration, Instant};

use serde_json::json;
use tempfile::TempDir;

use crate::desktop::portable::{open_in, Portable};
use crate::resident::{Fault, Refusal};
use crate::tests::host::App;
use crate::tests::{failing, sample, seed};
use crate::{Home, Host, Own, SettingsStore};

const LOCK: &str = "FlClash.lock";
const SETTINGS: &str = "shared_preferences.json";

type Files = BTreeMap<PathBuf, Vec<u8>>;

fn fault<T>(opened: Result<T, Refusal>) -> Option<Fault> {
    opened.err()?.fault
}

struct Case {
    _root: TempDir,
    former: PathBuf,
    folder: PathBuf,
    told: Cell<u32>,
}

impl Case {
    /// An unzipped copy beside the data of an installed one.
    fn new() -> Self {
        let root = tempfile::tempdir().unwrap();
        let [former, folder] = ["former", "portable"].map(|name| root.path().join(name));
        fs::create_dir(&folder).unwrap();
        seed(&former, &sample("restore/live"));
        for name in [LOCK, SETTINGS, "profiles/1.yaml", "mitm/ca.key"] {
            let path = former.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, if name == SETTINGS { "{}" } else { name }).unwrap();
        }
        Case {
            _root: root,
            former,
            folder,
            told: Cell::default(),
        }
    }

    fn open(&self) -> Result<Portable, Refusal> {
        open_in(&self.folder, Some(&self.former), &|| {
            self.told.set(self.told.get() + 1)
        })
    }

    /// A process another test starts holds a lock let go of here until it runs its own program.
    fn open_again(&self) -> Portable {
        let end = Instant::now() + Duration::from_secs(10);
        loop {
            match self.open() {
                Err(Refusal {
                    fault: Some(Fault::InUse),
                    ..
                }) if Instant::now() < end => sleep(Duration::from_millis(5)),
                opened => return opened.unwrap(),
            }
        }
    }

    fn user(&self) -> PathBuf {
        self.folder.join("user")
    }
}

fn files(root: &Path) -> Files {
    let mut files = Files::new();
    let mut pending = vec![root.to_path_buf()];
    while let Some(directory) = pending.pop() {
        for entry in fs::read_dir(directory).unwrap() {
            let path = entry.unwrap().path();
            if path.is_dir() {
                pending.push(path);
            } else {
                let name = path.strip_prefix(root).unwrap().to_owned();
                files.insert(name, fs::read(path).unwrap());
            }
        }
    }
    files
}

fn start(portable: &Portable) -> Arc<Host> {
    let home = Home {
        data: portable.data.clone(),
        files: portable.data.clone(),
        cache: portable.cache.clone(),
    };
    let store = SettingsStore::from(Own::File(portable.data.join(SETTINGS)));
    let (host, _) = Host::start(&home, "1", store, Box::new(|_| ()), None).unwrap();
    host
}

#[test]
fn a_copy_cut_short_anywhere_leaves_nothing_and_the_next_start_makes_all_of_it() {
    for step in 0.. {
        let case = Case::new();
        let before = files(&case.former);
        let (opened, _) = failing(move |at| at == step, || case.open().map(drop));
        assert_eq!(files(&case.former), before, "step {step}");
        if opened.is_ok() {
            assert!(step >= before.len() - 1, "each file is a step");
            return;
        }
        assert_eq!(fault(opened), Some(Fault::NotCopied), "step {step}");
        assert!(!case.user().exists(), "step {step}");

        drop(case.open_again());
        let mut expected = before;
        expected.remove(Path::new(LOCK));
        assert_eq!(files(&case.user()), expected, "step {step}");
    }
}

#[test]
fn only_a_copy_that_is_made_is_told_of() {
    let case = Case::new();
    drop(case.open().unwrap());
    assert_eq!(case.told.get(), 1);
    drop(case.open_again());
    assert_eq!(case.told.get(), 1);

    let fresh = Case::new();
    fs::remove_dir_all(&fresh.former).unwrap();
    drop(fresh.open().unwrap());
    assert_eq!(fresh.told.get(), 0);
}

#[test]
fn data_another_flclash_uses_is_not_copied() {
    let case = Case::new();
    let other = File::open(case.former.join(LOCK)).unwrap();
    other.lock().unwrap();
    assert_eq!(fault(case.open()), Some(Fault::InUse));
    assert!(!case.user().exists());
    drop(other);

    let first = case.open_again();
    assert_eq!(fault(case.open()), Some(Fault::InUse));
    drop(first);
    case.open_again();
}

#[cfg(unix)]
#[test]
fn a_folder_that_cannot_be_written_to_is_an_error() {
    use std::os::unix::fs::PermissionsExt;

    let case = Case::new();
    let allow = |mode| fs::set_permissions(&case.folder, fs::Permissions::from_mode(mode)).unwrap();
    allow(0o555);
    let opened = case.open();
    allow(0o755);
    assert_eq!(fault(opened), Some(Fault::NotWritable));
}

#[tokio::test]
async fn a_moved_folder_keeps_its_data_and_leaves_the_former_alone() {
    let mut case = Case::new();
    let before = files(&case.former);
    drop(case.open().unwrap());
    let moved = case.folder.with_file_name("moved");
    fs::rename(&case.folder, &moved).unwrap();
    case.folder = moved;

    let portable = case.open_again();
    assert!(portable.data.starts_with(&case.folder) && portable.cache.starts_with(&case.folder));
    let host = start(&portable);
    let mut app = App::greeted(&host).await;
    app.result("scripts.reorder", json!({"ids": [8, 5]})).await;
    let scripts = app.result("scripts.list", json!({})).await;
    assert_eq!(scripts[0]["id"], 8);
    drop((app, host, portable));
    assert_eq!(files(&case.former), before);
}

#[tokio::test]
async fn cleared_data_is_not_copied_again() {
    let case = Case::new();
    let before = files(&case.former);
    let portable = case.open().unwrap();
    let host = start(&portable);
    let mut app = App::greeted(&host).await;
    app.result("state.erase", json!({})).await;
    drop((app, host, portable));

    drop(case.open_again());
    assert_eq!(files(&case.user()), Files::new());
    assert_eq!(files(&case.former), before);
}

/// As `icacls` lists them, without the path before them.
#[cfg(windows)]
fn admitted(path: &Path) -> String {
    let output = std::process::Command::new("icacls").arg(path).output();
    let output = String::from_utf8_lossy(&output.unwrap().stdout).into_owned();
    output.replace(path.to_str().unwrap(), "")
}

#[cfg(windows)]
#[test]
fn a_private_file_stays_private() {
    let case = Case::new();
    let key = case.former.join("mitm").join("ca.key");
    let user = format!("{}:F", std::env::var("USERNAME").unwrap());
    let mut icacls = std::process::Command::new("icacls");
    let icacls = icacls.arg(&key).args(["/inheritance:r", "/grant:r", &user]);
    assert!(icacls.status().unwrap().success());

    let portable = case.open().unwrap();
    let copied = portable.data.join("mitm").join("ca.key");
    assert_eq!(admitted(&copied), admitted(&key));
    let open = portable.data.join("profiles").join("1.yaml");
    assert_ne!(admitted(&open), admitted(&key));
}

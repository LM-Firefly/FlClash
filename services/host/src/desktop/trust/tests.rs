use concord_common::sync::lock;
use concord_proto::ErrorData;
use serde_json::{json, Value as Json};

use super::*;
use crate::desktop::tests::Fake;

const OURS: &str = "-----BEGIN CERTIFICATE-----\nb3Vycw==\n-----END CERTIFICATE-----\n";

fn ca() -> Ca {
    Ca::read(MitmCertificateInfo {
        pem: OURS.into(),
        fingerprint: "ab:CD".into(),
        subject: "FlClash CA 1".into(),
        not_before: String::new(),
        not_after: String::new(),
    })
    .unwrap()
}

fn leaf() -> Leaf {
    async { Ok("a leaf".to_owned()) }.boxed()
}

fn store(kind: Kind, platform: Fake) -> Store<Fake> {
    let platform = Arc::new(platform);
    Store { platform, kind }
}

fn ran(store: &Store<Fake>) -> Vec<String> {
    std::mem::take(&mut lock(&store.platform.ran))
}

fn sample() -> Json {
    serde_json::from_str(include_str!("../../../tests/wire/trust.json")).unwrap()
}

/// What the app tells it by, as the sample has it, and its message.
fn why(error: ApiError) -> (String, String) {
    let ErrorData::Rejected { reason, .. } = error.data else {
        panic!("{error}");
    };
    (reason.unwrap(), error.message)
}

fn known(name: &str) -> String {
    sample()["errors"][name].as_str().unwrap().to_owned()
}

#[test]
fn a_check_is_told_as_the_app_reads_it() {
    let check = TrustCheck {
        trust: Trust::Untrusted,
        missing_stores: vec!["Chrome".into()],
        untrusted_stores: vec!["Firefox (one)".into()],
        certutil_install: Some("sudo pacman -S nss".into()),
    };
    assert_eq!(json!(check), sample()["check"]);
    let every = [
        Trust::NotGenerated,
        Trust::NotInstalled,
        Trust::Untrusted,
        Trust::Ready,
    ];
    assert_eq!(json!(every), sample()["trust"]);
}

mod macos {
    use super::*;

    const VERIFY: &str = "/usr/bin/security verify-cert";
    const FIND: &str = "/usr/bin/security find-certificate";
    const LISTED: &str = "SHA-256 hash: ABCD\n";

    fn mac(platform: Fake) -> Store<Fake> {
        let home = PathBuf::from("/Users/me");
        store(Kind::MacOs { home }, platform)
    }

    #[tokio::test]
    async fn a_ca_is_trusted_where_a_leaf_of_it_verifies() {
        for (verified, listed, trust) in [
            (0, "", Trust::Ready),
            (1, LISTED, Trust::Untrusted),
            (1, "SHA-256 hash: EF01\n", Trust::NotInstalled),
        ] {
            let platform = Fake::default().answers(VERIFY, verified, "");
            let mac = mac(platform.answers(FIND, 0, listed));
            assert_eq!(mac.check(&ca(), leaf()).await, Ok(trust.into()));
        }
        let mac = mac(Fake::default().ends(VERIFY, None, None));
        assert!(mac.check(&ca(), leaf()).await.is_err());
    }

    #[tokio::test]
    async fn a_ca_is_gone_only_where_no_keychain_lists_it() {
        for (code, listed, holds) in [
            (0, LISTED, Some(true)),
            (1, LISTED, Some(true)),
            (0, "SHA-256 hash: EF01\n", Some(false)),
            (44, "", Some(false)),
            (1, "", None),
        ] {
            let mac = mac(Fake::default().answers(FIND, code, listed));
            assert_eq!(mac.holds(&ca()).await.ok(), holds, "{code} {listed}");
            assert_eq!(ran(&mac), [format!("{FIND} -a -Z -c FlClash CA 1")]);
        }
        let mac = mac(Fake::default());
        mac.remove(&ca()).await;
        assert_eq!(
            ran(&mac),
            ["/usr/bin/security delete-certificate -Z ABCD \
              -t /Users/me/Library/Keychains/login.keychain-db"],
        );
    }

    #[tokio::test]
    async fn an_install_is_judged_by_another_look() {
        let add = "/usr/bin/security add-trusted-cert";
        let platform = Fake::default().ends(add, Some(1), None);
        let platform = platform.answers(VERIFY, 1, "").answers(FIND, 0, "");
        let refused = mac(platform).install(&ca(), leaf()).await.unwrap_err();
        assert_eq!(why(refused), (known("failed"), "bad key".into()));

        let platform = Fake::default().answers(add, 0, "");
        let platform = platform.answers(VERIFY, 1, "").answers(FIND, 0, "");
        let ignored = mac(platform).install(&ca(), leaf()).await.unwrap_err();
        assert_eq!(why(ignored).0, known("not_taken"));

        let platform = Fake::default().ends(add, None, None);
        let mac = mac(platform.answers(VERIFY, 0, ""));
        assert_eq!(mac.install(&ca(), leaf()).await, Ok(()));
        let ran = ran(&mac);
        let keychain = "-r trustRoot -k /Users/me/Library/Keychains/login.keychain-db ";
        assert!(ran[0].starts_with(&format!("{add} {keychain}")), "{ran:?}");
        let written = ran[0].rsplit(' ').next().unwrap();
        assert!(!Path::new(written).exists(), "{written} is left");
    }
}

mod windows {
    use std::sync::Mutex;

    use super::*;

    #[tokio::test]
    async fn only_the_ca_itself_is_put_in_the_store_and_taken_out() {
        let windows = store(Kind::Windows, Fake::default());
        lock(&windows.platform.roots).push(b"another".to_vec());
        assert_eq!(windows.holds(&ca()).await, Ok(false));
        windows.install(&ca(), leaf()).await.unwrap();
        assert_eq!(
            *lock(&windows.platform.roots),
            [b"another".to_vec(), b"ours".to_vec()]
        );
        let check = windows.check(&ca(), leaf()).await;
        assert_eq!(check, Ok(Trust::Ready.into()));
        windows.remove(&ca()).await;
        assert_eq!(*lock(&windows.platform.roots), [b"another".to_vec()]);
    }

    #[tokio::test]
    async fn a_user_who_refuses_leaves_the_store_as_it_was() {
        let refuses = |roots| {
            let mut platform = Fake::default();
            platform.roots = Mutex::new(roots);
            platform.refuses_roots = true;
            store(Kind::Windows, platform)
        };
        let windows = refuses(vec![]);
        let refused = windows.install(&ca(), leaf()).await.unwrap_err();
        assert_eq!(why(refused), (known("failed"), "refused".into()));
        let windows = refuses(vec![b"ours".to_vec()]);
        windows.remove(&ca()).await;
        assert_eq!(windows.holds(&ca()).await, Ok(true));
    }
}

#[cfg(unix)]
mod linux_store {
    use std::ffi::OsString;
    use std::os::unix::fs::PermissionsExt;
    use std::process::Command;

    use tempfile::TempDir;

    use super::super::linux::SCRIPT;
    use super::*;

    const ANOTHER: &str = "-----BEGIN CERTIFICATE-----\nYW5vdGhlcg==\n-----END CERTIFICATE-----\n";
    const LISTED: &str = "Certificate Nickname      Trust Attributes\n\
                          FlClash MITM CA           C,,\n";
    const DISTRUSTED: &str = "FlClash MITM CA           ,,\n";

    struct Desk {
        home: TempDir,
        platform: Fake,
    }

    fn desk(programs: &[&str], browsers: &[&str]) -> Desk {
        let home = tempfile::tempdir().unwrap();
        for program in programs {
            write(&home.path().join("bin").join(program), "");
        }
        for browser in browsers {
            write(&home.path().join(browser).join("cert9.db"), "");
        }
        let platform = Fake::default();
        Desk { home, platform }
    }

    fn write(file: &Path, text: &str) {
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, text).unwrap();
    }

    const CHROME: &str = ".pki/nssdb";
    const FIREFOX: &str = ".mozilla/firefox/one";

    impl Desk {
        fn bundle(self, certificates: &str) -> Self {
            let bundle = "etc/ssl/certs/ca-certificates.crt";
            write(&self.home.path().join(bundle), certificates);
            self
        }

        fn command(&self, browser: &str, change: &str) -> String {
            let home = self.home.path().to_str().unwrap();
            format!("{home}/bin/certutil -d sql:{home}/{browser} {change}")
        }

        /// What `certutil` says of a browser, once.
        fn certutil(mut self, browser: &str, change: &str, stdout: &str) -> Self {
            let command = self.command(browser, change).leak();
            self.platform = self.platform.answers(command, 0, stdout);
            self
        }

        fn open(self) -> (TempDir, Store<Fake>) {
            let home = self.home.path().to_owned();
            let path = OsString::from(home.join("bin"));
            let linux = Linux::new(&home, home.clone(), path);
            (self.home, store(Kind::Linux(linux), self.platform))
        }
    }

    const GET: &str = "-L -n FlClash MITM CA -a";
    const DELETE: &str = "-D -n FlClash MITM CA";

    #[tokio::test]
    async fn a_ca_is_trusted_once_the_system_and_every_browser_trust_it() {
        let both = [CHROME, FIREFOX];
        let everywhere = desk(&["certutil"], &both).bundle(&format!("{ANOTHER}{OURS}"));
        let everywhere = everywhere
            .certutil(CHROME, GET, OURS)
            .certutil(CHROME, "-L", LISTED)
            .certutil(FIREFOX, GET, OURS)
            .certutil(FIREFOX, "-L", LISTED);
        let (_home, linux) = everywhere.open();
        assert_eq!(linux.check(&ca(), leaf()).await, Ok(Trust::Ready.into()));

        let partly = desk(&["certutil"], &both).bundle(OURS);
        let partly = partly
            .certutil(CHROME, GET, ANOTHER)
            .certutil(FIREFOX, GET, OURS)
            .certutil(FIREFOX, "-L", DISTRUSTED);
        let (_home, linux) = partly.open();
        let expected = TrustCheck {
            missing_stores: vec!["Chrome".into()],
            untrusted_stores: vec!["Firefox (one)".into()],
            ..Trust::Untrusted.into()
        };
        assert_eq!(linux.check(&ca(), leaf()).await, Ok(expected));

        let (_home, linux) = desk(&["dnf"], &[CHROME]).bundle(ANOTHER).open();
        let expected = TrustCheck {
            missing_stores: vec!["Chrome".into()],
            certutil_install: Some("sudo dnf install nss-tools".into()),
            ..Trust::NotInstalled.into()
        };
        assert_eq!(linux.check(&ca(), leaf()).await, Ok(expected));
    }

    #[tokio::test]
    async fn only_a_database_with_the_ca_itself_loses_it() {
        let desk = desk(&["certutil"], &[CHROME, FIREFOX]).bundle(ANOTHER);
        let desk = desk
            .certutil(CHROME, GET, ANOTHER)
            .certutil(FIREFOX, GET, OURS)
            .certutil(FIREFOX, DELETE, "");
        let removed = desk.command(FIREFOX, DELETE);
        let (_home, linux) = desk.open();
        linux.remove(&ca()).await;
        let ran = ran(&linux);
        let changes: Vec<_> = ran.iter().filter(|line| !line.ends_with(GET)).collect();
        assert_eq!(changes, [&removed], "and nobody is asked for rights");
    }

    #[tokio::test]
    async fn a_browser_that_cannot_be_asked_does_not_count_as_without_it() {
        let (_home, linux) = desk(&["certutil"], &[CHROME]).open();
        assert!(linux.holds(&ca()).await.is_err(), "it does not run");
        let (_home, linux) = desk(&["pacman"], &[CHROME]).open();
        let missing = linux.holds(&ca()).await.unwrap_err();
        let install = "sudo pacman -S nss".to_owned();
        assert_eq!(why(missing), (known("certutil_missing"), install));
        let (_home, linux) = desk(&[], &[]).open();
        assert_eq!(linux.holds(&ca()).await, Ok(false));
    }

    #[tokio::test]
    async fn a_user_who_refuses_the_rights_keeps_the_browsers_as_they_were() {
        let mut desk = desk(&["certutil"], &[CHROME]);
        desk.platform = desk.platform.answers("pkexec", 126, "");
        let (_home, linux) = desk.open();
        let refused = linux.install(&ca(), leaf()).await.unwrap_err();
        assert_eq!(why(refused).0, known("not_taken"));
        let ran = ran(&linux);
        assert_eq!(ran.len(), 1, "{ran:?}");
        assert!(ran[0].ends_with(&format!(" flclash add {}", OURS.trim_end())));
    }

    /// The script, with the system's directories below `root`.
    struct Machine {
        root: TempDir,
    }

    impl Machine {
        fn new(refresh: &str) -> Self {
            let root = tempfile::tempdir().unwrap();
            let refreshes = root.path().join("bin/update-ca-certificates");
            write(&refreshes, &format!("#!/bin/sh\n{refresh}\n"));
            fs::set_permissions(&refreshes, fs::Permissions::from_mode(0o755)).unwrap();
            let machine = Machine { root };
            fs::create_dir_all(machine.anchor().parent().unwrap()).unwrap();
            machine
        }

        fn anchor(&self) -> PathBuf {
            let anchors = "usr/local/share/ca-certificates/flclash-mitm-ca.crt";
            self.root.path().join(anchors)
        }

        fn refreshed(&self) -> bool {
            fs::remove_file(self.root.path().join("refreshed")).is_ok()
        }

        fn run(&self, change: &str, pem: &str) -> Option<i32> {
            let root = self.root.path().to_str().unwrap();
            let script = SCRIPT
                .replace(" /etc/", &format!(" {root}/etc/"))
                .replace("/usr/local/", &format!("{root}/usr/local/"));
            let script = format!("umask 077\n{script}");
            let path = format!("{root}/bin:/usr/bin:/bin");
            let mut shell = Command::new("/bin/sh");
            shell.args(["-c", &script, "flclash", change, pem]);
            let ended = shell.env("PATH", path).current_dir(root).output();
            ended.unwrap().status.code()
        }
    }

    #[test]
    fn the_elevated_step_writes_the_ca_as_it_is_and_removes_no_other() {
        let machine = Machine::new("touch refreshed");
        let pem = "it's \"$(touch ran)\" `touch ran`\n%s \\n";
        assert_eq!(machine.run("add", pem), Some(0));
        let written = fs::read_to_string(machine.anchor()).unwrap();
        assert_eq!(written, format!("{pem}\n"));
        assert!(!machine.root.path().join("ran").exists());
        let mode = fs::metadata(machine.anchor()).unwrap().permissions().mode();
        assert_eq!(mode & 0o777, 0o644, "whatever the umask of root");
        assert!(machine.refreshed());

        assert_eq!(machine.run("remove", "another"), Some(4));
        assert!(machine.anchor().exists() && !machine.refreshed());

        assert_eq!(machine.run("remove", pem), Some(0));
        assert!(!machine.anchor().exists() && machine.refreshed());
        assert_eq!(machine.run("remove", pem), Some(0));
        assert!(machine.refreshed(), "the last refresh may have failed");
    }

    #[test]
    fn a_refresh_that_fails_is_not_taken_for_nobody_to_ask() {
        assert_eq!(Machine::new("exit 127").run("add", OURS), Some(1));
    }
}

use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::{env, fs};

use concord_proto::ApiError;

use super::{attempt, not_run, not_taken, Ca, Trust, TrustCheck, Written};
use crate::desktop::platform::Platform;
use crate::desktop::privilege::elevate;

/// Told `add` or `remove`, and the CA. Only this app uses the name it writes,
/// but another copy of it has a CA of its own.
///
/// The Debian layout comes last: openSUSE has its directory too, and ignores it.
/// 126 and 127 are what `pkexec` answers when it did not run this.
pub(super) const SCRIPT: &str = r#"
set -e
trap 'ended=$?; if [ "$ended" -ge 126 ]; then exit 1; fi' EXIT
if [ -d /etc/pki/ca-trust/source/anchors ] && command -v update-ca-trust >/dev/null; then
  anchors=/etc/pki/ca-trust/source/anchors
  refresh='update-ca-trust extract'
elif [ -d /etc/ca-certificates/trust-source/anchors ] && command -v update-ca-trust >/dev/null; then
  anchors=/etc/ca-certificates/trust-source/anchors
  refresh='update-ca-trust extract'
elif [ -d /etc/pki/trust/anchors ] && command -v update-ca-certificates >/dev/null; then
  anchors=/etc/pki/trust/anchors
  refresh=update-ca-certificates
elif [ -d /usr/local/share/ca-certificates ] && command -v update-ca-certificates >/dev/null; then
  anchors=/usr/local/share/ca-certificates
  refresh=update-ca-certificates
else
  echo "no supported trust store" >&2
  exit 3
fi
file=$anchors/flclash-mitm-ca.crt
if [ "$1" = add ]; then
  printf '%s\n' "$2" > "$file"
  chmod 0644 "$file"
elif [ -e "$file" ]; then
  if [ "$(cat "$file")" != "$2" ]; then
    echo "$file holds another CA" >&2
    exit 4
  fi
  rm -f "$file"
fi
$refresh
"#;

/// Where Go's crypto/x509 looks, which covers what most programs read.
const BUNDLES: [&str; 6] = [
    "etc/ssl/certs/ca-certificates.crt",
    "etc/pki/tls/certs/ca-bundle.crt",
    "etc/ssl/ca-bundle.pem",
    "etc/pki/tls/cacert.pem",
    "etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",
    "etc/ssl/cert.pem",
];

pub(super) const NICKNAME: &str = "FlClash MITM CA";

/// Most programs read the system's bundle, while Chrome and each profile of
/// Firefox keep an NSS database.
pub(crate) struct Linux {
    root: PathBuf,
    home: PathBuf,
    path: OsString,
}

struct Browser {
    name: String,
    database: String,
}

impl Linux {
    pub fn new(root: &Path, home: PathBuf, path: OsString) -> Self {
        let root = root.into();
        Linux { root, home, path }
    }

    pub(super) async fn check<P: Platform>(
        &self,
        platform: &P,
        ca: &Ca,
    ) -> Result<TrustCheck, ApiError> {
        let (browsers, certutil) = (self.browsers(), self.program("certutil"));
        let (mut missing, mut untrusted) = (vec![], vec![]);
        for Browser { name, database } in &browsers {
            match &certutil {
                Some(certutil) if is_in(platform, certutil, database, ca).await? => {
                    if !is_for_tls(platform, certutil, database).await {
                        untrusted.push(name.clone());
                    }
                }
                _ => missing.push(name.clone()),
            }
        }
        let in_bundle = self.is_in_bundle(ca);
        let trust = if in_bundle && missing.is_empty() && untrusted.is_empty() {
            Trust::Ready
        } else if !in_bundle && missing.len() == browsers.len() {
            Trust::NotInstalled
        } else {
            Trust::Untrusted
        };
        let lacks_certutil = certutil.is_none() && !browsers.is_empty();
        Ok(TrustCheck {
            trust,
            missing_stores: missing,
            untrusted_stores: untrusted,
            certutil_install: lacks_certutil.then(|| self.certutil_install().into()),
        })
    }

    /// Fails at once where the user refuses the rights, and otherwise tells what
    /// a browser's database did not take.
    pub(super) async fn install<P: Platform>(
        &self,
        platform: &P,
        ca: &Ca,
    ) -> Result<Option<ApiError>, ApiError> {
        if !change_anchors(platform, "add", ca).await {
            return Err(not_taken());
        }
        let browsers = self.browsers();
        if browsers.is_empty() {
            return Ok(None);
        }
        let Some(certutil) = self.program("certutil") else {
            return Ok(Some(self.no_certutil()));
        };
        let certificate = Written::new(&ca.pem)?;
        let certificate = certificate.path();
        for Browser { database, .. } in &browsers {
            // One by the same name would keep the new one out.
            let delete = ["-d", database, "-D", "-n", NICKNAME];
            let _ = platform.run(&certutil, &delete, None).await;
            let add = [
                "-d",
                database,
                "-A",
                "-t",
                "C,,",
                "-n",
                NICKNAME,
                "-i",
                &certificate,
            ];
            if let Some(failed) = attempt(platform, &certutil, &add).await {
                return Ok(Some(failed));
            }
        }
        Ok(None)
    }

    pub(super) async fn holds<P: Platform>(&self, platform: &P, ca: &Ca) -> Result<bool, ApiError> {
        if self.is_in_bundle(ca) {
            return Ok(true);
        }
        let browsers = self.browsers();
        if browsers.is_empty() {
            return Ok(false);
        }
        let certutil = self.program("certutil").ok_or_else(|| self.no_certutil())?;
        for Browser { database, .. } in &browsers {
            if is_in(platform, &certutil, database, ca).await? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    pub(super) async fn remove<P: Platform>(&self, platform: &P, ca: &Ca) {
        if let Some(certutil) = self.program("certutil") {
            for Browser { database, .. } in &self.browsers() {
                if is_in(platform, &certutil, database, ca).await == Ok(true) {
                    let delete = ["-d", database, "-D", "-n", NICKNAME];
                    let _ = attempt(platform, &certutil, &delete).await;
                }
            }
        }
        if self.is_in_bundle(ca) {
            change_anchors(platform, "remove", ca).await;
        }
    }

    fn is_in_bundle(&self, ca: &Ca) -> bool {
        let mut bundles = BUNDLES
            .iter()
            .map(|bundle| fs::read(self.root.join(bundle)));
        bundles.any(|bundle| bundle.is_ok_and(|bundle| ca.is_in(&bundle)))
    }

    /// With those of snap packages. A Flatpak keeps its own inside its sandbox.
    fn browsers(&self) -> Vec<Browser> {
        let mut found = vec![];
        let mut add = |directory: PathBuf, name: String| {
            if directory.join("cert9.db").exists() {
                let database = format!("sql:{}", directory.to_string_lossy());
                found.push(Browser { name, database });
            }
        };
        for database in [".pki/nssdb", "snap/chromium/current/.pki/nssdb"] {
            add(self.home.join(database), "Chrome".into());
        }
        for profiles in [".mozilla/firefox", "snap/firefox/common/.mozilla/firefox"] {
            let profiles = fs::read_dir(self.home.join(profiles));
            for profile in profiles.into_iter().flatten().flatten() {
                if profile.file_type().is_ok_and(|kind| kind.is_dir()) {
                    let name = profile.file_name();
                    add(
                        profile.path(),
                        format!("Firefox ({})", name.to_string_lossy()),
                    );
                }
            }
        }
        found
    }

    fn program(&self, name: &str) -> Option<String> {
        let mut found = env::split_paths(&self.path).map(|directory| directory.join(name));
        let found = found.find(|program| program.is_absolute() && program.is_file())?;
        Some(found.to_string_lossy().into_owned())
    }

    fn certutil_install(&self) -> &'static str {
        let managers = [
            ("apt-get", "sudo apt-get install libnss3-tools"),
            ("dnf", "sudo dnf install nss-tools"),
            ("pacman", "sudo pacman -S nss"),
            ("zypper", "sudo zypper install mozilla-nss-tools"),
        ];
        let mut managers = managers.into_iter();
        let found = managers.find(|(manager, _)| self.program(manager).is_some());
        found.map_or("certutil (NSS tools)", |(_, install)| install)
    }

    fn no_certutil(&self) -> ApiError {
        ApiError::rejected_because("trust_certutil_missing", self.certutil_install())
    }
}

async fn change_anchors<P: Platform>(platform: &P, change: &str, ca: &Ca) -> bool {
    let change = [
        "/bin/sh",
        "-c",
        SCRIPT,
        "flclash",
        change,
        ca.pem.trim_end(),
    ];
    elevate(platform, &change).await
}

/// `certutil` fails on a name that is not there, so only what it lists counts.
async fn is_in<P: Platform>(
    platform: &P,
    certutil: &str,
    database: &str,
    ca: &Ca,
) -> Result<bool, ApiError> {
    let list = ["-d", database, "-L", "-n", NICKNAME, "-a"];
    let listed = platform.run(certutil, &list, None).await;
    let listed = listed.map_err(not_run(certutil))?;
    Ok(ca.is_in(listed.stdout.as_bytes()))
}

async fn is_for_tls<P: Platform>(platform: &P, certutil: &str, database: &str) -> bool {
    let listed = platform.run(certutil, &["-d", database, "-L"], None).await;
    let listed = listed.unwrap_or_default().stdout;
    let mut flags = listed.lines().filter_map(tls_flags);
    flags.next().is_some_and(|flags| flags.contains('C'))
}

/// A line is the nickname, then the flags for TLS, mail and code as `C,,`.
fn tls_flags(line: &str) -> Option<&str> {
    let flags = line.strip_prefix(NICKNAME)?;
    let flags = flags.strip_prefix(char::is_whitespace)?.trim();
    let fields: Vec<_> = flags.split(',').collect();
    let is_flags = |field: &&str| field.bytes().all(|flag| flag.is_ascii_alphabetic());
    (fields.len() == 3 && fields.iter().all(is_flags)).then(|| fields[0])
}

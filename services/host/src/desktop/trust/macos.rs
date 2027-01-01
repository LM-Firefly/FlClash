use std::path::Path;

use concord_proto::ApiError;

use super::{attempt, not_run, Ca, Leaf, Trust, TrustCheck, Written, LEAF_HOST};
use crate::desktop::platform::{Output, Platform};

const SECURITY: &str = "/usr/bin/security";
/// How `security` ends when it finds none.
const NOT_FOUND: i32 = 44;

pub(super) async fn check<P: Platform>(
    platform: &P,
    ca: &Ca,
    leaf: Leaf,
) -> Result<TrustCheck, ApiError> {
    let leaf = Written::new(&leaf.await?)?;
    let leaf = leaf.path();
    let verify = [
        "verify-cert",
        "-c",
        &leaf,
        "-p",
        "ssl",
        "-n",
        LEAF_HOST,
        "-L",
        "-q",
    ];
    let verified = platform.run(SECURITY, &verify, None).await;
    let trust = match verified.map_err(not_run(SECURITY))?.code {
        Some(0) => Trust::Ready,
        Some(_) if lists(&find(platform, ca).await?, ca) => Trust::Untrusted,
        Some(_) => Trust::NotInstalled,
        None => return Err(ApiError::internal("how `verify-cert` ended is not known")),
    };
    Ok(trust.into())
}

/// Has the system ask for the user's password, and trusts it for this user.
pub(super) async fn install<P: Platform>(
    platform: &P,
    home: &Path,
    ca: &Ca,
) -> Result<Option<ApiError>, ApiError> {
    let certificate = Written::new(&ca.pem)?;
    let (keychain, certificate) = (keychain(home), certificate.path());
    let add = [
        "add-trusted-cert",
        "-r",
        "trustRoot",
        "-k",
        &keychain,
        &certificate,
    ];
    Ok(attempt(platform, SECURITY, &add).await)
}

pub(super) async fn holds<P: Platform>(platform: &P, ca: &Ca) -> Result<bool, ApiError> {
    let found = find(platform, ca).await?;
    match found.code {
        _ if lists(&found, ca) => Ok(true),
        Some(0 | NOT_FOUND) => Ok(false),
        code => {
            let why = found.stderr.trim();
            let message = format!("`find-certificate` ended with {code:?} {why}");
            Err(ApiError::internal(message))
        }
    }
}

pub(super) async fn remove<P: Platform>(platform: &P, home: &Path, ca: &Ca) {
    let (hash, keychain) = (sha256(ca), keychain(home));
    let delete = ["delete-certificate", "-Z", &hash, "-t", &keychain];
    let _ = attempt(platform, SECURITY, &delete).await;
}

/// In every keychain, as `verify-cert` looks: the user may have put it in another.
async fn find<P: Platform>(platform: &P, ca: &Ca) -> Result<Output, ApiError> {
    let find = ["find-certificate", "-a", "-Z", "-c", &ca.subject];
    let found = platform.run(SECURITY, &find, None).await;
    found.map_err(not_run(SECURITY))
}

fn lists(found: &Output, ca: &Ca) -> bool {
    let hash = format!("SHA-256 hash: {}", sha256(ca));
    found.stdout.contains(&hash)
}

fn sha256(ca: &Ca) -> String {
    ca.fingerprint.replace(':', "").to_uppercase()
}

fn keychain(home: &Path) -> String {
    let keychain = home.join("Library/Keychains/login.keychain-db");
    keychain.to_string_lossy().into_owned()
}

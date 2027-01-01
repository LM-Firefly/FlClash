//! Whether this user's programs trust the CA the Core signs with.

mod linux;
mod macos;
#[cfg(windows)]
pub(super) mod root_store;
mod windows;

#[cfg(test)]
mod tests;

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::{env, fs, io};

use concord_proto::types::MitmCertificateInfo;
use concord_proto::ApiError;
use futures_util::future::{BoxFuture, FutureExt};
use rustls::pki_types::pem::PemObject;
use rustls::pki_types::CertificateDer;
use serde::Serialize;

use super::platform::Platform;
use super::session::token;
use crate::files::write_private;
use linux::Linux;

/// Whom the leaf is for that a system is given to verify.
pub(crate) const LEAF_HOST: &str = "mitm-check.flclash.invalid";

/// In PEM, and signed only once it is awaited.
pub(crate) type Leaf = BoxFuture<'static, Result<String, ApiError>>;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "TrustState"))]
#[serde(rename_all = "snake_case")]
pub(crate) enum Trust {
    NotGenerated,
    NotInstalled,
    /// Some programs do not trust it, or none does though it is installed.
    Untrusted,
    Ready,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct TrustCheck {
    pub trust: Trust,
    /// Of Linux alone, as are the next two: browsers without the CA, by name.
    pub missing_stores: Vec<String>,
    pub untrusted_stores: Vec<String>,
    pub certutil_install: Option<String>,
}

impl From<Trust> for TrustCheck {
    fn from(trust: Trust) -> Self {
        TrustCheck {
            trust,
            missing_stores: vec![],
            untrusted_stores: vec![],
            certutil_install: None,
        }
    }
}

pub(crate) struct Ca {
    pub fingerprint: String,
    subject: String,
    pem: String,
    der: CertificateDer<'static>,
}

impl Ca {
    pub fn read(info: MitmCertificateInfo) -> Result<Self, ApiError> {
        let der = CertificateDer::from_pem_slice(info.pem.as_bytes());
        let der = der.map_err(|error| ApiError::internal(format!("the CA: {error}")))?;
        Ok(Ca {
            fingerprint: info.fingerprint,
            subject: info.subject,
            pem: info.pem,
            der,
        })
    }

    fn is_in(&self, certificates: &[u8]) -> bool {
        let mut found = CertificateDer::pem_slice_iter(certificates).flatten();
        found.any(|certificate| certificate == self.der)
    }
}

pub(crate) trait TrustStore: Send + Sync {
    fn check<'a>(&'a self, ca: &'a Ca, leaf: Leaf) -> BoxFuture<'a, Result<TrustCheck, ApiError>>;

    /// Done only where `check` then finds it trusted, whatever the tools say.
    fn install<'a>(&'a self, ca: &'a Ca, leaf: Leaf) -> BoxFuture<'a, Result<(), ApiError>>;

    fn holds<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, Result<bool, ApiError>>;

    /// What went wrong is logged, and `holds` tells what is left.
    fn remove<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, ()>;
}

pub(super) enum Kind {
    MacOs { home: PathBuf },
    Windows,
    Linux(Linux),
}

pub(crate) struct Store<P> {
    pub(super) platform: Arc<P>,
    pub(super) kind: Kind,
}

impl<P: Platform> Store<P> {
    pub fn new(platform: Arc<P>) -> Self {
        let home = || PathBuf::from(env::var_os("HOME").unwrap_or_default());
        let kind = if cfg!(windows) {
            Kind::Windows
        } else if cfg!(target_os = "macos") {
            Kind::MacOs { home: home() }
        } else {
            let path = env::var_os("PATH").unwrap_or_default();
            Kind::Linux(Linux::new(Path::new("/"), home(), path))
        };
        Store { platform, kind }
    }
}

impl<P: Platform> TrustStore for Store<P> {
    fn check<'a>(&'a self, ca: &'a Ca, leaf: Leaf) -> BoxFuture<'a, Result<TrustCheck, ApiError>> {
        let platform = &*self.platform;
        match &self.kind {
            Kind::MacOs { .. } => macos::check(platform, ca, leaf).boxed(),
            Kind::Windows => windows::check(platform, ca).boxed(),
            Kind::Linux(linux) => linux.check(platform, ca).boxed(),
        }
    }

    fn install<'a>(&'a self, ca: &'a Ca, leaf: Leaf) -> BoxFuture<'a, Result<(), ApiError>> {
        let platform = &*self.platform;
        let installed = async move {
            let failed = match &self.kind {
                Kind::MacOs { home } => macos::install(platform, home, ca).await?,
                Kind::Windows => windows::install(platform, ca).await,
                Kind::Linux(linux) => linux.install(platform, ca).await?,
            };
            match (self.check(ca, leaf).await, failed) {
                (Ok(check), _) if check.trust == Trust::Ready => Ok(()),
                (_, Some(failed)) => Err(failed),
                (Ok(_), None) => Err(not_taken()),
                (Err(error), None) => Err(error),
            }
        };
        installed.boxed()
    }

    fn holds<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, Result<bool, ApiError>> {
        let platform = &*self.platform;
        match &self.kind {
            Kind::MacOs { .. } => macos::holds(platform, ca).boxed(),
            Kind::Windows => windows::holds(platform, ca).boxed(),
            Kind::Linux(linux) => linux.holds(platform, ca).boxed(),
        }
    }

    fn remove<'a>(&'a self, ca: &'a Ca) -> BoxFuture<'a, ()> {
        let platform = &*self.platform;
        match &self.kind {
            Kind::MacOs { home } => macos::remove(platform, home, ca).boxed(),
            Kind::Windows => windows::remove(platform, ca).boxed(),
            Kind::Linux(linux) => linux.remove(platform, ca).boxed(),
        }
    }
}

fn failed(why: impl Into<String>) -> ApiError {
    ApiError::rejected_because("trust_failed", why)
}

fn not_taken() -> ApiError {
    let message = "the system's store did not take the CA";
    ApiError::rejected_because("trust_system_store", message)
}

async fn attempt<P: Platform>(platform: &P, program: &str, given: &[&str]) -> Option<ApiError> {
    let (ended, why) = match platform.run(program, given, None).await {
        Ok(done) if done.code == Some(0) => return None,
        Ok(done) => (format!("{:?}", done.code), done.stderr.trim().to_owned()),
        Err(error) => ("not run".into(), error.to_string()),
    };
    platform.log(&format!("{program} {}: {ended} {why}", given.join(" ")));
    (!why.is_empty()).then(|| failed(why))
}

/// For a tool that takes a certificate only from a file. Gone when dropped.
struct Written(PathBuf);

impl Written {
    fn new(pem: &str) -> Result<Self, ApiError> {
        let file = Written(env::temp_dir().join(format!("flclash-ca-{}.pem", token())));
        write_private(&file.0, pem.as_bytes())?;
        Ok(file)
    }

    fn path(&self) -> String {
        self.0.to_string_lossy().into_owned()
    }
}

impl Drop for Written {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

fn not_run(program: &str) -> impl FnOnce(io::Error) -> ApiError + '_ {
    move |error| ApiError::internal(format!("{program}: {error}"))
}

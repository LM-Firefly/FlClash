use std::sync::Arc;

use concord_proto::types::{MitmCertificate, MitmIssueParams, MitmPem};
use concord_proto::ApiError;
use futures_util::future::FutureExt;
use serde::Serialize;
use tokio::sync::watch::{self, error::RecvError};

use super::app::App;
use super::control::Engine;
use super::running::trusted;
use crate::api::commands;
use crate::desktop::trust::{Ca, Leaf, Trust, TrustCheck, TrustStore, LEAF_HOST};
use crate::queries::Empty;
use crate::updates::{no_core, Now};

#[derive(Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "TrustInstalled")
)]
#[serde(rename_all = "snake_case")]
enum Installed {
    Installed,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "TrustRemoval"))]
#[serde(rename_all = "snake_case")]
enum Removal {
    Removed,
    Failed,
}

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "TrustRegenerated")
)]
struct Regenerated {
    removed: bool,
}

// None takes a certificate, a path or a command: the CA is the Core's own.
commands! {
    "trust.check": Empty => TrustCheck = |engine, _| engine.check_trust();
    "trust.install": Empty => Option<Installed> = |engine, _| engine.install_ca();
    "trust.regenerate": Empty => Regenerated = |engine, _| engine.regenerate_ca();
    "trust.remove": Empty => Option<Removal> = |engine, _| engine.remove_ca();
}

impl Engine {
    /// The user may have taken the CA out of the store while no Core ran, or no
    /// app.
    pub(super) async fn check_trust_by_itself(
        self: Arc<Self>,
        mut connected: watch::Receiver<Option<u64>>,
    ) {
        let mut app = self.app.subscribe();
        loop {
            let is_there = connected.borrow_and_update().is_some();
            if is_there && self.sources.settings().is_ok_and(|it| it.decrypts()) {
                if let Err(error) = self.clone().check_trust().await {
                    self.log(&format!("check the trust in the CA: {error}"));
                }
            }
            let is_open = tokio::select! {
                changed = connected.changed() => changed.is_ok(),
                came = came(&mut app) => came.is_ok(),
            };
            if !is_open {
                return;
            }
        }
    }

    async fn check_trust(self: Arc<Self>) -> Result<TrustCheck, ApiError> {
        let store = self.core.trust_store()?;
        let Some(ca) = self.ca().await? else {
            self.record_trusted(None).await?;
            return Ok(Trust::NotGenerated.into());
        };
        let check = store.check(&ca, self.leaf()).await?;
        let is_ready = check.trust == Trust::Ready;
        let trusted = is_ready.then_some(ca.fingerprint);
        self.record_trusted(trusted).await?;
        Ok(check)
    }

    /// None in a developer's build, which leaves the store alone, and where there
    /// is no CA.
    async fn install_ca(self: Arc<Self>) -> Result<Option<Installed>, ApiError> {
        let store = self.core.trust_store()?;
        if self.sources.host.developer_build {
            return Ok(None);
        }
        let Some(ca) = self.ca().await? else {
            return Ok(None);
        };
        store.install(&ca, self.leaf()).await?;
        self.record_trusted(Some(ca.fingerprint)).await?;
        Ok(Some(Installed::Installed))
    }

    async fn remove_ca(self: Arc<Self>) -> Result<Option<Removal>, ApiError> {
        let store = self.core.trust_store()?;
        if self.sources.host.developer_build {
            return Ok(None);
        }
        let Some(ca) = self.ca().await? else {
            return Ok(None);
        };
        Ok(Some(match self.take_out(&*store, &ca).await {
            true => Removal::Removed,
            false => Removal::Failed,
        }))
    }

    /// Whether or not the old CA could be taken out, there is a new one.
    async fn regenerate_ca(self: Arc<Self>) -> Result<Regenerated, ApiError> {
        let store = self.core.trust_store()?;
        let removed = match self.ca().await? {
            Some(old) => {
                let found = store.check(&old, self.leaf()).await;
                // Without `certutil` no browser can be asked, now or later.
                let is_untold = found.is_ok_and(|check| {
                    check.trust == Trust::NotInstalled && check.certutil_install.is_some()
                });
                is_untold || self.take_out(&*store, &old).await
            }
            None => true,
        };
        self.make_ca().await?;
        Ok(Regenerated { removed })
    }

    /// Whether the store no longer has it.
    async fn take_out(self: &Arc<Self>, store: &dyn TrustStore, ca: &Ca) -> bool {
        let mut held = store.holds(ca).await;
        if matches!(held, Ok(true)) && !self.sources.host.developer_build {
            store.remove(ca).await;
            held = store.holds(ca).await;
        }
        let cleared = match held {
            Ok(false) => self.record_trusted(None).await,
            Ok(true) => return false,
            Err(error) => Err(error),
        };
        if let Err(error) = &cleared {
            self.log(&format!("take the CA out of the store: {error}"));
        }
        cleared.is_ok()
    }

    async fn ca(&self) -> Result<Option<Ca>, ApiError> {
        let core = self.sources.relay.caller().ok_or_else(no_core)?;
        let held = core.call("mitm.certificate", "{}");
        let held = held.result::<MitmCertificate>().await?;
        held.certificate.map(Ca::read).transpose()
    }

    fn leaf(&self) -> Leaf {
        let relay = self.sources.relay.clone();
        let issued = async move {
            let core = relay.caller().ok_or_else(no_core)?;
            let host = LEAF_HOST.to_owned();
            let params = serde_json::to_string(&MitmIssueParams { host });
            let params = params.map_err(|error| ApiError::internal(error.to_string()))?;
            let issued = core.call("mitm.issueCertificate", &params);
            Ok(issued.result::<MitmPem>().await?.pem)
        };
        issued.boxed()
    }

    async fn record_trusted(self: &Arc<Self>, fingerprint: Option<String>) -> Result<(), ApiError> {
        let recorded = self.change_settings(|_| trusted(fingerprint));
        recorded.await
    }
}

async fn came(app: &mut watch::Receiver<App>) -> Result<(), RecvError> {
    app.wait_for(|app| app.open == 0).await?;
    app.wait_for(|app| app.open > 0).await.map(drop)
}

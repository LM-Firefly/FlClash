use std::sync::Arc;

use concord_proto::{ApiError, ErrorObject};
use serde::Serialize;
use serde_json::Value as Json;

use super::control::Engine;
use super::saves;
use crate::backup::web_dav::is_same_account;
use crate::backup::Scratch;
use crate::restore::{self, Restore};
use crate::settings::effects::Effects;
use crate::updates::Due;

#[derive(Serialize)]
#[cfg_attr(
    test,
    derive(schemars::JsonSchema),
    schemars(rename = "RestoredBackup")
)]
pub(super) struct Restored {
    port_reset: Option<Json>,
    /// Why the consents were not all checked again. What was restored stays.
    recheck_error: Option<ErrorObject>,
}

impl Engine {
    pub(super) async fn restore(
        self: Arc<Self>,
        restore: Restore,
        staging: Option<Scratch>,
    ) -> Result<Restored, ApiError> {
        self.sources.state.run(|state| Ok(state.flush()?)).await?;
        self.core.run().restoring();
        let engine = self.clone();
        let stored = self.sources.state.change(move |state| {
            // Older than the restore, which only what is picked from now on is to outlast.
            let collected =
                saves::collect_saved(state, &engine.sources.accepted(), |_, _| false, true);
            let before = state.settings();
            let restored = collected.and_then(|()| restore::run(state, restore));
            drop(staging);
            engine.core.run().restored(restored.is_ok());
            let restored = restored?;
            let settings = state.settings();
            let effects = Effects::between(before.json(), settings.json());
            let [account, own] = [&settings, &before].map(|settings| settings.web_dav());
            let is_other_account = !is_same_account(account, own);
            engine.settings_changed(state, &before, effects.beside_the_config());
            Ok((restored, effects.switched, is_other_account))
        });
        let (restored, switched, is_other_account) = stored.await?;
        if is_other_account {
            self.spawn(self.clone().list_backups(true));
        }
        let mut rechecked = Ok(());
        if restored.rows {
            rechecked = self.updates.restored().await;
            let engine = self.clone();
            self.spawn(async move { engine.check(Due::Modules).await });
        }
        match switched {
            true => self.switched(),
            // Without force a pick that came with it would not reach the Core.
            false => self.core.run().apply_later(true),
        }
        let recheck_error = rechecked
            .err()
            .map(|ApiError { message, data }| ErrorObject {
                code: data.code(),
                message,
                data,
            });
        Ok(Restored {
            port_reset: restored.port_reset,
            recheck_error,
        })
    }
}

use std::sync::Arc;

use concord_proto::ApiError;
use serde_json::Value as Json;

use super::control::Engine;
use crate::recipe::Setup;

/// All that `Setup::own` reads, settings included.
const MADE_OF: [&str; 5] = [
    "currentProfileId",
    "patchClashConfig",
    "profiles",
    "tables",
    "tailscale",
];

impl Engine {
    pub(super) async fn follow_own(self: Arc<Self>) {
        loop {
            let seen = self.topics.rev();
            if let Err(error) = self.show_own().await {
                (self.sources.log)(&format!("what the profile has of its own: {error}"));
            }
            self.topics.changed(&MADE_OF, seen).await;
        }
    }

    pub(super) async fn apply_own(self: Arc<Self>) -> Result<(), ApiError> {
        let own = Some(self.show_own().await?);
        let shown = self.core.run().shown();
        if shown.status().tried == own {
            return Ok(());
        }
        shown.edit(|status| status.tried = own);
        self.core.apply(false).await
    }

    /// Runs what was stored with no editor of the app to leave.
    pub(crate) async fn run_stored(self: Arc<Self>, force: bool) -> Result<(), ApiError> {
        let own = self.show_own().await?;
        let run = self.core.run();
        run.shown().edit(|status| status.tried = Some(own));
        run.applied_later(force).await
    }

    /// Shown in the state's turn, so that what is shown last was read last.
    async fn show_own(&self) -> Result<Arc<Json>, ApiError> {
        let shown = self.core.run().shown().clone();
        let read = self.sources.state.run(move |state| {
            let setup = Setup::read_current(&state.database.conn, state.settings())?;
            let own = Arc::new(setup.own());
            shown.edit(|status| {
                status.own = Some(own.clone());
                // The first Core is given what is there as the host starts.
                status.tried.get_or_insert_with(|| own.clone());
            });
            Ok(own)
        });
        read.await
    }
}

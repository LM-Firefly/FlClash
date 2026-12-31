use std::sync::Arc;

use tokio::sync::watch;

use super::control::Begin;
use crate::desktop::Platform;

/// Each time the app comes, as another program may have taken them since.
pub(super) async fn claim<P: Platform>(
    mut begun: watch::Receiver<Option<Begin>>,
    platform: Arc<P>,
) {
    while begun.changed().await.is_ok() {
        let is_here = begun.borrow_and_update().is_some();
        if !is_here {
            continue;
        }
        if let Err(error) = platform.claim_links().await {
            platform.log(&format!("have links open the app: {error}"));
        }
    }
}

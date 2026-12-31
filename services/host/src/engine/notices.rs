//! What went wrong while nobody saw the app, by the system's notifications.

use std::sync::Arc;

use super::control::Engine;
use crate::desktop::Platform;
use crate::run::status::NoticeKind;

pub(super) async fn follow(engine: Arc<Engine>, platform: Arc<impl Platform>) {
    let shown = engine.core.run().shown().clone();
    let mut noticed = shown.noticed();
    let mut last = *noticed.borrow_and_update();
    while noticed.changed().await.is_ok() {
        for notice in shown.notices_after(last) {
            last = notice.id;
            // One may miss a banner in a window behind others.
            let is_seen = {
                let app = engine.app.borrow();
                app.shown && (app.focused || !matches!(notice.kind, NoticeKind::CoreLost))
            };
            if is_seen || engine.is_leaving() {
                continue;
            }
            if let Err(error) = platform.notify(notice.text).await {
                engine.log(&format!("no notification could be shown: {error}"));
                engine.app.send_modify(|app| {
                    if app.open == 0 {
                        app.untold = Some(notice.id);
                    }
                });
            }
        }
    }
}

use std::collections::BTreeMap;
use std::sync::Arc;

use tokio::sync::watch;
use tokio::task::spawn_blocking;

use super::control::Engine;
use super::running::AUTOSTART;
use crate::desktop::{LoginItem, Platform};

/// Has the system start the app at login as the setting says. One the user
/// turned off or removed in the system stays so until they turn it on in the app.
pub(super) async fn follow<P: Platform>(
    engine: Arc<Engine>,
    platform: Arc<P>,
    shows: watch::Sender<Option<bool>>,
) {
    let mut settings = engine.sources.settings.subscribe();
    let mut asked = engine.autostart_asked.subscribe();
    let mut answered = 0;
    let mut held = None;
    let mut is_due = false;
    while !engine.is_leaving() {
        let asks = *asked.borrow_and_update();
        let wanted = settings
            .borrow_and_update()
            .as_ref()
            .map(|(settings, _)| settings.starts_by_itself());
        if let Some(wanted) = wanted.filter(|_| is_due || asks != answered || wanted != held) {
            let (platform, is_asked) = (platform.clone(), asks != answered);
            let is_changed = held.is_some_and(|held| held != wanted);
            let settled = spawn_blocking(move || {
                match (platform.login_item(), wanted) {
                    _ if is_asked => platform.set_autostart(wanted),
                    (LoginItem::Absent, true) if is_changed => platform.set_autostart(true),
                    (LoginItem::On, false) => platform.set_autostart(false),
                    (LoginItem::Stale, true) => platform.repoint_autostart(),
                    _ => {}
                }
                let item = platform.login_item();
                let is_on = item == LoginItem::On;
                let is_users = match item {
                    LoginItem::Off => true,
                    LoginItem::Absent => !is_changed,
                    LoginItem::Stale | LoginItem::On => false,
                };
                if is_on != wanted && (is_asked || !is_users) {
                    platform.log(&format!(
                        "the start at login was not set to {wanted}: {item:?}"
                    ));
                }
                is_on
            });
            if let Ok(is_on) = settled.await {
                let topic = BTreeMap::from([AUTOSTART.showing(&Some(is_on))]);
                engine.topics.publish(topic);
                shows.send_replace(Some(is_on));
            }
            (answered, held) = (asks, Some(wanted));
        }
        is_due = false;
        let changed = tokio::select! {
            changed = settings.changed() => changed,
            changed = asked.changed() => changed,
            () = engine.app_came.notified() => {
                is_due = true;
                Ok(())
            }
        };
        if changed.is_err() {
            return;
        }
    }
}

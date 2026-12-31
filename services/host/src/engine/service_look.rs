//! What Android's service shows, which is kept in a file for while no host is there.

use std::collections::BTreeMap;
use std::sync::Arc;

use serde::Serialize;
use serde_json::json;

use super::control::Engine;
use crate::files::write_text;
use crate::record::Record;
use crate::schema::PROFILES;
use crate::state::State;
use crate::Result;

const TOPIC: &str = "service_look";
const FILE: &str = "service.json";
const MADE_OF: [&str; 4] = [
    "appSettingProps",
    "currentProfileId",
    "patchClashConfig",
    "profiles",
];

/// `SharedState` in Android's `models/State.kt`.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Look {
    current_profile_name: String,
    only_statistics_proxy: bool,
    show_stop_action: bool,
    mitm: bool,
    start_tip: &'static str,
    stop_tip: &'static str,
    stop_text: &'static str,
    paused_on: &'static str,
    resumes_on_leave: &'static str,
    keep_running: &'static str,
    suspended: &'static str,
    running: &'static str,
    not_running: &'static str,
    cellular_network: &'static str,
    wired_network: &'static str,
}

impl Engine {
    pub(super) async fn follow_look(self: Arc<Self>) {
        let mut language = self.sources.language.subscribe();
        let mut seen = 0;
        loop {
            tokio::select! {
                () = self.topics.changed(&MADE_OF, seen) => {}
                Ok(()) = language.changed() => {}
            }
            seen = self.topics.rev();
            let engine = self.clone();
            let shown = self
                .sources
                .state
                .run(move |state| Ok(engine.show_look(state)?));
            if let Err(error) = shown.await {
                self.log(&format!("what the service shows: {error}"));
            }
        }
    }

    /// Written in the state's turn, after which the data may be erased.
    pub(super) fn show_look(&self, state: &State) -> Result<()> {
        let settings = state.settings();
        let texts = self.sources.texts(&settings);
        let current = settings.current_profile();
        let row = current.map(|id| Record::find(&state.database.conn, &PROFILES, id));
        let row = row.transpose()?.flatten();
        let app = settings.app();
        let look = json!(Look {
            current_profile_name: row.map_or(String::new(), |row| row.text("label").to_owned()),
            only_statistics_proxy: app["onlyStatisticsProxy"] == true,
            show_stop_action: app["showNotificationStopAction"] == true,
            mitm: settings.decrypts(),
            start_tip: texts.start_vpn,
            stop_tip: texts.stop_vpn,
            stop_text: texts.stop,
            paused_on: texts.paused_on,
            resumes_on_leave: texts.resumes_on_leave,
            keep_running: texts.keep_running,
            suspended: texts.suspended,
            running: texts.running,
            not_running: texts.not_running,
            cellular_network: texts.cellular,
            wired_network: texts.wired,
        });
        let look = look.to_string();
        self.topics.publish(BTreeMap::from([(TOPIC, look.clone())]));
        write_text(&self.sources.host.home.join(FILE), &look)
    }
}

use std::collections::BTreeMap;
use std::sync::Arc;

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde_json::Value as Json;
use tokio::sync::Mutex;

use super::control::Engine;
use super::sources::Sources;
use crate::making::on_parse_stack;
use crate::recipe::vpn;
use crate::run::status::Shown;
use crate::topics::Topics;
use crate::updates::Now;

const TOPIC: &str = "vpn_options";
const MADE_OF: [&str; 4] = ["networkProps", "patchClashConfig", "tables", "vpnProps"];

pub(crate) struct VpnOptions {
    sources: Arc<Sources>,
    topics: Arc<Topics>,
    /// One at a time, so that what is shown last was made of the last edit.
    making: Mutex<()>,
    last: std::sync::Mutex<Last>,
}

#[derive(Default)]
struct Last {
    made: Json,
    set_up: Option<Json>,
}

impl VpnOptions {
    pub fn new(sources: Arc<Sources>, topics: Arc<Topics>) -> Self {
        let options = VpnOptions {
            sources,
            topics,
            making: Mutex::default(),
            last: Default::default(),
        };
        // Until the first are made, and on a desktop, whose Core has the TUN.
        options.show(&Json::Null);
        options
    }

    fn show(&self, options: &Json) {
        let options = BTreeMap::from([(TOPIC, options.to_string())]);
        self.topics.publish(options);
    }

    pub async fn make(&self) -> Result<Json, ApiError> {
        let _making = self.making.lock().await;
        let read = self.sources.state().run(|state| {
            let settings = state.settings();
            let modules = vpn::enabled_modules(&state.database.conn, &settings)?;
            Ok((settings, modules))
        });
        let (settings, modules) = read.await?;
        let bypasses = settings.network()["bypassPrivateRoute"] == true;
        let fake_ip = match bypasses {
            true => self.sources.fake_ip().await?,
            false => vec![],
        };
        let host = self.sources.host().clone();
        let making = on_parse_stack(move || {
            let mut warnings = vec![];
            let options = vpn::options(&host, &settings, &modules, &fake_ip, &mut warnings);
            (options, warnings)
        });
        let (options, warnings) = making.await?;
        let log = &self.sources.log;
        warnings.iter().for_each(|warning| log(warning));
        self.show(&options);
        self.compare(|last| last.made = options.clone());
        Ok(options)
    }

    /// A developer's build runs beside the installed app, and leaves the system alone.
    pub fn is_without_service(&self) -> bool {
        self.sources.host.developer_build
    }

    pub fn own_app(&self) -> &str {
        &self.sources.own_app
    }

    /// Before Android 10 a VPN names no proxy, and the Core cannot tell whose
    /// apps are in it.
    pub fn may_name_proxy(&self) -> bool {
        self.sources.sdk_int >= Some(29)
    }

    pub fn set_up_with(&self, options: Option<Json>) {
        self.compare(|last| last.set_up = options);
    }

    fn compare(&self, change: impl FnOnce(&mut Last)) {
        let mut last = lock(&self.last);
        change(&mut last);
        let effective = vpn::effective(&last.made);
        let set_up = last.set_up.as_ref();
        let is_stale = set_up.is_some_and(|options| vpn::effective(options) != effective);
        if let Some(shown) = self.sources.status.get() {
            shown.edit(|status| status.stale = is_stale);
        }
    }
}

impl Engine {
    /// Made again with each apply too, which may have downloaded the profile.
    pub(super) async fn follow_vpn_options(self: Arc<Self>, shown: Arc<Shown>) {
        let mut applies = shown.applies();
        loop {
            let seen = self.topics.rev();
            if let Err(error) = self.options.make().await {
                (self.sources.log)(&format!("the VPN options: {error}"));
            }
            tokio::select! {
                () = self.topics.changed(&MADE_OF, seen) => {}
                Ok(()) = applies.changed() => {}
            }
        }
    }
}

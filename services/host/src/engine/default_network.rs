use std::collections::BTreeMap;
use std::sync::Mutex;

use concord_common::sync::lock;
use serde::{Deserialize, Serialize};

use super::control::{tell, Command, Engine};
use crate::api::Topic;

#[derive(Default)]
pub(crate) struct DefaultNetwork(Mutex<Last>);

#[derive(Default)]
struct Last {
    number: u64,
    had_vpn: Option<bool>,
}

#[derive(Clone, Copy, Deserialize)]
pub(super) struct Told {
    pub wifi: bool,
    pub vpn: bool,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema))]
pub(crate) struct NetworkReport {
    /// Another number is another report, which may say the same of another network.
    number: u64,
    wifi: bool,
    vpn: bool,
}

pub(crate) const NETWORK: Topic<Option<NetworkReport>> = Topic::new("network");

pub(super) fn find(name: &str) -> Option<Command> {
    (name == "run.default_network").then(|| {
        tell(|engine, _, told| {
            engine.default_network(told);
            Ok(())
        })
    })
}

impl DefaultNetwork {
    /// By the next app's first report the network may be another, which the Core has followed
    /// where a VPN is up.
    pub fn app_gone(&self) {
        lock(&self.0).had_vpn = Some(false);
    }
}

impl Last {
    fn take(&mut self, Told { wifi, vpn }: Told) -> (NetworkReport, bool) {
        self.number += 1;
        let number = self.number;
        // The run's own tunnel turns it too, which the Core tells itself.
        let has_moved = self.had_vpn.replace(vpn) == Some(vpn);
        (NetworkReport { number, wifi, vpn }, has_moved)
    }
}

impl Engine {
    pub(super) fn default_network(&self, told: Told) {
        let mut last = lock(&self.default_network.0);
        let (report, has_moved) = last.take(told);
        self.topics
            .publish(BTreeMap::from([NETWORK.showing(&Some(report))]));
        if has_moved {
            self.probes.network_changed();
        }
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::{DefaultNetwork, Last, Told};
    use crate::tests::golden;

    fn moved(last: &mut Last, vpn: bool) -> bool {
        last.take(Told { wifi: true, vpn }).1
    }

    /// `NetworkReportsTest.kt` and `test/host/run_test.dart` read the same sample.
    #[test]
    fn a_report_is_numbered_as_the_app_reads_it() {
        let sample = golden("wire/network");
        let told: Told = serde_json::from_value(sample["told"].clone()).unwrap();
        let mut last = Last::default();
        assert_eq!(json!(last.take(told).0), sample["topic"]);
        assert_eq!(last.take(told).0.number, 2);
    }

    #[test]
    fn a_turn_of_the_vpn_is_no_other_network() {
        let mut last = Last::default();
        let seen = [false, false, true, true, false].map(|vpn| moved(&mut last, vpn));
        assert_eq!(seen, [false, true, false, true, false]);
    }

    #[test]
    fn an_app_that_comes_back_to_a_vpn_moves_nothing() {
        for vpn in [true, false] {
            let network = DefaultNetwork::default();
            moved(&mut network.0.lock().unwrap(), vpn);
            network.app_gone();
            assert_eq!(moved(&mut network.0.lock().unwrap(), vpn), !vpn);
        }
    }
}

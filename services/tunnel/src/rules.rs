use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Action {
    #[default]
    Run,
    Pause,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(
    feature = "schema",
    derive(schemars::JsonSchema),
    schemars(rename = "NetworkKind")
)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Wifi,
    Cellular,
    Ethernet,
    Other,
}

/// Below any VPN. A Wi-Fi without an `ssid` has a name that cannot be read.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(
    feature = "schema",
    derive(schemars::JsonSchema),
    schemars(rename = "CurrentNetwork")
)]
pub struct Network {
    pub kind: Kind,
    pub ssid: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rule {
    pub kind: Option<Kind>,
    pub ssid: Option<String>,
    pub action: Action,
}

impl Network {
    /// Whether leaving it can be told from staying.
    pub fn has_name(&self) -> bool {
        self.kind != Kind::Wifi || self.ssid.is_some()
    }
}

impl Rule {
    fn holds_in(&self, network: &Network) -> bool {
        self.kind.is_none_or(|kind| kind == network.kind)
            && (self.ssid.is_none() || self.ssid == network.ssid)
    }
}

#[derive(Clone, Debug, Default)]
pub struct Pausing {
    pub rules: Option<Vec<Rule>>,
    pub network: Option<Network>,
    /// The last there was, which the rules judge.
    pub judged: Option<Network>,
    pub resumed: Option<Network>,
}

impl Pausing {
    fn is_ruled_out(&self) -> bool {
        let judged = self.rules.as_deref().zip(self.judged.as_ref());
        let held = judged.and_then(|(rules, at)| rules.iter().find(|rule| rule.holds_in(at)));
        held.is_some_and(|rule| rule.action == Action::Pause)
    }

    pub fn is_paused(&self) -> bool {
        self.resumed.is_none() && self.is_ruled_out()
    }

    pub fn moved(&mut self, network: Option<Network>) {
        if network.is_some() {
            if self.resumed != network {
                self.resumed = None;
            }
            self.judged.clone_from(&network);
        }
        self.network = network;
    }

    pub fn ruled(&mut self, rules: Option<Vec<Rule>>) {
        let before = self.is_ruled_out();
        self.rules = rules;
        if self.is_ruled_out() != before {
            self.resumed = None;
        }
    }

    /// Whether the run goes on, which it does not where leaving cannot be told.
    pub fn resume(&mut self) -> bool {
        if self.is_paused() {
            self.resumed = self.network.clone().filter(Network::has_name);
        }
        !self.is_paused()
    }
}

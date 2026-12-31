//! The pause of a run in a network whose rule says so, where the system has no
//! on-demand rules that would bring a VPN back: this one stays up and sends its
//! traffic direct.

use std::cell::RefCell;
use std::rc::Rc;
use std::time::Duration;

use serde_json::json;
use tokio::sync::mpsc::UnboundedReceiver;
use tokio::time::timeout;

use crate::error::Result;
use crate::network::Physical;
use crate::platform::{Ask, Asks};
use crate::rules::{Kind, Network, Pausing};
use crate::session::Session;
use crate::store::{OnDemandInput, Pause, Store};

const NAME_LIMIT: Duration = Duration::from_secs(1);

pub(crate) enum Change {
    Moved(Option<Physical>),
    Ruled(OnDemandInput),
    Resume(bool),
}

pub(crate) struct OnDemand {
    session: Rc<Session>,
    asks: Rc<Asks>,
    store: Rc<RefCell<Store>>,
    mode: String,
    physical: Option<Physical>,
    pausing: Pausing,
    in_force: Option<bool>,
}

impl OnDemand {
    pub fn new(
        session: Rc<Session>,
        asks: Rc<Asks>,
        store: Rc<RefCell<Store>>,
        input: OnDemandInput,
        physical: Option<Physical>,
    ) -> Self {
        Self {
            session,
            asks,
            store,
            mode: input.mode,
            physical,
            pausing: Pausing {
                rules: input.rules,
                ..Pausing::default()
            },
            in_force: None,
        }
    }

    /// Fails when the Core refuses the mode, so no run starts in the wrong one.
    pub async fn start(&mut self) -> Result<()> {
        self.look().await;
        self.enforce().await
    }

    pub async fn follow(mut self, mut changes: UnboundedReceiver<Change>) {
        while let Some(change) = changes.recv().await {
            self.change(change).await;
            if let Err(error) = self.enforce().await {
                let message = format!("Following the on-demand rules: {}", error.message);
                self.asks.log(&message);
            }
        }
    }

    pub fn state(&self) -> Pause {
        Pause {
            paused: self.pausing.is_paused(),
            network: self.pausing.network.clone(),
            resumed: self.pausing.resumed.is_some(),
        }
    }

    async fn change(&mut self, change: Change) {
        match change {
            Change::Moved(physical) => {
                self.physical = physical;
                self.look().await;
            }
            Change::Ruled(input) => {
                self.mode = input.mode;
                self.pausing.ruled(input.rules);
                self.look().await;
            }
            Change::Resume(false) => self.pausing.resumed = None,
            Change::Resume(true) => {
                self.pausing.resume();
            }
        }
    }

    async fn look(&mut self) {
        let network = self.named().await;
        self.pausing.moved(network);
    }

    async fn named(&self) -> Option<Network> {
        let kind = self.physical.as_ref()?.kind?;
        let is_read = kind == Kind::Wifi && self.pausing.rules.is_some();
        let ssid = if is_read { self.name().await } else { None };
        Some(Network { kind, ssid })
    }

    async fn name(&self) -> Option<String> {
        let answered = timeout(NAME_LIMIT, self.asks.ask(Ask::WifiName)).await;
        let failed = match answered {
            Ok(Ok(answer)) => return answer.name,
            Ok(Err(error)) => error.message,
            Err(_) => format!("No answer in {} ms", NAME_LIMIT.as_millis()),
        };
        self.asks
            .log(&format!("Reading the name of the Wi-Fi: {failed}"));
        None
    }

    /// The app must not take the paused mode for the user's, so it hears of a
    /// pause first and of its end last.
    async fn enforce(&mut self) -> Result<()> {
        let paused = self.pausing.is_paused();
        if paused {
            self.publish()?;
        }
        if self.in_force != Some(paused) {
            let mode = if paused { "direct" } else { &self.mode };
            let patch = json!({ "mode": mode });
            self.session.call("config.patch", Some(&patch)).await?;
            let is_flip = self.in_force.is_some();
            self.in_force = Some(paused);
            if is_flip {
                // The open connections keep the way they were made on.
                let all = json!({ "all": true });
                self.session.call("connection.close", Some(&all)).await?;
            }
        }
        if !paused {
            self.publish()?;
        }
        Ok(())
    }

    fn publish(&self) -> Result<()> {
        if self.store.borrow_mut().pause(&self.state())? {
            self.asks.tell(Ask::Changed);
        }
        Ok(())
    }
}

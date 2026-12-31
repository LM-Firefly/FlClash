//! The VPN of an Android app, or its service alone, which the app's own code
//! sets up as the topic `ground` says and tells what became of it.

use std::collections::BTreeMap;
use std::future::pending;
use std::io;
use std::net::{Ipv4Addr, SocketAddr, TcpListener};
use std::sync::Arc;

use concord_proto::types::ServiceFault;
use concord_proto::ApiError;
use rand::RngExt;
use serde::Deserialize;
use serde_json::{json, Value as Json};
use tokio::sync::watch;
use tunnel::ground::{keep_own_app, Outcome, Steps, Tell};

use super::control::{tell, Command};
use super::vpn::VpnOptions;
use crate::run::{Ground, Loss, Rights};
use crate::topics::Topics;

const TOPIC: &str = "ground";

type VpnSteps = Steps<Json, ServiceFault>;

#[derive(Deserialize)]
struct Screen {
    on: bool,
}

#[derive(Deserialize)]
struct AlwaysOn {
    on: bool,
}

pub(super) fn find(name: &str) -> Option<Command> {
    Some(match name {
        "ground.tell" => tell(|engine, _, told: Tell| {
            engine.service.change(|steps| steps.told(told));
            Ok(())
        }),
        "ground.always_on" => tell(|engine, _, AlwaysOn { on }| {
            engine.core.run().listening().stays_up(on);
            Ok(())
        }),
        "ground.screen" => tell(|engine, _, Screen { on }| {
            let screen = &engine.service.screen;
            screen.send_if_modified(|last| std::mem::replace(last, on) != on);
            Ok(())
        }),
        _ => return None,
    })
}

pub(crate) struct Service {
    options: Arc<VpnOptions>,
    topics: Arc<Topics>,
    steps: watch::Sender<VpnSteps>,
    /// Closed while nobody follows the topic, who takes down what was up as they leave,
    /// or `system_work`.
    pub followed: watch::Sender<()>,
    pub screen: watch::Sender<bool>,
}

impl Service {
    pub fn new(options: Arc<VpnOptions>, topics: Arc<Topics>) -> Self {
        Service {
            options,
            topics,
            steps: watch::Sender::default(),
            followed: watch::Sender::default(),
            screen: watch::Sender::new(true),
        }
    }

    /// One the user asks for as well is not quiet any more.
    pub fn start(&self, quiet: bool) {
        self.change(|steps| steps.set_quiet(quiet));
    }

    fn change(&self, change: impl FnOnce(&mut VpnSteps)) {
        self.steps.send_modify(|steps| {
            let before = steps.id();
            change(steps);
            if let Some(asked) = steps.asked().filter(|_| steps.id() != before) {
                let asked = serde_json::to_string(&asked).expect("a topic has text keys");
                self.topics.publish(BTreeMap::from([(TOPIC, asked)]));
            }
        });
    }

    async fn set_up(&self, mut options: Json, paused: bool) -> Result<(), Option<ApiError>> {
        let vpn = options["enable"] == true;
        name_own_app(&mut options, self.options.own_app());
        self.change(|steps| steps.set_up(options, vpn, paused));
        match self.once(|steps| steps.outcome().is_some()).await {
            Some(outcome @ (Outcome::Quietly | Outcome::Denied | Outcome::Failed(_))) => {
                Err(why(outcome))
            }
            _ => Ok(()),
        }
    }

    /// What became of the set-up, once `is_it` holds.
    async fn once(&self, is_it: impl Fn(&VpnSteps) -> bool) -> Option<Outcome<ServiceFault>> {
        let mut steps = self.steps.subscribe();
        let steps = steps.wait_for(|steps| is_it(steps)).await.ok()?;
        steps.outcome().cloned()
    }
}

fn why(outcome: Outcome<ServiceFault>) -> Option<ApiError> {
    match outcome {
        Outcome::Denied => Some(ApiError::rejected_because(
            "vpn_permission",
            "VPN permission required.",
        )),
        Outcome::Failed(failed) => Some(ApiError::rejected_because(&failed.code, failed.message)),
        Outcome::Up | Outcome::Quietly | Outcome::Broke(_) => None,
    }
}

fn name_own_app(options: &mut Json, own_app: &str) {
    let access = &mut options["accessControlProps"];
    let mut names = |list: &str| match access[list].take() {
        Json::Array(names) => names,
        _ => vec![],
    };
    let (mut selected, mut rejected) = (names("acceptList"), names("rejectList"));
    keep_own_app(json!(own_app), &mut selected, &mut rejected);
    access["acceptList"] = selected.into();
    access["rejectList"] = rejected.into();
}

/// Nobody listens there, not even this app in another space of the device.
fn unused_address() -> io::Result<SocketAddr> {
    let port = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?
        .local_addr()?
        .port();
    let [b, c, d] = rand::rng().random::<[u8; 3]>();
    Ok((Ipv4Addr::new(127, b.max(1), c, d.clamp(1, 254)), port).into())
}

impl Ground for Arc<Service> {
    async fn raise(&self) -> Result<Option<SocketAddr>, Option<ApiError>> {
        if self.options.is_without_service() {
            return Ok(None);
        }
        let mut options = self.options.make().await?;
        self.options.set_up_with(Some(options.clone()));
        let has_proxy = options["enable"] == true
            && options["systemProxy"] == true
            && self.options.may_name_proxy();
        let system_proxy = has_proxy.then(unused_address).transpose();
        let system_proxy = system_proxy.map_err(|error| ApiError::internal(error.to_string()))?;
        if let Some(address) = system_proxy {
            options["proxyHost"] = json!(address.ip());
            options["proxyPort"] = json!(address.port());
        }
        self.set_up(options, false).await?;
        Ok(system_proxy)
    }

    async fn pause(&self) -> Result<(), Option<ApiError>> {
        if self.options.is_without_service() {
            return Ok(());
        }
        let options = self.options.make().await?;
        self.options.set_up_with(None);
        self.set_up(options, true).await
    }

    async fn lower(&self) -> Result<(), ApiError> {
        self.options.set_up_with(None);
        let mut was_up = false;
        self.change(|steps| was_up = steps.leave());
        // A start may be taken back before it came to this.
        if !was_up {
            return Ok(());
        }
        let mut steps = self.steps.subscribe();
        let left = async {
            let steps = steps.wait_for(|steps| steps.left().is_some()).await.ok()?;
            steps.left()?.err().cloned()
        };
        let failed = tokio::select! {
            failed = left => failed,
            () = self.followed.closed() => None,
        };
        failed
            .map(Outcome::Failed)
            .and_then(why)
            .map_or(Ok(()), Err)
    }

    async fn ended(&self) -> Option<Loss> {
        let is_over = |steps: &VpnSteps| steps.outcome().is_some_and(Outcome::is_over);
        let is_up = self.steps.borrow().may_be_up();
        let outcome = tokio::select! {
            outcome = self.once(is_over) => outcome,
            () = self.followed.closed(), if is_up => return None,
        };
        match outcome {
            Some(Outcome::Broke(fault)) => Some(Loss::Broke(fault)),
            Some(outcome) => why(outcome).map(Loss::Refused),
            None => pending().await,
        }
    }
}

impl Rights for Service {
    async fn may_have_tun(&self, wanted: bool) -> bool {
        wanted
    }

    fn tun_failed(&self, fault: &ServiceFault) {
        self.change(|steps| steps.broke(fault.clone()));
    }
}

//! The steps in which an Android app's VPN, or its service alone, is set up and taken down, and what the
//! answers of the app's own code mean for the run.

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq)]
pub enum Outcome<F> {
    Up,
    /// Over, and the user is not to be told.
    Quietly,
    Denied,
    Failed(Failed),
    Broke(F),
}

impl<F> Outcome<F> {
    pub fn is_over(&self) -> bool {
        !matches!(self, Outcome::Up)
    }
}

#[derive(Clone, Debug, PartialEq, Deserialize)]
pub struct Failed {
    pub code: String,
    pub message: String,
}

#[derive(Default, Deserialize)]
pub struct Given {
    notifications: Option<String>,
    vpn: Option<bool>,
}

#[derive(Deserialize)]
#[serde(tag = "tell", rename_all = "camelCase")]
pub enum Tell {
    Answer {
        id: u64,
        ok: Option<Given>,
        failed: Option<Failed>,
    },
    /// The service that `establish` of this `id` set up is gone, or another app took the VPN.
    Lost { id: u64 },
}

#[derive(Serialize)]
#[serde(tag = "ask", rename_all = "camelCase")]
enum Ask<'a, O> {
    Permission,
    Consent { quiet: bool },
    Establish { options: &'a O, paused: bool },
    Leave,
}

#[derive(Serialize)]
pub struct Asked<'a, O> {
    id: u64,
    #[serde(flatten)]
    ask: Ask<'a, O>,
}

#[derive(Clone, Copy)]
enum Next {
    Permission,
    Consent,
    Establish,
}

impl Next {
    fn past_permission(vpn: bool) -> Self {
        match vpn {
            true => Next::Consent,
            false => Next::Establish,
        }
    }
}

enum Goal<O> {
    Nothing,
    Up {
        options: O,
        vpn: bool,
        paused: bool,
        next: Next,
    },
    Leave {
        failed: Option<Failed>,
    },
}

/// `O` is the options of a service, and `F` a fault of the Core's tunnel.
pub struct Steps<O, F> {
    /// Changes with what is asked, so that news of something else is not taken for it.
    id: u64,
    goal: Goal<O>,
    quiet: bool,
    up_as_vpn: Option<bool>,
    outcome: Option<Outcome<F>>,
}

impl<O, F> Default for Steps<O, F> {
    fn default() -> Self {
        Steps {
            id: 0,
            goal: Goal::Nothing,
            quiet: false,
            up_as_vpn: None,
            outcome: None,
        }
    }
}

impl<O, F> Steps<O, F> {
    pub fn id(&self) -> u64 {
        self.id
    }

    pub fn asked(&self) -> Option<Asked<'_, O>> {
        let ask = match &self.goal {
            Goal::Nothing => return None,
            Goal::Leave { .. } => Ask::Leave,
            Goal::Up {
                options,
                paused,
                next,
                ..
            } => match next {
                Next::Permission => Ask::Permission,
                Next::Consent => Ask::Consent { quiet: self.quiet },
                Next::Establish => Ask::Establish {
                    options,
                    paused: *paused,
                },
            },
        };
        Some(Asked { id: self.id, ask })
    }

    fn is_asked_up(&self) -> bool {
        matches!(self.goal, Goal::Up { .. })
    }

    pub fn may_be_up(&self) -> bool {
        !matches!(self.goal, Goal::Nothing)
    }

    /// None until what was up is down or could not be taken down.
    pub fn left(&self) -> Option<Result<(), &Failed>> {
        match &self.goal {
            Goal::Nothing => Some(Ok(())),
            Goal::Leave { failed } => failed.as_ref().map(Err),
            Goal::Up { .. } => None,
        }
    }

    pub fn outcome(&self) -> Option<&Outcome<F>> {
        self.outcome.as_ref()
    }

    pub fn set_up(&mut self, options: O, vpn: bool, paused: bool) {
        self.id += 1;
        self.outcome = None;
        self.goal = Goal::Up {
            options,
            vpn,
            paused,
            next: self.first(vpn),
        };
    }

    /// A wait for the user starts over, as what they may be asked is another now.
    pub fn set_quiet(&mut self, quiet: bool) {
        if std::mem::replace(&mut self.quiet, quiet) == quiet || self.outcome.is_some() {
            return;
        }
        if let Goal::Up {
            vpn,
            next: Next::Permission | Next::Consent,
            ..
        } = self.goal
        {
            self.ask(self.first(vpn));
        }
    }

    pub fn leave(&mut self) -> bool {
        let is_up = self.is_asked_up() || matches!(self.left(), Some(Err(_)));
        if is_up {
            self.id += 1;
            self.goal = Goal::Leave { failed: None };
            self.up_as_vpn = None;
            self.outcome = None;
        }
        is_up
    }

    pub fn told(&mut self, told: Tell) {
        match told {
            Tell::Answer { id, ok, failed } if id == self.id => {
                self.answered(failed.map_or_else(|| Ok(ok.unwrap_or_default()), Err));
            }
            Tell::Lost { id } if id == self.id => self.end(Outcome::Quietly),
            // It could not be taken down, and went by itself.
            Tell::Lost { .. } if matches!(self.left(), Some(Err(_))) => {
                self.outcome = Some(Outcome::Quietly);
            }
            Tell::Answer { .. } | Tell::Lost { .. } => {}
        }
    }

    pub fn broke(&mut self, fault: F) {
        self.end(Outcome::Broke(fault));
    }

    fn first(&self, vpn: bool) -> Next {
        if !self.quiet && self.up_as_vpn != Some(vpn) {
            Next::Permission
        } else {
            Next::past_permission(vpn)
        }
    }

    fn ask(&mut self, then: Next) {
        if let Goal::Up { next, .. } = &mut self.goal {
            *next = then;
            self.id += 1;
        }
    }

    /// An end holds over a success, whichever came first.
    fn end(&mut self, outcome: Outcome<F>) {
        let is_over = self.outcome.as_ref().is_some_and(Outcome::is_over);
        if self.is_asked_up() && !is_over {
            self.up_as_vpn = None;
            self.outcome = Some(outcome);
        }
    }

    fn answered(&mut self, answer: Result<Given, Failed>) {
        let Goal::Up { vpn, next, .. } = self.goal else {
            if self.may_be_up() {
                self.goal = match answer {
                    Ok(_) => Goal::Nothing,
                    Err(why) => Goal::Leave { failed: Some(why) },
                };
            }
            return;
        };
        if self.outcome.is_some() {
            return;
        }
        let given = match answer {
            Ok(given) => given,
            Err(failed) => return self.end(Outcome::Failed(failed)),
        };
        match next {
            Next::Permission if given.notifications.as_deref() == Some("ABANDONED") => {
                self.end(Outcome::Quietly);
            }
            Next::Permission => self.ask(Next::past_permission(vpn)),
            Next::Consent if given.vpn == Some(true) => self.ask(Next::Establish),
            Next::Consent if self.quiet => self.end(Outcome::Quietly),
            Next::Consent => self.end(Outcome::Denied),
            Next::Establish => {
                self.up_as_vpn = Some(vpn);
                self.quiet = false;
                self.outcome = Some(Outcome::Up);
            }
        }
    }
}

/// This app goes through its own VPN: it is among the selected, and never among the rejected.
pub fn keep_own_app<N: PartialEq>(own: N, selected: &mut Vec<N>, rejected: &mut Vec<N>) {
    rejected.retain(|name| *name != own);
    if !selected.contains(&own) {
        selected.push(own);
    }
}

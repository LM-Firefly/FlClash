use std::collections::HashMap;
use std::mem;

use concord_proto::types::{ChangeOrigin, GeneralState, Picks, StateChangeKind};

#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Write {
    Picks(Picks),
    /// Of a config that is gone, whose picks nothing brings again.
    LastPicks(Picks),
    General(Box<GeneralState>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Ended {
    Applied,
    /// The Core runs the empty config.
    FellBack,
    Refused,
    Unknown,
}

pub(crate) struct Change {
    pub seq: u64,
    pub origin: ChangeOrigin,
    pub kind: StateChangeKind,
}

/// Orders what the Core reports against a baseline and the app's own changes,
/// all by the Core's `seq`.
#[derive(Default)]
pub(crate) struct Sync {
    seen: Option<u64>,
    baseline: u64,
    held: Vec<Change>,
    /// Picks saved and not settled with the Core, by profile and group.
    picking: HashMap<(i64, String), usize>,
    patched: Option<u64>,
    patches_wanted: u64,
    patches_done: u64,
    restoring: usize,
    restored: u64,
    composed: u64,
    caught_up: u64,
    fell_back: bool,
    /// No app has compared what the Core runs with the settings yet.
    replays: bool,
    profile: Option<i64>,
}

impl Sync {
    pub fn reset(&mut self) {
        *self = Sync {
            baseline: self.baseline + 1,
            picking: mem::take(&mut self.picking),
            patches_wanted: self.patches_wanted,
            patches_done: self.patches_wanted,
            restoring: self.restoring,
            restored: self.restored,
            caught_up: self.caught_up,
            ..Sync::default()
        };
    }

    /// Numbers a baseline to be read; None while the Core runs the empty
    /// config, whose settings are not the user's, or a replayed one.
    pub fn resync(&mut self) -> Option<u64> {
        if self.fell_back || self.replays {
            return None;
        }
        self.seen = None;
        self.held.clear();
        self.baseline += 1;
        Some(self.baseline)
    }

    pub fn settle(&mut self, baseline: u64, mut state: GeneralState) -> Vec<Write> {
        if baseline != self.baseline {
            return vec![];
        }
        self.seen = Some(state.seq);
        let mut writes = Vec::from_iter(state.picks.take().map(Write::Picks));
        if state.fell_back {
            self.fell_back = true;
            self.profile = None;
        } else if self.takes_general(state.seq) {
            writes.push(Write::General(Box::new(state)));
        }
        for change in mem::take(&mut self.held) {
            writes.extend(self.take(change));
        }
        writes
    }

    pub fn take(&mut self, change: Change) -> Option<Write> {
        let Change { seq, origin, kind } = change;
        let state = match kind {
            StateChangeKind::Selected { picks, .. } => return picks.map(Write::Picks),
            StateChangeKind::Applied => return None,
            StateChangeKind::General(state) => state,
        };
        let Some(seen) = self.seen else {
            let kind = StateChangeKind::General(state);
            self.held.push(Change { seq, origin, kind });
            return None;
        };
        if seq <= seen {
            return None;
        }
        self.seen = Some(seq);
        let takes = origin != ChangeOrigin::Host && !self.fell_back && self.takes_general(seq);
        takes.then_some(Write::General(state))
    }

    /// Asked again as it is saved, for one of the app's own may have come first.
    pub fn still_takes(&self, write: &Write) -> bool {
        match write {
            Write::General(state) => self.takes_general(state.seq),
            Write::Picks(_) | Write::LastPicks(_) => true,
        }
    }

    /// It holds every setting, so not while one of the app's own is on its way.
    fn takes_general(&self, seq: u64) -> bool {
        let older = self.patched.is_none_or(|own| own <= seq);
        self.patches_done >= self.patches_wanted && older && !self.is_outdated()
    }

    /// What the Core runs would undo a restore if it were saved.
    pub fn is_outdated(&self) -> bool {
        self.restoring > 0 || self.caught_up < self.restored
    }

    pub fn restore_started(&mut self) {
        self.restoring += 1;
    }

    pub fn restore_ended(&mut self, stored: bool) {
        self.restoring -= 1;
        self.restored += u64::from(stored);
    }

    pub fn replay_started(&mut self) {
        self.replays = true;
        self.baseline += 1;
    }

    pub fn replays(&self) -> bool {
        self.replays
    }

    pub fn compose_started(&mut self) {
        self.composed = self.restored;
    }

    pub fn may_run(&self, profile: i64) -> bool {
        !self.fell_back && self.profile.is_none_or(|runs| runs == profile)
    }

    pub fn pick_started(&mut self, profile: i64, group: &str) {
        *self.picking.entry((profile, group.into())).or_default() += 1;
    }

    pub fn is_picking(&self, profile: i64, group: &str) -> bool {
        self.picking.contains_key(&(profile, group.to_owned()))
    }

    /// Ends as many as were sent as one.
    pub fn picks_ended(&mut self, profile: i64, group: &str, count: usize) {
        let key = (profile, group.to_owned());
        match self.picking.get_mut(&key) {
            Some(started) if *started > count => *started -= count,
            _ => {
                self.picking.remove(&key);
            }
        }
    }

    pub fn patch_wanted(&mut self) {
        self.patches_wanted += 1;
    }

    pub fn patch_started(&self) -> u64 {
        self.patches_wanted
    }

    pub fn patch_ended(&mut self, covered: u64, seq: u64) {
        self.patches_done = covered.max(self.patches_done);
        self.patched = self.patched.max(Some(seq));
    }

    /// What comes before the next baseline may still be of the config that was replaced.
    pub fn apply_ended(&mut self, profile: Option<i64>, ended: Ended) {
        match ended {
            Ended::Applied => {
                self.caught_up = self.composed;
                self.fell_back = false;
                self.replays = false;
                self.profile = profile;
            }
            Ended::FellBack => {
                self.fell_back = true;
                self.profile = None;
                self.baseline += 1;
            }
            Ended::Refused => {}
            Ended::Unknown => self.profile = None,
        }
        self.resync();
    }
}

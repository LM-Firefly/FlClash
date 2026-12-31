use concord_proto::types::{ChangeOrigin, GeneralState, StateChangeKind, TunnelMode};

use super::core::general;
use super::picks;
use crate::run::sync::{Change, Ended, Sync, Write};

fn state(seq: u64, mode: TunnelMode) -> GeneralState {
    GeneralState {
        mode,
        ..general(seq)
    }
}

fn modes(writes: impl IntoIterator<Item = Write>) -> Vec<TunnelMode> {
    let mode = |write| match write {
        Write::General(general) => Some(general.mode),
        Write::Picks(_) | Write::LastPicks(_) => None,
    };
    writes.into_iter().filter_map(mode).collect()
}

impl Sync {
    fn mode(&mut self, seq: u64, mode: TunnelMode, origin: ChangeOrigin) -> Vec<TunnelMode> {
        let kind = StateChangeKind::General(Box::new(state(seq, mode)));
        modes(self.take(Change { seq, origin, kind }))
    }

    fn moded(&mut self, seq: u64, mode: TunnelMode) -> Vec<TunnelMode> {
        self.mode(seq, mode, ChangeOrigin::Controller)
    }

    fn based(&mut self, seq: u64) -> Vec<TunnelMode> {
        let baseline = self.resync().unwrap();
        modes(self.settle(baseline, state(seq, RULE)))
    }

    fn applied(&mut self, profile: i64, ended: Ended) {
        self.compose_started();
        self.apply_ended(Some(profile), ended);
    }

    fn patched(&mut self, seq: u64) {
        let covered = self.patch_started();
        self.patch_ended(covered, seq);
    }
}

/// It runs a config, of which nothing else is known.
fn running() -> Sync {
    let mut sync = Sync::default();
    sync.applied(3, Ended::Applied);
    sync
}

fn settled(seq: u64) -> Sync {
    let mut sync = running();
    sync.based(seq);
    sync
}

const RULE: TunnelMode = TunnelMode::Rule;
const GLOBAL: TunnelMode = TunnelMode::Global;
const DIRECT: TunnelMode = TunnelMode::Direct;

#[test]
fn what_comes_before_the_baseline_waits_for_it() {
    let mut sync = running();
    let baseline = sync.resync().unwrap();
    assert_eq!(sync.moded(3, DIRECT), []);
    assert_eq!(sync.moded(5, GLOBAL), []);
    let writes = sync.settle(baseline, state(4, RULE));
    assert_eq!(modes(writes), [RULE, GLOBAL]);
}

#[test]
fn a_baseline_that_a_newer_one_replaced_writes_nothing() {
    let mut sync = running();
    let stale = sync.resync().unwrap();
    let current = sync.resync().unwrap();
    assert_eq!(sync.settle(stale, state(9, GLOBAL)), []);
    assert_eq!(modes(sync.settle(current, state(2, RULE))), [RULE]);
}

#[test]
fn the_apps_own_changes_only_move_the_order_on() {
    let mut sync = settled(1);
    assert_eq!(sync.mode(3, GLOBAL, ChangeOrigin::Host), []);
    assert_eq!(sync.moded(2, DIRECT), []);
}

#[test]
fn what_a_dashboard_changes_is_written() {
    let mut sync = settled(1);
    assert_eq!(sync.moded(4, DIRECT), [DIRECT]);
}

#[test]
fn a_change_older_than_the_apps_own_is_dropped() {
    let mut sync = settled(1);
    sync.patch_wanted();
    sync.patched(8);
    assert_eq!(sync.moded(7, GLOBAL), []);
    assert_eq!(sync.moded(9, GLOBAL), [GLOBAL]);
}

#[test]
fn settings_reported_during_an_apply_are_written() {
    let mut sync = settled(1);
    sync.compose_started();
    assert_eq!(sync.moded(3, GLOBAL), [GLOBAL]);
}

#[test]
fn nothing_of_the_empty_config_is_written_until_another_is_applied() {
    let mut sync = settled(1);
    let asked = sync.resync().unwrap();
    sync.applied(9, Ended::FellBack);
    assert_eq!(sync.resync(), None);
    assert_eq!(sync.settle(asked, general(2)), []);
    assert_eq!(sync.moded(4, GLOBAL), []);
    sync.applied(4, Ended::Applied);
    assert_eq!(sync.based(5), [RULE]);
    assert_eq!(sync.moded(6, DIRECT), [DIRECT]);
}

#[test]
fn a_baseline_tells_that_the_core_runs_the_empty_config() {
    let mut sync = Sync::default();
    let baseline = sync.resync().unwrap();
    assert_eq!(sync.moded(4, DIRECT), []);
    assert_eq!(sync.moded(6, GLOBAL), []);
    let fallback = GeneralState {
        fell_back: true,
        ..state(5, RULE)
    };
    assert_eq!(sync.settle(baseline, fallback), []);
    assert_eq!(sync.resync(), None);
}

#[test]
fn what_was_held_for_a_baseline_that_never_came_is_dropped() {
    let mut sync = Sync::default();
    assert!(sync.resync().is_some());
    sync.applied(9, Ended::FellBack);
    assert_eq!(sync.moded(5, DIRECT), []);
    sync.applied(4, Ended::Applied);
    let baseline = sync.resync().unwrap();
    assert_eq!(sync.moded(2, GLOBAL), []);
    assert_eq!(sync.moded(6, DIRECT), []);
    let writes = sync.settle(baseline, general(3));
    assert_eq!(modes(writes), [RULE, DIRECT]);
}

#[test]
fn a_setting_on_its_way_is_not_undone() {
    let mut sync = settled(1);
    sync.patch_wanted();
    assert_eq!(sync.moded(2, GLOBAL), []);
    let covered = sync.patch_started();
    sync.patch_wanted();
    sync.patch_ended(covered, 3);
    assert_eq!(sync.moded(4, GLOBAL), [], "another is wanted since");
    sync.patched(5);
    assert_eq!(sync.moded(6, DIRECT), [DIRECT]);
}

#[test]
fn a_failed_patch_keeps_the_apps_settings_until_one_works() {
    let mut sync = Sync::default();
    sync.patch_wanted();
    assert_eq!(sync.based(1), []);
    sync.patched(2);
    assert_eq!(sync.based(3), [RULE]);
    sync.patch_wanted();
    sync.reset();
    assert_eq!(sync.based(0), [RULE]);
}

#[test]
fn picks_wait_for_nothing_the_settings_wait_for() {
    let told = picks(2, "HK");
    let selected = |sync: &mut Sync, origin| {
        let (group, proxy) = ("G".into(), "HK".into());
        let picks = Some(told.clone());
        let kind = StateChangeKind::Selected {
            group,
            proxy,
            picks,
        };
        let taken = sync.take(Change {
            seq: 1,
            origin,
            kind,
        });
        assert_eq!(taken, Some(Write::Picks(told.clone())));
        assert!(sync.still_takes(&taken.unwrap()));
    };
    let mut sync = Sync::default();
    selected(&mut sync, ChangeOrigin::Host);
    let mut sync = settled(5);
    selected(&mut sync, ChangeOrigin::Core);
    sync.restore_started();
    selected(&mut sync, ChangeOrigin::Controller);
    let baseline = sync.resync().unwrap();
    let based = GeneralState {
        picks: Some(told.clone()),
        ..state(6, RULE)
    };
    assert_eq!(sync.settle(baseline, based), [Write::Picks(told.clone())]);
    sync.applied(3, Ended::FellBack);
    selected(&mut sync, ChangeOrigin::Host);
}

#[test]
fn a_pick_is_on_its_way_until_all_of_its_group_have_ended() {
    let mut sync = running();
    sync.pick_started(3, "G");
    sync.pick_started(3, "G");
    sync.reset();
    sync.picks_ended(3, "G", 1);
    assert!(sync.is_picking(3, "G"));
    assert!(!sync.is_picking(3, "H") && !sync.is_picking(4, "G"));
    sync.picks_ended(3, "G", 1);
    assert!(!sync.is_picking(3, "G"));
}

#[test]
fn a_baseline_leaves_alone_what_the_app_is_changing() {
    let mut sync = running();
    sync.patch_wanted();
    assert_eq!(sync.based(3), []);
    let baseline = sync.resync().unwrap();
    sync.patched(7);
    assert_eq!(sync.settle(baseline, state(5, RULE)), []);
}

#[test]
fn whose_config_the_core_runs_is_known_after_a_refusal_and_not_after_another_failure() {
    let mut sync = settled(1);
    sync.applied(9, Ended::Refused);
    assert!(sync.may_run(3) && !sync.may_run(9));
    sync.applied(9, Ended::Unknown);
    assert!(sync.may_run(9) && sync.may_run(3), "it may be either");
    sync.applied(9, Ended::FellBack);
    assert!(!sync.may_run(9));
    sync.applied(9, Ended::Unknown);
    assert_eq!(sync.resync(), None);
}

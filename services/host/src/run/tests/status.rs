use std::sync::Arc;

use concord_proto::types::{FaultReason, FaultService, ServiceFault};
use concord_proto::ApiError;
use serde_json::{json, Value as Json};

use crate::making::{Lacking, LeftOut, SkippedRule};
use crate::on_demand::{Kind, Network};
use crate::run::status::{
    Applied, CoreState, NoticeKind, Requests, RunFailure, Shown, Status, Summary, Takeover,
};
use crate::tests::golden;
use crate::topics::Topics;

/// `test/host/run_test.dart` reads the sample as the app does.
#[test]
fn what_runs_is_told_as_the_app_reads_it() {
    let topics = Arc::<Topics>::default();
    let shown = Shown::new(
        topics.clone(),
        Box::new(|_| ()),
        Box::new(|_, _| "what went wrong".into()),
    );
    let lost = RunFailure {
        message: Some("no answer".into()),
        policy_error: Some(577),
        ..RunFailure::of("timeout")
    };
    let fault = ServiceFault {
        service: FaultService::Mixed,
        name: String::new(),
        address: "127.0.0.1:7890".into(),
        reason: FaultReason::AddressInUse,
        message: "in use".into(),
    };
    let summary = Some(Summary {
        groups: 3,
        proxies: 4,
        rules: 5,
        mitm: true,
    });
    let warning = json!({"level": "warning", "path": "/rules/0", "message": "unused"});
    shown.edit(|status| {
        *status = Status {
            core: CoreState::Connected,
            session: 2,
            stopped_by: Some(lost.clone()),
            running: true,
            ready: true,
            stale: true,
            started_at: Some(7000),
            suspended: true,
            to_pause: true,
            network: Some(Network {
                kind: Kind::Wifi,
                ssid: Some("Home".into()),
            }),
            system_proxy: Some("127.4.5.6:7000".parse().unwrap()),
            applying: true,
            applied: Applied::Profile {
                id: Some(1),
                summary,
                tailnet: Arc::default(),
                own: None,
            },
            applies: 6,
            config_edits: 7,
            left_out: LeftOut {
                ignored_inbounds: 1,
                skipped_rules: vec![SkippedRule {
                    id: 1,
                    rule: "RULE-SET,ads,REJECT".into(),
                    lacking: Lacking::RuleSet,
                    name: "ads".into(),
                }],
                off_tailnet: vec![],
            },
            warnings: vec![serde_json::from_value(warning).unwrap()],
            unloaded_rule_sets: vec!["ads".into()],
            faults: vec![fault],
            tun: Takeover::Failed {
                why: RunFailure::of("not_authorized"),
            },
            proxy: Takeover::On,
            proxy_is_ours: true,
            own: Some(Arc::new(json!("edited"))),
            ..Status::default()
        };
    });
    shown.notice(NoticeKind::CoreLost, lost);
    shown.failed(
        NoticeKind::ApplyFailed,
        &ApiError::rejected("no such proxy", false),
    );
    shown.notice(NoticeKind::PortRefused, 7890);
    for code in ["not_authorized", "damaged_install"] {
        shown.notice(NoticeKind::TunFailed, json!({"code": code}));
    }
    let told: Json = serde_json::from_slice(&topics.watch().0).unwrap();
    assert_eq!(told["topics"], golden("wire/run"));
}

#[test]
fn the_apps_requests_go_by_a_core_that_can_take_them() {
    let shown = Shown::new(
        Arc::default(),
        Box::new(|_| ()),
        Box::new(|_, _| String::new()),
    );
    let runs = Status {
        core: CoreState::Connected,
        running: true,
        applied: Applied::Unknown,
        ..Status::default()
    };
    let (direct, core, nowhere) = (Requests::Direct, Requests::Core, Requests::Nowhere);
    type Edit = fn(&mut Status);
    let edits: [(Edit, Requests); 8] = [
        (|_| (), core),
        (|status| status.running = false, direct),
        (|status| status.applied = Applied::Nothing, direct),
        (|status| status.suspended = true, direct),
        (|status| status.tunnel_up = Some(false), direct),
        (|status| status.tunnel_up = Some(true), core),
        (|status| status.applied = Applied::Fallback, nowhere),
        (|status| status.core = CoreState::Connecting, nowhere),
    ];
    for (edit, expected) in edits {
        shown.edit(|status| {
            *status = runs.clone();
            edit(status);
        });
        assert_eq!(shown.status().requests, expected);
    }
}

#[test]
fn a_run_resumes_where_leaving_can_be_told() {
    let shown = Shown::new(
        Arc::default(),
        Box::new(|_| ()),
        Box::new(|_, _| String::new()),
    );
    let wifi = |ssid: Option<&str>| Network {
        kind: Kind::Wifi,
        ssid: ssid.map(str::to_owned),
    };
    let ethernet = Network {
        kind: Kind::Ethernet,
        ssid: None,
    };
    for (to_pause, network, expected) in [
        (true, Some(wifi(Some("Home"))), true),
        (true, Some(wifi(None)), false),
        (true, Some(ethernet), true),
        (true, None, false),
        (false, Some(wifi(Some("Home"))), false),
    ] {
        shown.edit(|status| {
            status.running = true;
            status.to_pause = to_pause;
            status.network = network;
        });
        assert_eq!(shown.status().can_resume, expected);
    }
}

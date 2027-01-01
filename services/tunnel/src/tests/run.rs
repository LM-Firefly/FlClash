use std::fs::{self, Permissions};
use std::os::fd::IntoRawFd;
use std::os::unix::fs::PermissionsExt;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

use serde_json::{json, Value};
use tempfile::TempDir;
use tokio::task::{spawn_local, JoinHandle};
use tokio::time::{sleep, timeout, Duration, Instant};

use super::fake::{local, until, FakeCore, FakePlatform, Steps};
use crate::network::Physical;
use crate::platform::port;
use crate::rules::Kind;
use crate::run::{run, Input};
use crate::system::{lost, System};

const REQUEST: &str = "0123456789abcdef0123456789abcdef";
const APPLY: &str = r#"{"source":{"compose":{"b":1,"a":2}}}"#;

pub(super) struct Rig {
    pub(super) system: System,
    /// Whether an iOS start names a request.
    requested: bool,
    shared: TempDir,
    steps: Steps,
    pub(super) core: Rc<FakeCore>,
    pub(super) platform: Rc<FakePlatform>,
    armed: Arc<AtomicUsize>,
}

impl Rig {
    pub(super) fn ios() -> Self {
        let mut rig = Self::ohos();
        rig.system = System::Ios;
        fs::remove_file(rig.file("next")).unwrap();
        rig.core.takes_pressure.set(true);
        rig
    }

    pub(super) fn ohos() -> Self {
        let steps = Steps::default();
        let platform = FakePlatform {
            steps: steps.clone(),
            ..FakePlatform::default()
        };
        let rig = Self {
            system: System::Ohos,
            requested: true,
            shared: tempfile::tempdir().unwrap(),
            core: FakeCore::new(steps.clone()),
            platform: Rc::new(platform),
            steps,
            armed: Arc::default(),
        };
        fs::create_dir(rig.file("")).unwrap();
        rig.save(Value::Null);
        fs::write(rig.file("next"), REQUEST).unwrap();
        let start = format!(r#"{{"apply":{APPLY}}}"#);
        fs::write(rig.file(&format!("start-{REQUEST}.json")), start).unwrap();
        rig
    }

    pub(super) fn file(&self, name: &str) -> PathBuf {
        self.shared.path().join("tunnel").join(name)
    }

    pub(super) fn save(&self, rules: Value) {
        let standing = json!({
            "network": {
                "addresses": ["198.18.0.1/30"], "dns": ["198.18.0.2"], "routes": ["0.0.0.0/0"],
                "mtu": 1500, "httpProxy": null, "hijackedDns": ["0.0.0.0"],
                "congestionController": "", "refuseIpv6": true,
            },
            "revision": "r1",
            "statistics": true,
            "onDemand": {"rules": rules, "mode": "rule"},
        });
        fs::write(self.file("standing.json"), standing.to_string()).unwrap();
    }

    fn start(&self) -> JoinHandle<()> {
        self.launch(false)
    }

    /// With `is_stopping`, a stop is on its way that the run has not read.
    fn launch(&self, is_stopping: bool) -> JoinHandle<()> {
        let armed = self.armed.clone();
        let (port, inbox) = port(move || {
            armed.fetch_add(1, Ordering::SeqCst);
        });
        inbox.stopping.store(is_stopping, Ordering::SeqCst);
        self.platform.port.replace(Some(port));
        let is_ios = self.system == System::Ios;
        let mut network = wifi(1);
        if is_ios {
            (network.id, network.kind) = (None, None);
        }
        let input = Input {
            shared: self.shared.path().to_owned(),
            network: Some(network),
            request: (is_ios && self.requested).then(|| REQUEST.into()),
        };
        let (core, platform) = (self.core.clone(), self.platform.clone());
        spawn_local(run(input, self.system, core, platform, inbox))
    }

    pub(super) async fn up(&self) -> JoinHandle<()> {
        let running = self.start();
        until(|| self.core.methods().contains(&"usage.take".into())).await;
        running
    }

    pub(super) fn record(&self) -> Value {
        let text = fs::read(self.file("run.json")).unwrap();
        serde_json::from_slice(&text).unwrap()
    }

    fn did(&self, step: &str) -> usize {
        self.steps
            .borrow()
            .iter()
            .filter(|each| *each == step)
            .count()
    }
}

async fn left(running: JoinHandle<()>) {
    let left = timeout(Duration::from_secs(90), running).await;
    left.expect("it never left").unwrap();
}

fn wifi(id: i64) -> Physical {
    let dns = vec!["192.168.1.1".into()];
    Physical {
        id: Some(id),
        kind: Some(Kind::Wifi),
        interface: Some("wlan0".into()),
        dns,
        gateways: vec!["192.168.1.1".into()],
    }
}

#[tokio::test(start_paused = true)]
async fn a_start_brings_the_tunnel_up_after_the_config_and_records_it() {
    local(async {
        let rig = Rig::ohos();
        let running = rig.up().await;

        let steps = rig.steps.borrow().clone();
        let system = ["attach", "establish", "adopt", "listen", "up"];
        assert_eq!(steps[..5], system);
        let methods = rig.core.methods();
        let calls = [
            "core.hello",
            "core.init",
            "network.update",
            "config.apply",
            "config.general",
            "config.patch",
            "tun.start",
            "engine.start",
            "engine.state",
        ];
        assert_eq!(methods[..9], calls);
        // As the app wrote it, key order included.
        let is_verbatim = |frame: &String| frame.contains(APPLY);
        assert!(rig.core.sent.borrow().iter().any(is_verbatim));

        let record = rig.record();
        assert_eq!(record["run"]["request"], REQUEST);
        assert_eq!(record["run"]["network"], "r1");
        assert_eq!(record["run"]["token"].as_str().unwrap().len(), 32);
        assert!(record["run"]["startedAt"].is_u64());
        assert_eq!(record["run"]["onDemand"]["paused"], false);
        assert_eq!(record["failure"], Value::Null);
        assert!(!rig.file("next").exists());
        assert!(!rig.file(&format!("start-{REQUEST}.json")).exists());
        assert_eq!(rig.did("wifiName"), 0);
        let tun = json!([{
            "source": {"kind": "inherited", "handle": 9},
            "mtu": 1500,
            "address": ["198.18.0.1/30"],
            "dns": ["0.0.0.0"],
            "refuseIpv6": true,
        }]);
        assert_eq!(json!(rig.core.params("tun.start")), tun);

        rig.platform.tell(json!({"tell": "stop"}));
        running.await.unwrap();
        assert_eq!(rig.record()["ends"][0]["reason"], "stopped");
        assert_eq!(rig.record()["ends"][0]["code"], Value::Null);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_start_the_system_asked_for_replays() {
    local(async {
        let rig = Rig::ohos();
        fs::remove_file(rig.file("next")).unwrap();
        rig.up().await;

        assert_eq!(
            rig.core.params("config.apply"),
            [json!({"source": {"replay": {}}})]
        );
        assert_eq!(rig.record()["run"]["request"], Value::Null);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn nothing_of_a_start_follows_a_stop() {
    for (held, is_call) in [("config.apply", true), ("establish", false)] {
        local(async {
            let rig = Rig::ohos();
            if is_call {
                rig.core.held.borrow_mut().insert(held);
            } else {
                rig.platform.held.borrow_mut().insert(held);
            }
            let running = rig.start();
            until(|| rig.core.methods().contains(&held.into()) || rig.did(held) > 0).await;

            rig.platform.tell(json!({"tell": "takeUsage"}));
            until(|| rig.did("usageKept") == 1).await;
            let recorded = rig.platform.tell(json!({"tell": "stop"})).unwrap();
            running.await.unwrap();

            assert!(recorded.try_recv().is_ok());
            assert_eq!(rig.did("listen") + rig.did("up"), 0, "{held}");
            assert_eq!(rig.did("establish"), usize::from(!is_call), "{held}");
            assert_eq!(rig.record()["failure"]["code"], "cancelled");
            assert_eq!(rig.record()["failure"]["request"], REQUEST);
            assert_eq!(rig.record()["run"], Value::Null);
            assert_eq!(rig.did("exit"), 1);
        })
        .await;
    }
}

#[tokio::test(start_paused = true)]
async fn a_start_that_fails_records_why_and_never_a_run() {
    let fault = json!({"sub": 1, "snapshot": {"faults": [{"service": "tun", "message": "x"}]}});
    let refusal = json!({"error": {"message": "no", "data": {"kind": "compose_script"}}});
    let failures: [(&str, Value, &str); 5] = [
        ("config.apply", refusal, "compose_script"),
        ("listen", Value::Null, "listen"),
        (
            "config.general",
            json!({"mixedPort": 0, "fellBack": true}),
            "config",
        ),
        ("engine.state", fault, "tun"),
        ("establish", Value::Null, "timeout"),
    ];
    for (at, answer, code) in failures {
        local(async {
            let rig = Rig::ohos();
            if at == "listen" {
                rig.core.listening.set(-2);
            } else if answer.is_null() {
                rig.platform.held.borrow_mut().insert("establish");
            } else {
                rig.core.answers.borrow_mut().insert(at, answer);
            }
            rig.start().await.unwrap();

            assert_eq!(rig.record()["failure"]["code"], code);
            assert_eq!(rig.record()["run"], Value::Null);
            assert_eq!(rig.did("listen"), usize::from(at == "listen"), "{at}");
            assert_eq!(rig.did("up"), 0, "{at}");
            assert_eq!(rig.did("exit"), 1);
        })
        .await;
    }
}

#[tokio::test(start_paused = true)]
async fn the_core_ending_while_the_platform_is_awaited_ends_the_run() {
    local(async {
        let rig = Rig::ohos();
        rig.platform.held.borrow_mut().insert("establish");
        let running = rig.start();
        until(|| rig.did("establish") > 0).await;
        rig.core.die();
        running.await.unwrap();

        assert_eq!(rig.record()["failure"]["code"], "core");
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_first_reason_is_on_record_and_the_process_leaves_without_an_answer() {
    local(async {
        let rig = Rig::ohos();
        rig.platform.held.borrow_mut().insert("leave");
        let running = rig.up().await;
        let epoch = rig.record()["run"]["epoch"].clone();
        let started = Instant::now();

        let other = json!({"faults": [{"service": "dns", "message": "busy"}]});
        rig.core
            .reply(json!({"method": "$/event", "params": {"sub": 1, "data": [other]}}));
        sleep(Duration::from_millis(10)).await;
        assert_eq!(rig.did("leave"), 0);
        let fault = json!({"faults": [{"service": "tun", "message": "gone"}]});
        rig.core
            .reply(json!({"method": "$/event", "params": {"sub": 1, "data": [fault]}}));
        until(|| rig.did("leave") == 1).await;
        let ends = json!([{"epoch": epoch, "reason": "lost", "code": "tun"}]);
        assert_eq!(rig.record()["ends"], ends);
        let recorded = rig.platform.tell(json!({"tell": "stop"})).unwrap();
        left(running).await;

        assert!(recorded.try_recv().is_ok());
        assert_eq!(rig.record()["ends"], ends);
        assert!(started.elapsed() <= Duration::from_secs(2));
        let steps = rig.steps.borrow();
        let last = &steps[steps.len() - 4..];
        assert_eq!(last, ["exitWithin", "changed", "leave", "exit"]);
        // The first of `usage.record`, then the two last takes.
        let taken = rig
            .core
            .methods()
            .iter()
            .filter(|each| *each == "usage.take")
            .count();
        assert_eq!(taken, 3);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_pause_is_in_force_before_the_tunnel_and_ends_in_another_network() {
    local(async {
        let rig = Rig::ohos();
        rig.save(json!([{"kind": "wifi", "ssid": "Home", "action": "pause"}]));
        rig.up().await;

        assert_eq!(rig.core.params("config.patch"), [json!({"mode": "direct"})]);
        let methods = rig.core.methods();
        let at = |method: &str| methods.iter().position(|each| each == method).unwrap();
        assert!(at("config.patch") < at("tun.start"));
        let paused =
            json!({"paused": true, "network": {"kind": "wifi", "ssid": "Home"}, "resumed": false});
        assert_eq!(rig.record()["run"]["onDemand"], paused);

        rig.platform
            .tell(json!({"tell": "networkChanged", "network": null}));
        sleep(Duration::from_millis(100)).await;
        let cellular = json!({
            "id": 2, "kind": "cellular", "dns": ["10.0.0.1"], "interface": "rmnet0"
        });
        rig.platform
            .tell(json!({"tell": "networkChanged", "network": cellular}));
        sleep(Duration::from_millis(300)).await;

        let update = json!({
            "dnsServers": ["10.0.0.1:53"], "interfaceChanged": true,
            "defaultInterface": "rmnet0", "gateway": ""
        });
        assert_eq!(rig.core.params("network.update")[1..], [update]);
        assert_eq!(rig.core.params("config.patch")[1], json!({"mode": "rule"}));
        assert_eq!(rig.core.params("connection.close"), [json!({"all": true})]);
        assert_eq!(rig.record()["run"]["onDemand"]["paused"], false);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn usage_is_taken_every_quarter_of_an_hour_while_it_is_recorded() {
    local(async {
        let rig = Rig::ohos();
        rig.up().await;
        let takes = || rig.core.params("usage.take").len();
        let quarter = Duration::from_secs(15 * 60);

        sleep(quarter * 2 + Duration::from_secs(1)).await;
        assert_eq!(takes(), 3);

        let standing = fs::read_to_string(rig.file("standing.json")).unwrap();
        let off = standing.replace(r#""statistics":true"#, r#""statistics":false"#);
        fs::write(rig.file("standing.json"), off).unwrap();
        rig.platform.tell(json!({"tell": "standingChanged"}));
        until(|| rig.core.methods().contains(&"usage.stop".into())).await;
        sleep(quarter * 2).await;
        assert_eq!(takes(), 5);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn going_on_in_a_paused_network_outlasts_a_loss_of_it() {
    local(async {
        let rig = Rig::ohos();
        rig.save(json!([{"kind": "wifi", "ssid": "Home", "action": "pause"}]));
        rig.up().await;
        let paused = || rig.record()["run"]["onDemand"]["paused"].clone();
        let resumed = || rig.record()["run"]["onDemand"]["resumed"].clone();

        rig.platform.tell(json!({"tell": "resume", "on": true}));
        until(|| resumed() == true).await;
        let home = json!({"id": 1, "kind": "wifi", "dns": []});
        for network in [Value::Null, home] {
            rig.platform
                .tell(json!({"tell": "networkChanged", "network": network}));
            sleep(Duration::from_millis(300)).await;
            assert_eq!((paused(), resumed()), (false.into(), true.into()));
        }
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_process_leaves_whatever_does_not_work_by_then() {
    local(async {
        let rig = Rig::ohos();
        let running = rig.up().await;
        rig.core.held.borrow_mut().insert("usage.take");
        rig.platform.held.borrow_mut().insert("leave");
        fs::create_dir(rig.file("run.json.tmp")).unwrap();

        rig.platform.tell(json!({"tell": "stop"}));
        left(running).await;

        assert_eq!(rig.did("leave") + rig.did("exit"), 2);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_stop_arms_the_exit_before_the_run_reads_it() {
    local(async {
        let rig = Rig::ohos();
        let running = rig.start();

        rig.platform.tell(json!({"tell": "stop"}));
        assert_eq!(rig.armed.load(Ordering::SeqCst), 1);
        assert_eq!(rig.did("exitWithin"), 0);
        running.await.unwrap();
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_stop_that_is_on_its_way_keeps_the_start_from_listening() {
    local(async {
        let rig = Rig::ohos();
        left(rig.launch(true)).await;

        assert_eq!(rig.did("listen") + rig.did("up"), 0);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_app_hears_of_a_pause_first_and_of_its_end_last() {
    for rule in ["cellular", "wifi"] {
        local(async {
            let rig = Rig::ohos();
            rig.save(json!([{"kind": rule, "ssid": null, "action": "pause"}]));
            rig.up().await;
            rig.core.held.borrow_mut().insert("config.patch");

            let cellular = json!({"id": 2, "kind": "cellular", "dns": []});
            rig.platform
                .tell(json!({"tell": "networkChanged", "network": cellular}));
            sleep(Duration::from_millis(300)).await;

            assert_eq!(rig.core.params("config.patch").len(), 2);
            assert_eq!(rig.record()["run"]["onDemand"]["paused"], true, "{rule}");
        })
        .await;
    }
}

impl Rig {
    /// The last ask of this name.
    fn asked(&self, name: &str) -> Value {
        let asked = self.platform.asked.borrow();
        let last = asked.iter().rfind(|ask| ask["ask"] == name);
        last.cloned().unwrap_or_default()
    }

    fn network_changed(&self, id: Value) {
        let network = json!({ "id": id });
        self.platform
            .tell(json!({"tell": "networkChanged", "network": network}));
    }
}

#[tokio::test(start_paused = true)]
async fn an_ios_start_takes_the_request_it_is_given_and_knows_no_pause() {
    local(async {
        let rig = Rig::ios();
        rig.save(json!([{"kind": "wifi", "ssid": null, "action": "pause"}]));
        fs::write(rig.file("next"), "left for no one").unwrap();
        rig.up().await;

        let steps = rig.steps.borrow()[..4].to_vec();
        assert_eq!(steps, ["establish", "adopt", "listen", "up"]);
        assert_eq!(rig.asked("establish")["port"], 7890);
        assert_eq!(rig.asked("establish")["network"]["mtu"], 1500);
        assert_eq!(rig.record()["run"]["request"], REQUEST);
        assert_eq!(rig.record()["run"].get("onDemand"), None);
        assert!(rig.core.params("config.patch").is_empty());
        assert!(rig.file("next").exists());
        assert!(!rig.file(&format!("start-{REQUEST}.json")).exists());
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn an_ios_start_the_system_asked_for_takes_what_the_app_left_or_replays() {
    local(async {
        for left in [true, false] {
            let mut rig = Rig::ios();
            rig.requested = false;
            let start = rig.file(&format!("start-{REQUEST}.json"));
            if !left {
                fs::remove_file(&start).unwrap();
            }
            rig.up().await;

            let apply = match left {
                true => serde_json::from_str(APPLY).unwrap(),
                false => json!({"source": {"replay": {}}}),
            };
            assert_eq!(rig.core.params("config.apply"), [apply]);
            let request = left.then_some(REQUEST);
            assert_eq!(rig.record()["run"]["request"], json!(request));
            assert!(!start.exists());
        }
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_system_stopping_an_on_demand_run_does_not_lose_it() {
    local(async {
        let rig = Rig::ios();
        rig.save(json!([{"kind": "cellular", "ssid": null, "action": "pause"}]));
        rig.up().await;

        rig.platform.tell(json!({"tell": "stop", "reason": 0}));
        until(|| rig.did("leave") == 1).await;

        assert_eq!(rig.record()["ends"][0]["reason"], "stopped");
        assert_eq!(rig.asked("leave")["code"], Value::Null);
    })
    .await;
}

#[test]
fn only_the_stops_somebody_asked_for_do_not_lose_the_run() {
    let lose: Vec<i64> = (0..=17).filter(|reason| lost(*reason).is_some()).collect();

    assert_eq!(lose, [0, 2, 3, 4, 6, 7, 8, 12, 13, 14, 15, 16, 17]);
}

#[tokio::test(start_paused = true)]
async fn an_ios_stop_nobody_asked_for_loses_the_run() {
    for (reason, ends, code) in [(1, "stopped", None), (3, "lost", Some("system_3"))] {
        local(async {
            let rig = Rig::ios();
            let running = rig.up().await;

            let stop = json!({"tell": "stop", "reason": reason});
            let recorded = rig.platform.tell(stop).unwrap();
            until(|| rig.did("leave") == 1).await;

            assert!(recorded.try_recv().is_ok());
            assert_eq!(rig.record()["ends"][0]["reason"], ends);
            assert_eq!(rig.record()["ends"][0]["code"], json!(code));
            assert_eq!(
                rig.asked("leave").get("code"),
                code.map(Value::from).as_ref()
            );
            assert_eq!(rig.asked("leave").get("id"), None);
            running.abort();
        })
        .await;
    }
}

#[tokio::test(start_paused = true)]
async fn an_ios_start_cut_short_fails_with_why() {
    for (reason, code) in [(1, "cancelled"), (3, "system_3")] {
        local(async {
            let rig = Rig::ios();
            rig.platform.held.borrow_mut().insert("establish");
            let running = rig.start();
            until(|| rig.did("establish") > 0).await;

            rig.platform.tell(json!({"tell": "stop", "reason": reason}));
            until(|| rig.did("leave") == 1).await;

            assert_eq!(rig.record()["failure"]["code"], code);
            assert_eq!(rig.asked("leave")["code"], code);
            running.abort();
        })
        .await;
    }
}

#[tokio::test(start_paused = true)]
async fn an_ios_failure_names_its_request_even_without_a_readable_record() {
    local(async {
        let rig = Rig::ios();
        fs::write(rig.file("run.json"), r#"{"run":{"epoch":1},"ends":[]}"#).unwrap();
        fs::set_permissions(rig.file("run.json"), Permissions::from_mode(0o200)).unwrap();
        let running = rig.start();
        until(|| rig.did("leave") == 1).await;

        fs::set_permissions(rig.file("run.json"), Permissions::from_mode(0o600)).unwrap();
        assert_eq!(rig.record()["failure"]["request"], REQUEST);
        running.abort();
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn only_the_whole_of_an_ios_start_is_bounded() {
    local(async {
        for held in ["core.init", "config.apply"] {
            let rig = Rig::ios();
            rig.core.held.borrow_mut().insert(held);
            let running = rig.start();

            sleep(Duration::from_secs(59)).await;
            assert_eq!(rig.did("leave"), 0, "{held}");
            sleep(Duration::from_secs(2)).await;

            assert_eq!(rig.record()["failure"]["code"], "timeout");
            assert_eq!(rig.did("leave"), 1);
            running.abort();
        }
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn an_ios_run_waits_for_the_last_usage_and_leaves_the_exit_to_the_system() {
    local(async {
        let rig = Rig::ios();
        let running = rig.up().await;
        rig.core.held.borrow_mut().insert("usage.take");

        rig.platform.tell(json!({"tell": "stop", "reason": 1}));
        sleep(Duration::from_millis(1900)).await;
        assert_eq!(rig.did("leave"), 0);
        sleep(Duration::from_millis(200)).await;
        assert_eq!(rig.did("leave"), 1);

        sleep(Duration::from_secs(60)).await;
        assert!(!running.is_finished());
        assert_eq!((rig.did("exitWithin"), rig.did("exit")), (1, 0));
        running.abort();
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_app_is_answered_while_an_ios_run_is_leaving() {
    local(async {
        let rig = Rig::ios();
        let running = rig.up().await;
        rig.core.die();
        until(|| rig.did("leave") == 1).await;
        assert_eq!(rig.asked("leave")["code"], "core");
        assert_eq!(rig.record()["ends"][0]["code"], "core");

        rig.platform.tell(json!({"tell": "takeUsage"}));
        until(|| rig.did("usageKept") == 1).await;
        running.abort();
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_port_that_moved_is_set_again_in_the_system() {
    local(async {
        let rig = Rig::ios();
        let standing = fs::read_to_string(rig.file("standing.json")).unwrap();
        let proxied = standing.replace(r#""httpProxy":null"#, r#""httpProxy":{"bypass":[]}"#);
        fs::write(rig.file("standing.json"), proxied).unwrap();
        let watched = json!({"sub": 2});
        rig.core
            .answers
            .borrow_mut()
            .insert("events.watch", watched);
        let running = rig.up().await;
        until(|| rig.core.params("config.general").len() == 2).await;
        assert_eq!(rig.did("reproxy"), 0);

        let moved = |port: u32| {
            let general = json!({ "mixedPort": port });
            rig.core
                .answers
                .borrow_mut()
                .insert("config.general", general);
        };
        let changed = |kind: &str| {
            let event = json!({"sub": 2, "data": [{"change": {"type": kind}}]});
            rig.core
                .reply(json!({"method": "$/event", "params": event}));
        };
        moved(7999);
        changed("selected");
        sleep(Duration::from_millis(10)).await;
        assert_eq!(rig.did("reproxy"), 0);
        changed("config");
        until(|| rig.did("reproxy") == 1).await;
        assert_eq!(rig.asked("reproxy")["port"], 7999);

        moved(8001);
        let resync = json!({"sub": 2, "resync": true});
        rig.core
            .reply(json!({"method": "$/event", "params": resync}));
        until(|| rig.did("reproxy") == 2).await;
        assert_eq!(rig.core.params("events.watch").len(), 2);

        rig.platform.tell(json!({"tell": "stop", "reason": 1}));
        until(|| rig.did("leave") == 1).await;
        moved(9000);
        changed("config");
        sleep(Duration::from_millis(10)).await;
        assert_eq!(rig.did("reproxy"), 2);
        running.abort();
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn ios_reads_the_resolvers_once_the_network_settled() {
    local(async {
        let rig = Rig::ios();
        rig.up().await;
        let updates = || rig.core.params("network.update")[1..].to_vec();
        let settled = || sleep(Duration::from_millis(300));
        let own = "198.18.0.2:53";

        rig.platform.dns.replace(vec![own.into()]);
        rig.network_changed(json!(4));
        settled().await;
        assert_eq!(updates(), Vec::<Value>::new());

        rig.platform
            .dns
            .replace(vec![own.into(), "10.0.0.1:53".into()]);
        rig.network_changed(json!(4));
        sleep(Duration::from_millis(100)).await;
        rig.network_changed(json!(5));
        settled().await;

        let update = json!({"dnsServers": ["10.0.0.1:53"], "interfaceChanged": true});
        assert_eq!(updates(), [update]);
        assert_eq!(rig.did("readNetwork"), 2);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_return_to_the_same_network_is_told_unless_the_loss_was_too_short() {
    local(async {
        let rig = Rig::ios();
        rig.up().await;
        rig.platform.dns.replace(Vec::new());
        let updates = || rig.core.params("network.update")[1..].to_vec();
        rig.network_changed(json!(4));
        sleep(Duration::from_millis(300)).await;

        for (lost_for, told) in [
            (100, vec![]),
            (300, vec![json!({"interfaceChanged": true})]),
        ] {
            rig.platform
                .tell(json!({"tell": "networkChanged", "network": null}));
            sleep(Duration::from_millis(lost_for)).await;
            rig.network_changed(json!(4));
            sleep(Duration::from_millis(300)).await;
            assert_eq!(updates(), told);
        }
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn memory_pressure_reaches_the_core_by_the_way_the_system_has() {
    local(async {
        let rig = Rig::ios();
        rig.up().await;
        rig.platform.tell(json!({"tell": "pressure", "level": 3}));
        until(|| rig.did("pressure 3") == 1).await;
        assert!(rig.core.params("core.setPressure").is_empty());
    })
    .await;
    local(async {
        let rig = Rig::ohos();
        rig.up().await;
        rig.platform.tell(json!({"tell": "pressure", "level": 2}));
        until(|| !rig.core.params("core.setPressure").is_empty()).await;
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn a_sleep_closes_idle_connections_once_and_is_answered() {
    for answer in [json!({}), json!({"error": {"message": "no"}})] {
        local(async {
            let rig = Rig::ios();
            rig.core
                .answers
                .borrow_mut()
                .insert("network.closeIdle", answer);
            rig.up().await;
            rig.platform.tell(json!({"tell": "sleep"}));
            until(|| rig.did("slept") == 1).await;
            sleep(Duration::from_secs(5)).await;
            assert_eq!(rig.core.params("network.closeIdle").len(), 1);
            assert_eq!(rig.did("slept"), 1);
        })
        .await;
    }
}

#[tokio::test(start_paused = true)]
async fn a_sleep_without_a_run_is_answered_at_once() {
    local(async {
        let rig = Rig::ios();
        rig.platform.held.borrow_mut().insert("establish");
        rig.start();
        until(|| rig.did("establish") == 1).await;
        rig.platform.tell(json!({"tell": "sleep"}));
        until(|| rig.did("slept") == 1).await;

        rig.platform.tell(json!({"tell": "stop"}));
        until(|| rig.did("leave") == 1).await;
        rig.platform.tell(json!({"tell": "sleep"}));
        until(|| rig.did("slept") == 2).await;
        assert!(rig.core.params("network.closeIdle").is_empty());
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn harmony_resolvers_are_chosen_at_the_start_and_in_each_network() {
    local(async {
        let rig = Rig::ohos();
        rig.up().await;
        let updates = || rig.core.params("network.update");
        let first = json!({
            "dnsServers": ["192.168.1.1:53"], "defaultInterface": "wlan0",
            "gateway": "192.168.1.1"
        });
        assert_eq!(updates(), [first]);

        for dns in [json!(["fe80::1", "198.18.0.2"]), json!(["198.18.0.2"])] {
            let network = json!({
                "id": 1, "kind": "wifi", "interface": "wlan0", "dns": dns,
                "gateways": ["192.168.1.1"]
            });
            rig.platform
                .tell(json!({"tell": "networkChanged", "network": network}));
            sleep(Duration::from_millis(300)).await;
        }
        let linked = json!({"dnsServers": ["[fe80::1%7]:53"]});
        assert_eq!(updates()[1..], [linked, json!({"dnsServers": []})]);
    })
    .await;
}

#[tokio::test(start_paused = true)]
async fn the_last_network_heard_of_while_starting_is_the_one_the_core_has() {
    let wifi = |id: i64| {
        json!({
            "id": id, "kind": "wifi", "interface": "wlan0", "dns": ["192.168.1.1"],
            "gateways": ["192.168.1.1"]
        })
    };
    let cellular = json!({
        "id": 2, "kind": "cellular", "interface": "rmnet0", "dns": ["10.0.0.1"],
        "gateways": ["10.0.0.2"]
    });
    let gone = json!({"dnsServers": [], "defaultInterface": "", "gateway": ""});
    let moved = json!({
        "dnsServers": ["10.0.0.1:53"], "interfaceChanged": true,
        "defaultInterface": "rmnet0", "gateway": "10.0.0.2"
    });
    for (heard, told) in [
        (vec![wifi(1)], vec![]),
        (vec![Value::Null], vec![gone]),
        (vec![Value::Null, cellular], vec![moved]),
        (
            vec![Value::Null, wifi(3)],
            vec![json!({"interfaceChanged": true})],
        ),
    ] {
        local(async {
            let rig = Rig::ohos();
            rig.platform.held.borrow_mut().insert("establish");
            rig.start();
            until(|| rig.did("establish") == 1).await;
            for network in &heard {
                rig.platform
                    .tell(json!({"tell": "networkChanged", "network": network}));
            }
            let fd = fs::File::open("/dev/null").unwrap().into_raw_fd();
            let id = rig.asked("establish")["id"].clone();
            rig.platform
                .tell(json!({"tell": "answer", "id": id, "ok": {"fd": fd}}));
            until(|| rig.did("up") == 1).await;
            sleep(Duration::from_millis(300)).await;

            assert_eq!(
                rig.core.params("network.update")[1..],
                told,
                "after {heard:?}"
            );
        })
        .await;
    }
}

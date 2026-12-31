use std::sync::Arc;
use std::time::Duration;

use concord_common::sync::lock;
use concord_config::mitm::module::ListEdit;
use serde_json::{json, Value as Json};
use tokio::sync::oneshot;
use tokio::time::{sleep, timeout};

use super::super::system_proxy::SystemProxy;
use super::sources::{self, bench_of, rows};
use crate::desktop::network::NetworkService;
use crate::desktop::proxy::ProxyFailure;
use crate::desktop::tests::Fake;
use crate::engine::sources::Sources;
use crate::run::status::{RunFailure, Shown, Takeover};

struct Bench {
    base: sources::Bench,
    platform: Arc<Fake>,
    shown: Arc<Shown>,
    proxy: SystemProxy,
}

pub(crate) fn follows(
    platform: Arc<Fake>,
    sources: Arc<Sources>,
    shown: Arc<Shown>,
) -> SystemProxy {
    SystemProxy::start_worker(platform, sources, shown)
}

type End = oneshot::Sender<Result<(), ProxyFailure>>;

/// The first changes end only when the test tells them how.
async fn bench<const HELD: usize>() -> (Bench, [End; HELD]) {
    let base = bench_of("macos", false, &rows(), || {});
    base.edit("/networkProps/bypassDomain", json!(["lan"]))
        .await;
    let platform = Arc::<Fake>::default();
    let ends = std::array::from_fn(|_| {
        let (end, ended) = oneshot::channel();
        lock(&platform.changes).push_back(ended);
        end
    });
    let shown = Arc::new(Shown::new(
        base.app.topics.clone(),
        Box::new(|_| ()),
        Box::new(|_, _| String::new()),
    ));
    let proxy = follows(platform.clone(), base.sources.clone(), shown.clone());
    let bench = Bench {
        base,
        platform,
        shown,
        proxy,
    };
    (bench, ends)
}

impl Bench {
    /// Lets what follows from it happen, up to the next held change.
    async fn runs(&self, running: bool) {
        self.shown.edit(|status| status.running = running);
        settled().await;
    }

    async fn edit(&self, path: &str, value: impl Into<Json>) {
        self.base.edit(path, value).await;
        settled().await;
    }

    fn changes(&self) -> Vec<String> {
        lock(&self.platform.proxies).clone()
    }

    fn told(&self, part: &str) -> Vec<Json> {
        let (published, _) = self.base.app.topics.watch();
        let published: Json = serde_json::from_slice(&published).unwrap();
        let notices = published["topics"]["notices"].as_array().cloned();
        let failed = |notice: &Json| notice["kind"] == "proxy_failed";
        let notices = notices.unwrap_or_default().into_iter().filter(failed);
        notices
            .map(|notice| notice["detail"][part].clone())
            .collect()
    }
}

async fn settled() {
    sleep(Duration::from_millis(30)).await;
}

#[tokio::test]
async fn the_proxy_follows_the_run_and_the_settings() {
    let (bench, []) = bench().await;
    settled().await;
    bench.runs(false).await;
    assert!(
        bench.changes().is_empty(),
        "one it never set is not its own"
    );

    bench.runs(true).await;
    bench.edit("/patchClashConfig/mixed-port", 7999).await;
    bench.edit("/patchClashConfig/allow-lan", true).await;
    bench.edit("/networkProps/pacScript", "script").await;
    bench.edit("/networkProps/pacMode", true).await;
    bench.shown.edit(|status| status.suspended = true);
    settled().await;
    bench.shown.edit(|status| status.suspended = false);
    settled().await;
    bench.edit("/networkProps/systemProxy", false).await;
    let expected = [
        "7890 [lan]",
        "7999 [lan]",
        "7999 [lan] script",
        "cleared",
        "7999 [lan] script",
        "cleared",
    ];
    assert_eq!(bench.changes(), expected);
}

#[tokio::test]
async fn what_an_earlier_run_left_is_looked_for_once_before_the_proxy_is_set() {
    let (bench, []) = bench().await;
    bench.runs(true).await;
    bench.edit("/patchClashConfig/mixed-port", 7999).await;
    assert_eq!(bench.changes(), ["7890 [lan]", "7999 [lan]"]);
    assert_eq!(*lock(&bench.platform.unserved), [(7890, 0)]);
}

#[tokio::test]
async fn modules_change_the_hosts_it_leaves_out_while_they_are_on() {
    let (bench, []) = bench().await;
    let edit = |replace| ListEdit {
        replace,
        before: vec!["first".into(), "lan".into()],
        after: vec!["last".into()],
    };
    bench.edit("/patchClashConfig/mitm/enable", true).await;
    bench.base.sources.bypasses.send_replace(Some(edit(false)));
    bench.runs(true).await;
    bench.base.sources.bypasses.send_replace(Some(edit(true)));
    bench
        .edit("/networkProps/bypassDomain", json!(["own"]))
        .await;
    bench.edit("/patchClashConfig/mitm/enable", false).await;
    let expected = ["7890 [first,lan,last]", "7890 [own]"];
    assert_eq!(bench.changes(), expected);
}

#[tokio::test]
async fn a_quick_off_and_on_ends_with_the_proxy_set() {
    let (bench, [set]) = bench().await;
    bench.runs(true).await;
    bench.runs(false).await;
    bench.runs(true).await;
    set.send(Ok(())).unwrap();
    settled().await;
    assert_eq!(bench.changes(), ["7890 [lan]"], "it is as it should be");

    let (bench, [set]) = self::bench().await;
    bench.runs(true).await;
    bench.runs(false).await;
    bench.runs(true).await;
    set.send(Err("busy".to_owned().into())).unwrap();
    settled().await;
    assert_eq!(bench.changes(), ["7890 [lan]", "7890 [lan]"]);

    let (bench, [set, clear]) = self::bench().await;
    bench.runs(true).await;
    set.send(Ok(())).unwrap();
    settled().await;
    bench.runs(false).await;
    bench.runs(true).await;
    clear.send(Ok(())).unwrap();
    settled().await;
    let expected = ["7890 [lan]", "cleared", "7890 [lan]"];
    assert_eq!(bench.changes(), expected);
}

#[tokio::test]
async fn nothing_sets_the_proxy_again_once_the_app_is_to_end() {
    let (bench, [set]) = bench().await;
    bench.runs(true).await;
    let mut ended = Box::pin(bench.proxy.end());
    let early = timeout(Duration::from_millis(50), &mut ended).await;
    assert!(early.is_err(), "it is not cleared yet");
    set.send(Ok(())).unwrap();
    ended.await;
    assert_eq!(bench.changes(), ["7890 [lan]", "cleared"]);

    bench.edit("/patchClashConfig/mixed-port", 7999).await;
    bench.runs(false).await;
    bench.runs(true).await;
    bench.proxy.retry();
    settled().await;
    bench.proxy.end().await;
    assert_eq!(bench.changes(), ["7890 [lan]", "cleared"]);
}

#[tokio::test]
async fn a_change_that_fails_is_told_and_not_repeated() {
    let (bench, [set, clear]) = bench().await;
    set.send(Err("no rights".to_owned().into())).unwrap();
    clear.send(Err("busy".to_owned().into())).unwrap();
    bench.runs(true).await;
    sleep(Duration::from_millis(200)).await;
    assert_eq!(bench.changes().len(), 1);
    // It may have been set in part.
    bench.runs(false).await;
    assert_eq!(bench.told("message"), ["no rights", "busy"]);
    bench.proxy.end().await;
    bench.proxy.end().await;
    let expected = ["7890 [lan]", "cleared", "cleared"];
    assert_eq!(bench.changes(), expected, "the end tries once more");
}

#[tokio::test]
async fn an_app_is_told_whether_the_system_has_what_the_run_set() {
    let ours = |bench: &Bench| bench.shown.status().proxy_is_ours;
    let (bench, [set, clear]) = bench().await;
    bench.runs(false).await;
    assert!(!ours(&bench), "it never set one");
    bench.runs(true).await;
    assert!(ours(&bench), "it is being set");
    set.send(Err("busy".to_owned().into())).unwrap();
    settled().await;
    assert!(ours(&bench), "it may have been set in part");
    bench.runs(false).await;
    assert_eq!(bench.shown.status().proxy, Takeover::Off);
    clear.send(Err("busy".to_owned().into())).unwrap();
    settled().await;
    assert!(ours(&bench), "it could not be cleared");
    bench.proxy.end().await;
    assert_eq!(bench.changes(), ["7890 [lan]", "cleared", "cleared"]);
    assert!(!ours(&bench));

    let (bench, [set]) = self::bench().await;
    set.send(Err(ProxyFailure::unchanged("not allowed")))
        .unwrap();
    bench.runs(true).await;
    assert!(!ours(&bench), "the system kept its own");
    bench.runs(false).await;
    bench.proxy.end().await;
    assert_eq!(bench.changes(), ["7890 [lan]"]);
}

#[tokio::test]
async fn a_proxy_that_failed_is_set_once_tried_again() {
    let (bench, [set]) = bench().await;
    set.send(Err("busy".to_owned().into())).unwrap();
    bench.runs(true).await;
    let why = RunFailure {
        message: Some("busy".into()),
        ..RunFailure::default()
    };
    assert_eq!(json!(why), json!({"code": null, "message": "busy"}));
    assert_eq!(bench.shown.status().proxy, Takeover::Failed { why });
    for _ in 0..2 {
        bench.proxy.retry();
        settled().await;
        assert_eq!(bench.shown.status().proxy, Takeover::On);
        assert_eq!(bench.changes(), ["7890 [lan]", "7890 [lan]"]);
    }
}

#[tokio::test]
async fn a_proxy_the_system_kept_from_it_is_not_cleared_unless_it_was_set_before() {
    let refused = || ProxyFailure {
        needs_admin: true,
        ..ProxyFailure::unchanged("not allowed")
    };
    let (bench, [set]) = bench().await;
    set.send(Err(refused())).unwrap();
    bench.runs(true).await;
    bench.runs(false).await;
    bench.proxy.end().await;
    assert_eq!(bench.changes(), ["7890 [lan]"]);
    assert_eq!(bench.told("code"), ["proxy_needs_admin"]);

    let (bench, [set, change]) = self::bench().await;
    set.send(Ok(())).unwrap();
    change.send(Err(refused())).unwrap();
    bench.runs(true).await;
    bench.edit("/patchClashConfig/mixed-port", 7999).await;
    bench.runs(false).await;
    assert_eq!(bench.changes(), ["7890 [lan]", "7999 [lan]", "cleared"]);
}

#[tokio::test]
async fn only_a_service_that_came_after_in_the_same_location_is_given_the_proxy() {
    let service = |location: &str, name: &str| NetworkService {
        location: location.into(),
        name: name.into(),
    };
    let (bench, []) = bench().await;
    *lock(&bench.platform.services) = vec![service("home", "Wi-Fi"), service("home", "LAN")];
    bench.runs(true).await;
    let moves = async |to: Option<NetworkService>| {
        bench.proxy.moved_to(to);
        settled().await;
    };
    for known in ["Wi-Fi", "LAN", "Wi-Fi"] {
        moves(Some(service("home", known))).await;
        moves(None).await;
    }
    moves(Some(service("work", "USB"))).await;
    assert_eq!(bench.changes(), ["7890 [lan]"]);

    for name in ["USB", "Wi-Fi", "USB"] {
        moves(Some(service("home", name))).await;
    }
    assert_eq!(bench.changes(), ["7890 [lan]", "7890 [lan] on USB"]);
    bench.runs(false).await;
    moves(Some(service("home", "Phone"))).await;
    assert_eq!(bench.changes()[2..], ["cleared"]);
}

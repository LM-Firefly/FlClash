//! What a phone tells, whose extension waits only so long for the app.

use std::fs;
use std::sync::Arc;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use serde_json::{json, Value as Json};
use tokio::task::JoinHandle;
use tokio::time::{advance, pause, resume, sleep};

use super::super::updates::Updated;
use super::{call, Asker};
use crate::engine::asked::IS_LATE;
use crate::engine::tests::ground::{phone_with, Phone};
use crate::engine::tests::handed::Hold;
use crate::engine::tests::host::opened_at;
use crate::run::status::now;
use crate::run::tests::core::{led_to, until, Answer, Script};
use crate::tests::commands::fill;
use crate::tests::fetch::profile;
use crate::updates::downloads::Mark;
use crate::updates::Item;

const CONFIG: &str = "proxies: []\n";
/// Longer than what is asked takes to wait for its turn.
const QUEUED: Duration = Duration::from_millis(150);
const STARTED_AFTER: Duration = Duration::from_secs(20);

struct Bench {
    phone: Phone,
    web: Arc<Script>,
}

/// Runs the first of two subscriptions. A rule set of the app's has its name, and the Core has
/// one by itself.
async fn bench() -> Bench {
    let home = tempfile::tempdir().unwrap();
    let web = Arc::<Script>::default();
    web.serve(CONFIG);
    fs::create_dir_all(home.path().join("profiles")).unwrap();
    let profiles = [(1, "Same"), (2, "Work")].map(|(id, label)| {
        fs::write(home.path().join(format!("profiles/{id}.yaml")), CONFIG).unwrap();
        let mut row = profile("http://sub.example.org/");
        (row["id"], row["label"]) = (id.into(), label.into());
        row
    });
    let set = json!({
        "id": 5, "kind": "rule", "label": "Same", "url": "http://rules.example.org/",
        "behavior": "classical", "format": "yaml",
    });
    let rows = json!({"profiles": profiles, "clash_providers": [set]});
    fill(home.path(), &led_to(web.web(), &rows));
    let (host, port) = opened_at(&home, None);
    let mut phone = phone_with((home, host, port)).await;
    let own = json!({
        "name": "own", "type": "rule", "vehicleType": "HTTP", "count": 1, "path": "",
        "fromModule": false,
    });
    phone
        .core
        .always("provider.list", json!({"providers": [own]}));
    let kind = json!({"behavior": "classical", "format": "yaml"});
    phone.core.always("ruleSet.inspect", kind);
    phone.app.result("settings.edit", current(1)).await;
    phone.runs().await;
    Bench { phone, web }
}

fn current(profile: i64) -> Json {
    json!({"set": {"/currentProfileId": profile}})
}

fn own(profile: i64) -> Updated {
    let name = "own".into();
    Updated::Provider { profile, name }
}

impl Bench {
    /// As the extension does, which cannot have it saved after `until`.
    fn asked(
        &self,
        name: &'static str,
        given: Json,
        until: u64,
    ) -> JoinHandle<Result<Json, ApiError>> {
        let (engine, until) = (self.phone.engine().clone(), Some(until));
        let asker = Asker::Assistant { until };
        tokio::spawn(async move { call(&engine, asker, name, given).await })
    }

    fn begun(&self, name: &'static str, given: Json) -> JoinHandle<Result<Json, ApiError>> {
        self.asked(name, given, now() + 600_000)
    }

    async fn told(&self, name: &'static str, given: Json) -> Json {
        self.begun(name, given).await.unwrap().unwrap()
    }

    async fn last(&self, kind: &str, name: &str) -> Json {
        let mut listed = self.told("asked.items.list", json!({"kind": kind})).await;
        let mut items = listed["items"].as_array_mut().unwrap().iter_mut();
        let item = items.find(|item| item["name"] == name).unwrap();
        item["last_update"].take()
    }

    fn has_ended(&self, one: &Updated) -> bool {
        self.phone.engine().results.of(one).is_some()
    }

    fn hold(&self) -> Hold {
        Hold::on(&self.phone.engine().sources.state)
    }

    fn profile(&self) -> Json {
        let (settings, _) = self.phone.engine().sources.shown().unwrap();
        settings.json()["currentProfileId"].clone()
    }
}

#[tokio::test]
async fn a_late_or_gone_profile_is_not_switched_to() {
    let bench = bench().await;
    let work = || json!({"name": "Work"});

    let held = bench.hold();
    let late = bench.asked("profiles.use", work(), now() + 50);
    sleep(QUEUED).await;
    drop(held);
    let ErrorData::Rejected { reason, .. } = late.await.unwrap().unwrap_err().data else {
        panic!("it is not too late");
    };
    assert_eq!(reason.as_deref(), Some(IS_LATE));
    assert_eq!(bench.profile(), 1);

    let held = bench.hold();
    let gone = bench.begun("profiles.use", work());
    sleep(QUEUED).await;
    drop(bench.phone.engine().sources.state.change(|state| {
        let delete = "DELETE FROM profiles WHERE id = 2";
        Ok(state.database.conn.execute(delete, [])?)
    }));
    drop(held);
    let gone = gone.await.unwrap().unwrap_err();
    assert_eq!(gone.data.kind(), "not_found", "{}", gone.message);
    assert_eq!(bench.profile(), 1);
}

#[tokio::test]
async fn a_slow_update_is_told_as_started_and_each_ends_by_itself() {
    let bench = bench().await;
    let core = &bench.phone.core;
    core.next("provider.update", Answer::Withheld);
    let asked = bench.begun("asked.rule_sets.update", json!({}));
    until(|| core.count("provider.update") == 1).await;
    until(|| bench.has_ended(&Updated::Item(Item::RuleSet(5)))).await;
    assert_eq!(bench.last("rule_set", "Same").await["ok"], true);
    assert_eq!(bench.last("rule_set", "own").await, Json::Null);

    assert!(!asked.is_finished());
    pause();
    advance(STARTED_AFTER).await;
    resume();
    let told = asked.await.unwrap().unwrap();
    assert_eq!(
        (&told["started"], &told["names"]),
        (&json!(true), &json!(["Same", "own"]))
    );
    core.release("provider.update", Answer::Result(json!({})));
    until(|| bench.has_ended(&own(1))).await;
    assert_eq!(bench.last("rule_set", "own").await["ok"], true);
}

#[tokio::test]
async fn nothing_is_told_as_started_before_it_is_accepted() {
    let bench = bench().await;
    let first = bench.hold();
    let asked = bench.begun("profiles.refresh", json!({"name": "Same"}));
    sleep(QUEUED).await;
    let second = bench.hold();
    drop(first);
    until(|| second.is_there()).await;
    sleep(QUEUED).await;
    pause();
    advance(STARTED_AFTER + Duration::from_secs(1)).await;
    resume();
    sleep(QUEUED).await;
    assert!(!asked.is_finished());
    drop(second);
    let told = asked.await.unwrap().unwrap();
    assert_eq!(told["updated"][0]["name"], "Same", "{told}");
}

#[tokio::test]
async fn the_last_update_of_each_is_kept_apart() {
    let mut bench = bench().await;
    let same = || json!({"name": "Same"});
    let is_same = Updated::Item(Item::Profile(1));
    bench.told("profiles.refresh", same()).await;
    let refused = Answer::Error(ApiError::internal("no"));
    bench.web.next("web.get", refused);
    let failed = bench.told("asked.rule_sets.update", same()).await;
    assert_eq!(failed["failed"][0]["name"], "Same", "{failed}");
    let last = bench.last("profile", "Same").await;
    assert_eq!(last["ok"], true);
    let of_set = bench.last("rule_set", "Same").await;
    assert!(of_set["ok"] == false && of_set["error"].is_string());

    // What is being updated is left to who began that, with what became of the last one.
    let state = bench.phone.engine().sources.state.clone();
    let mark = Mark::start(&state, Item::Profile(1)).await.unwrap();
    bench.web.seen();
    let told = bench.told("profiles.refresh", same()).await;
    assert_eq!(told["already_updating"], json!(["Same"]), "{told}");
    assert_eq!(bench.web.count("web.get"), 0);
    assert_eq!(bench.last("profile", "Same").await, last);
    drop(mark);

    // The user saves the text meanwhile, and the next one is over first.
    bench.web.next("web.get", Answer::Withheld);
    let overtaken = bench.begun("profiles.refresh", same());
    until(|| bench.web.count("web.get") == 1).await;
    let saved = state.change(|state| {
        state.downloads.end_all();
        Ok(())
    });
    saved.await.unwrap();
    bench.told("profiles.refresh", same()).await;
    let last = bench.last("profile", "Same").await;
    assert_eq!(last["ok"], true);
    bench.web.serve(CONFIG);
    let told = overtaken.await.unwrap().unwrap();
    assert_eq!(
        (&told["updated"], &told["failed"]),
        (&json!([]), &json!([])),
        "{told}"
    );
    assert_eq!(bench.last("profile", "Same").await, last);

    bench
        .told("profiles.refresh", json!({"name": "Work"}))
        .await;
    let is_work = Updated::Item(Item::Profile(2));
    assert!(bench.has_ended(&is_work));
    let deleted = bench.phone.app.result("profiles.delete", json!({"id": 2}));
    deleted.await;
    bench.last("profile", "Same").await;
    assert!(!bench.has_ended(&is_work) && bench.has_ended(&is_same));
}

#[tokio::test]
async fn the_result_is_of_the_update_that_the_core_does() {
    let mut bench = bench().await;
    let core = bench.phone.core.clone();
    let update = |bench: &Bench| bench.begun("asked.rule_sets.update", json!({"name": "own"}));
    core.next("provider.update", Answer::Withheld);
    let first = update(&bench);
    until(|| core.count("provider.update") == 1).await;
    let told = update(&bench).await.unwrap().unwrap();
    assert_eq!(told["already_updating"], json!(["own"]), "{told}");
    assert_eq!(core.count("provider.update"), 1);
    core.release("provider.update", Answer::Result(json!({})));
    let told = first.await.unwrap().unwrap();
    assert_eq!(told["updated"][0]["name"], "own", "{told}");
    let last = bench.last("rule_set", "own").await;
    assert_eq!(last["ok"], true);

    let by_another = ApiError::conflict("updating", "it is under way");
    core.next("provider.update", Answer::Error(by_another));
    let told = update(&bench).await.unwrap().unwrap();
    assert_eq!(told["already_updating"], json!(["own"]), "{told}");
    assert_eq!(bench.last("rule_set", "own").await, last);

    core.seen();
    core.next("provider.update", Answer::Withheld);
    let superseded = update(&bench);
    until(|| core.count("provider.update") == 1).await;
    bench.phone.app.result("settings.edit", current(2)).await;
    core.release("provider.update", Answer::Result(json!({})));
    let told = superseded.await.unwrap().unwrap();
    assert_eq!(
        (&told["updated"], &told["failed"]),
        (&json!([]), &json!([])),
        "{told}"
    );
    assert!(!bench.has_ended(&own(1)));

    update(&bench).await.unwrap().unwrap();
    assert!(bench.has_ended(&own(2)));
    bench.phone.app.result("settings.edit", current(1)).await;
    assert_eq!(bench.last("rule_set", "own").await, Json::Null);
}

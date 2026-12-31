use std::fs;
use std::pin::pin;
use std::sync::{Arc, Condvar, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use futures_util::poll;
use serde_json::{json, Value as Json};
use tokio::task::JoinHandle;
use tokio::time::{pause, resume, sleep};

use super::super::{call, Answer, Asker, IS_LATE, IS_OFF};
use super::{phone_of, reason, trusted};
use crate::engine::control::Engine;
use crate::engine::tests::ground::Phone;
use crate::engine::tests::handed::Hold;
use crate::error::Error;
use crate::fetch::AT_ONCE;
use crate::run::tests::core::until;
use crate::schema::PROFILES;
use crate::settings::edits::Edits;
use crate::tests::fetch::profile;
use crate::tests::net::{page, serve};
use crate::updates::downloads::Mark;
use crate::updates::Item;

const SERVED: &str = "proxies: []\n";
const OWN: &str = "rules: []\n";
const ASSISTANT: Asker = Asker::Assistant { until: None };

/// Keeps every request waiting until it is opened.
struct Slow {
    port: u16,
    asked: Arc<Mutex<Vec<String>>>,
    opened: Arc<(Mutex<bool>, Condvar)>,
}

impl Slow {
    fn new() -> Self {
        let asked = Arc::<Mutex<Vec<String>>>::default();
        let opened = Arc::<(Mutex<bool>, Condvar)>::default();
        let (keeps, waits) = (asked.clone(), opened.clone());
        let port = serve(move |url, _| {
            let (_, name) = url.rsplit_once('/').unwrap();
            lock(&keeps).push(name.to_owned());
            let is_shut = |opened: &mut bool| !*opened;
            drop(waits.1.wait_while(lock(&waits.0), is_shut));
            Some(page(&[], SERVED.as_bytes()))
        });
        Slow {
            port,
            asked,
            opened,
        }
    }

    fn url(&self, name: &str) -> String {
        format!("http://127.0.0.1:{}/{name}", self.port)
    }

    fn asked(&self) -> Vec<String> {
        lock(&self.asked).clone()
    }

    fn open(&self) {
        *lock(&self.opened.0) = true;
        self.opened.1.notify_all();
    }

    /// Named from S1 on, none of them chosen.
    async fn subscribed(&self, count: usize) -> Phone {
        let rows = (1..=count).map(|id| {
            let name = format!("S{id}");
            let mut row = profile(&self.url(&name));
            (row["id"], row["label"]) = (id.into(), name.into());
            row
        });
        let phone = phone_of(&json!({"profiles": rows.collect::<Vec<_>>()})).await;
        fs::create_dir_all(phone.home.path().join("profiles")).unwrap();
        for id in 1..=count {
            fs::write(stored(&phone, id), OWN).unwrap();
        }
        phone
    }
}

/// So that no thread is left waiting, whatever a test ends with.
impl Drop for Slow {
    fn drop(&mut self) {
        self.open();
    }
}

fn stored(phone: &Phone, id: usize) -> std::path::PathBuf {
    phone.home.path().join(format!("profiles/{id}.yaml"))
}

fn begin(
    engine: &Arc<Engine>,
    asker: Asker,
    name: &'static str,
    given: Json,
) -> JoinHandle<Answer<Json>> {
    let engine = engine.clone();
    tokio::spawn(async move { call(&engine, asker, name, given).await })
}

/// Until no task has anything left to do: a paused clock goes on only then.
async fn settled() {
    pause();
    sleep(Duration::from_millis(1)).await;
    resume();
}

fn names(of: &Json) -> Vec<&str> {
    let of = of.as_array().into_iter().flatten();
    of.map(|one| one["name"].as_str().unwrap()).collect()
}

#[tokio::test]
async fn a_subscription_is_added_only_if_it_may_be_once_it_is_downloaded() {
    for (until_then, why) in [(None, IS_OFF), (Some(0), IS_LATE)] {
        let web = Slow::new();
        let phone = phone_of(&json!({})).await;
        trusted(&phone, true).await;
        let asker = Asker::Assistant { until: until_then };
        let given = json!({"url": web.url("new")});
        let adding = begin(phone.engine(), asker, "asked.profiles.add", given);
        until(|| web.asked() == ["new"]).await;
        if why == IS_OFF {
            trusted(&phone, false).await;
        }
        web.open();
        assert_eq!(reason(adding.await.unwrap().unwrap_err()), why);
        assert_eq!(phone.rows(&PROFILES).await, json!([]), "{why}");
        let (settings, _) = phone.engine().sources.shown().unwrap();
        assert_eq!(settings.current_profile(), None, "{why}");
    }
}

#[tokio::test]
async fn the_app_adds_a_subscription_whatever_an_assistant_may() {
    let web = Slow::new();
    web.open();
    let mut phone = phone_of(&json!({})).await;
    let mut row = profile(&web.url("own"));
    row.as_object_mut().unwrap().remove("extend_type");
    let added = json!({"kind": "subscription", "row": row});
    phone.app.result("resources.add", added).await;
    assert_eq!(phone.rows(&PROFILES).await.as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn what_fails_after_a_subscription_was_saved_does_not_unsay_it() {
    let web = Slow::new();
    web.open();
    let phone = phone_of(&json!({})).await;
    trusted(&phone, true).await;
    let engine = phone.engine();
    let breaks = engine.sources.state.run(|state| {
        state.edit(Edits::default().set("/patchClashConfig/mitm/enable", true))?;
        let broken = "ALTER TABLE mitm_modules RENAME TO gone";
        let broken = state.database.conn.execute_batch(broken);
        Ok(broken.map_err(Error::from)?)
    });
    breaks.await.unwrap();
    let given = json!({"url": web.url("new")});
    let added = call(engine, ASSISTANT, "asked.profiles.add", given).await;
    let added = added.unwrap();
    assert_eq!(added["saved"], true, "{added}");
    assert!(added["why_not"].is_string(), "{added}");
    let rows = phone.rows(&PROFILES).await;
    assert_eq!(rows[0]["id"].to_string(), added["id"].as_str().unwrap());
}

#[tokio::test]
async fn a_text_saved_while_its_update_waits_stays() {
    let web = Slow::new();
    let phone = web.subscribed(AT_ONCE + 1).await;
    let engine = phone.engine();
    let updating = begin(engine, ASSISTANT, "profiles.refresh", json!({}));
    until(|| web.asked().len() == AT_ONCE).await;
    let asked = web.asked();
    let mut all = (1..=AT_ONCE + 1).map(|id| (id, format!("S{id}")));
    let (id, name) = all.find(|(_, name)| !asked.contains(name)).unwrap();

    let own = "rules: ['MATCH,DIRECT']\n";
    let given = json!({"name": name, "content": own});
    let edited = call(engine, Asker::Owner, "asked.profiles.edit", given).await;
    assert_eq!(edited.unwrap()["saved"], true);
    web.open();
    let updated = updating.await.unwrap().unwrap();
    assert_eq!(names(&updated["updated"]).len(), AT_ONCE, "{updated}");
    assert!(!names(&updated["updated"]).contains(&&*name), "{updated}");
    assert_eq!(
        (&updated["failed"], &updated["note"]),
        (&json!([]), &Json::Null)
    );
    assert_eq!(fs::read_to_string(stored(&phone, id)).unwrap(), own);
    assert!(!web.asked().contains(&name));
}

/// After each turn of the state that the update takes until it asks for something.
#[tokio::test]
async fn a_text_saved_as_its_update_starts_stays() {
    for turns in 1.. {
        let web = Slow::new();
        let phone = web.subscribed(1).await;
        fs::create_dir_all(phone.home.path().join("temp")).unwrap();
        fs::write(phone.home.path().join("temp/mine"), "mine").unwrap();
        let engine = phone.engine();
        let (state, net) = (&engine.sources.state, &engine.sources.net);
        let mut held = Hold::on(state);
        let updating = begin(engine, ASSISTANT, "profiles.refresh", json!({}));
        let (mut is_begun, mut is_asking) = (false, false);
        for turn in 1..=turns {
            settled().await;
            is_asking = poll!(pin!(net.ended())).is_pending();
            let begun = state.run(|state| Ok(state.downloads.is_any_for(Item::Profile(1))));
            if turn == turns {
                drop(state.change(|state| {
                    state.write(|_, files| files.place("temp/mine", "profiles/1.yaml"))
                }));
            }
            let next = Hold::on(state);
            drop(held);
            held = next;
            is_begun = begun.await.unwrap();
        }
        drop(held);
        web.open();
        updating.await.unwrap().unwrap();
        let kept = fs::read_to_string(stored(&phone, 1)).unwrap();
        assert!(!is_begun || kept == "mine", "{turns}");
        assert!(turns < 50, "it is never asked for");
        if is_begun && is_asking {
            assert_eq!(web.asked(), ["S1"]);
            break;
        }
    }
}

#[tokio::test]
async fn a_batch_given_up_while_it_is_registered_leaves_nothing_under_way() {
    let phone = phone_of(&json!({})).await;
    let state = &phone.engine().sources.state;
    let items = vec![Item::Profile(1), Item::Profile(2)];
    {
        let mut starting = Box::pin(Mark::start_all(state, items));
        let _ = poll!(&mut starting);
    }
    let left = state.run(|state| Ok(state.downloads.keys()));
    assert!(left.await.unwrap().is_empty());
}

#[tokio::test]
async fn one_that_is_being_updated_is_not_downloaded_again() {
    let web = Slow::new();
    let phone = web.subscribed(2).await;
    let engine = phone.engine();
    let only = json!({"name": "S1"});
    let first = begin(engine, ASSISTANT, "profiles.refresh", only.clone());
    until(|| web.asked() == ["S1"]).await;
    let all = begin(engine, ASSISTANT, "profiles.refresh", json!({}));
    until(|| web.asked().len() == 2).await;
    let again = call(engine, ASSISTANT, "profiles.refresh", only).await;
    let again = again.unwrap();
    assert_eq!(again["already_updating"], json!(["S1"]), "{again}");
    assert_eq!(again["note"], Json::Null, "{again}");

    web.open();
    let first = first.await.unwrap().unwrap();
    assert_eq!(names(&first["updated"]), ["S1"], "{first}");
    let all = all.await.unwrap().unwrap();
    assert_eq!(names(&all["updated"]), ["S2"], "{all}");
    assert_eq!(all["already_updating"], json!(["S1"]), "{all}");
    assert_eq!(web.asked(), ["S1", "S2"]);
    for id in [1, 2] {
        assert_eq!(fs::read_to_string(stored(&phone, id)).unwrap(), SERVED);
    }
}

#[tokio::test]
async fn that_there_is_no_subscription_is_told() {
    let phone = phone_of(&json!({})).await;
    let none = call(phone.engine(), ASSISTANT, "profiles.refresh", json!({}));
    assert!(none.await.unwrap()["note"].is_string());
}

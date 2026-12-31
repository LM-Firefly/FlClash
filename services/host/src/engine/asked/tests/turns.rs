//! What happens between the question and the turn that stores the answer.

use std::fs;
use std::thread;
use std::time::Duration;

use query::offered::Needs;
use serde_json::{json, Value as Json};

use super::super::writing::{write, Of, Over, Write};
use super::super::{call, Asker, IS_LATE, IS_OFF, IS_STALE};
use super::{phone_of, reason, trusted};
use crate::engine::tests::turns::amid;
use crate::run::status::now;
use crate::schema::{PROFILES, RULES};
use crate::settings::edits::Edits;
use crate::tests::fetch::profile;

fn named(label: &str) -> Json {
    let mut row = profile("");
    row["label"] = label.into();
    json!({"profiles": [row]})
}

#[tokio::test]
async fn trust_taken_back_while_a_change_is_checked_saves_nothing() {
    let phone = phone_of(&named("Home")).await;
    let profiles = phone.home.path().join("profiles");
    fs::create_dir_all(&profiles).unwrap();
    fs::write(profiles.join("1.yaml"), "proxies: []\n").unwrap();
    trusted(&phone, true).await;
    let engine = phone.engine();
    let asker = Asker::Assistant { until: None };
    let of = json!({"scope": "global"});
    let listed = call(engine, asker, "asked.rules.list", of).await.unwrap();
    let given = json!({
        "scope": "global", "rule": "MATCH,DIRECT", "version": listed["version"],
    });
    let asked = call(engine, asker, "asked.rules.add", given);
    let refused = amid(engine, 1, asked, |state| {
        state.edit(Edits::default().set("/mcp/allowEditing", false))?;
        Ok(())
    });
    assert_eq!(reason(refused.await.unwrap_err()), IS_OFF);
    assert_eq!(phone.rows(&RULES).await, json!([]));
}

#[tokio::test]
async fn a_change_that_took_too_long_to_look_at_is_not_saved() {
    let phone = phone_of(&named("Home")).await;
    trusted(&phone, true).await;
    let until = now() + 500;
    let looked = Write {
        permit: Asker::Assistant { until: Some(until) }.permit(Needs::Trust),
        over: Over::Adds(Of::Whole(1)),
        basis: None,
        guard: Box::new(move |_| {
            while now() <= until {
                thread::sleep(Duration::from_millis(5));
            }
            Ok(())
        }),
        commands: vec![(
            "profiles.update",
            json!({"id": 1, "set": {"label": "Late"}}),
        )],
    };
    let refused = write(phone.engine(), looked).await.err().unwrap();
    assert_eq!(reason(refused), IS_LATE);
    assert_eq!(phone.rows(&PROFILES).await[0]["label"], "Home");
}

#[tokio::test]
async fn the_user_does_not_overwrite_what_was_changed_meanwhile() {
    let phone = phone_of(&named("Home")).await;
    let engine = phone.engine();
    let given = json!({"name": "Home", "new_name": "Mine"});
    let asked = call(engine, Asker::Owner, "asked.profiles.rename", given);
    let refused = amid(engine, 2, asked, |state| {
        let sql = "UPDATE profiles SET label = 'Theirs'";
        state.database.conn.execute(sql, [])?;
        Ok(())
    });
    assert_eq!(reason(refused.await.unwrap_err()), IS_STALE);
    assert_eq!(phone.rows(&PROFILES).await[0]["label"], "Theirs");
}

#[tokio::test]
async fn an_added_rule_is_searched_as_it_is_shown() {
    const LINK: &str = "https://one.test/s3cr3t";
    let rule = json!({
        "id": 1, "rule_action": "MATCH", "rule_target": LINK, "no_resolve": 0, "src": 0,
    });
    let phone = phone_of(&json!({"rules": [rule]})).await;
    let assistant = Asker::Assistant { until: None };
    let found = async |asker, search: &str| {
        let given = json!({"scope": "global", "search": search});
        let listed = call(phone.engine(), asker, "asked.rules.list", given).await;
        listed.unwrap()["rules"].take()
    };
    assert_eq!(found(assistant, "s3cr3t").await, json!([]));
    let shown = found(assistant, "one.test").await;
    assert!(shown[0]["rule"].is_string() && !shown.to_string().contains("s3cr3t"));
    assert!(found(Asker::Owner, "s3cr3t").await[0]["rule"]
        .as_str()
        .unwrap()
        .contains(LINK));
    trusted(&phone, true).await;
    assert!(found(assistant, "s3cr3t").await[0]["rule"]
        .as_str()
        .unwrap()
        .contains(LINK));
}

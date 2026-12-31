use std::sync::Arc;
use std::time::Duration;

use concord_proto::{ApiError, ErrorData};
use serde_json::{json, Value as Json};
use tokio::time::sleep;

use crate::passwords::{Answer, Passwords};
use crate::run::tests::quiet;
use crate::topics::Topics;

fn answer(number: u64, password: Option<&str>) -> Answer {
    let answer = json!({"number": number, "password": password});
    serde_json::from_value(answer).unwrap()
}

fn is_expired(answered: Result<(), ApiError>) -> bool {
    let state = Some("expired".to_owned());
    answered.is_err_and(|error| error.data == ErrorData::Conflict { state })
}

#[tokio::test(start_paused = true)]
async fn only_the_client_that_set_it_going_gives_the_password() {
    let topics = Arc::<Topics>::default();
    let question = || {
        let shown: Json = serde_json::from_slice(&topics.watch().0).unwrap();
        shown["topics"]["password"].clone()
    };
    let passwords = Passwords::new(topics.clone());
    passwords.publish(None);
    assert!(passwords.ask().await.is_none(), "nobody is there to ask");
    passwords.set_going_by(1);
    for end in ["said", "unsaid", "late", "left", "unheard"] {
        passwords.set_going_by(2);
        let of = passwords.clone();
        let asking = tokio::spawn(async move { of.ask().await });
        quiet().await;
        assert_eq!(question()["client"], 2);
        let number = question()["number"].as_u64().unwrap();
        for (client, number) in [(1, number), (2, number + 1)] {
            let other = answer(number, Some("other"));
            assert!(is_expired(passwords.answer(client, other)));
        }
        passwords.left(1);
        assert!(!question().is_null());
        match end {
            "said" => passwords.answer(2, answer(number, Some("secret"))).unwrap(),
            "unsaid" => passwords.answer(2, answer(number, None)).unwrap(),
            "late" => sleep(Duration::from_secs(120)).await,
            "left" => passwords.left(2),
            _ => asking.abort(),
        }
        quiet().await;
        assert!(question().is_null(), "{end}");
        let late = passwords.answer(2, answer(number, Some("late")));
        assert!(is_expired(late), "{end}");
        let given = asking.await.ok().flatten();
        let given = given.as_deref().map(String::as_str);
        assert_eq!(given, (end == "said").then_some("secret"), "{end}");
    }
}

#[tokio::test(start_paused = true)]
async fn a_client_is_fetched_where_there_is_none_to_ask() {
    let topics = Arc::<Topics>::default();
    let passwords = Passwords::new(topics);
    let (fetched, mut fetches) = tokio::sync::mpsc::unbounded_channel();
    passwords.when_alone(move || fetched.send(()).unwrap());
    let of = passwords.clone();
    let asking = tokio::spawn(async move { of.ask().await });
    let fetch = tokio::time::timeout(Duration::from_secs(1), fetches.recv());
    fetch.await.expect("nothing was fetched").unwrap();
    passwords.set_going_by(7);
    quiet().await;
    passwords.answer(7, answer(1, Some("secret"))).unwrap();
    assert_eq!(asking.await.unwrap().as_deref().unwrap(), "secret");

    passwords.left(7);
    assert!(passwords.ask().await.is_none(), "nobody came");
    fetches.recv().await.unwrap();
}

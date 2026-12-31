use serde::Deserialize;

use crate::rules::{Network, Pausing, Rule};

#[derive(Deserialize)]
struct Case {
    name: String,
    rules: Option<Vec<Rule>>,
    judged: Vec<Judged>,
}

#[derive(Deserialize)]
struct Judged {
    running: bool,
    network: Option<Network>,
    verdict: String,
}

/// The cases the host's rules are held to.
#[test]
fn the_first_rule_that_holds_decides() {
    let cases = include_str!("../../../../test/fixtures/on_demand.json");
    for case in serde_json::from_str::<Vec<Case>>(cases).unwrap() {
        for judged in case.judged.into_iter().filter(|judged| judged.running) {
            let mut pausing = Pausing::default();
            pausing.ruled(case.rules.clone());
            pausing.moved(judged.network);
            let expected = judged.verdict == "pause";
            assert_eq!(pausing.is_paused(), expected, "{}", case.name);
        }
    }
}

use serde::Deserialize;
use serde_json::{json, Value as Json};

use crate::on_demand::{ordered, Network, OnDemand};

#[derive(Deserialize)]
struct Case {
    name: String,
    settings: OnDemand,
    resumed: Option<Network>,
    rules: Json,
}

/// What they come to in a network is held to the same cases in `services/tunnel`.
#[test]
fn the_settings_are_put_in_order() {
    let cases = include_str!("../../../../test/fixtures/on_demand.json");
    for case in serde_json::from_str::<Vec<Case>>(cases).unwrap() {
        let rules = ordered(&case.settings, case.resumed.as_ref());
        assert_eq!(json!(rules), case.rules, "{}", case.name);
    }
}

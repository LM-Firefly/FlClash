use query::asked::{CloseConnections, Closing};
use serde_json::{json, Value as Json};

fn closing(given: Json) -> Closing {
    let given: CloseConnections = serde_json::from_value(given).unwrap();
    given.asked().unwrap()
}

#[test]
fn an_id_is_told_as_not_open_only_where_that_is_known() {
    let answer = |given: Json, more| closing(given).answer([10, 11, 12], more);
    for (ids, more, told) in [
        (
            json!([11]),
            0,
            Some(json!({"asked": 1, "closed": 1, "not_open": []})),
        ),
        (
            json!([3, 11, 20]),
            0,
            Some(json!({"asked": 3, "closed": 1, "not_open": [3, 20]})),
        ),
        (json!([3, 20]), 0, None),
        (
            json!([11, 20]),
            5,
            Some(json!({"asked": 2, "closed": 1, "not_open": [20]})),
        ),
        (
            json!([3, 11, 20]),
            5,
            Some(json!({"asked": 3, "not_open": [20]})),
        ),
        (json!([3]), 5, Some(json!({"asked": 1, "not_open": []}))),
        (json!([20]), 5, None),
    ] {
        assert_eq!(
            answer(json!({ "ids": ids }), more),
            told,
            "{ids}, more: {more}"
        );
    }
    let all = json!({"asked": "all", "closed": 8, "not_open": []});
    assert_eq!(answer(json!({"all": true}), 5), Some(all));
}

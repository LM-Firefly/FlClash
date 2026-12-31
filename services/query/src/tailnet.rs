use concord_proto::types::MeshStatus;
use serde_json::{json, Map, Value as Json};

use crate::View;

/// Masked it has the state and how many peers there are, and no name, address or link.
pub fn told(status: MeshStatus, view: View) -> Json {
    match view {
        View::Whole => renamed(json!(status)),
        View::Masked => json!({
            "state": snake(&crate::seen::word(status.state)),
            "uses_exit_node": !status.exit_node.is_empty(),
            "peers_online": status.peers.iter().filter(|peer| peer.online).count(),
            "peers": status.peers.len(),
        }),
    }
}

/// With the names of fields and states as the other answers write them.
fn renamed(value: Json) -> Json {
    match value {
        Json::Object(fields) => {
            let field = |(name, value): (String, Json)| match value {
                Json::String(state) if name == "state" => (name, snake(&state).into()),
                value => (snake(&name), renamed(value)),
            };
            Json::Object(fields.into_iter().map(field).collect::<Map<_, _>>())
        }
        Json::Array(all) => all.into_iter().map(renamed).collect(),
        value => value,
    }
}

fn snake(name: &str) -> String {
    let mut snake = String::new();
    for char in name.chars() {
        if char.is_ascii_uppercase() {
            snake.push('_');
        }
        snake.push(char.to_ascii_lowercase());
    }
    snake
}

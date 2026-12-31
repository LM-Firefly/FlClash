use serde::{Deserialize, Serialize};

/// How a call came out, by which it is counted.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[cfg_attr(
    feature = "schema",
    derive(schemars::JsonSchema),
    schemars(rename = "McpEnded")
)]
#[serde(rename_all = "snake_case")]
pub enum Ended {
    Well,
    Off,
    Arguments,
    Refused,
    Stale,
    Late,
    #[serde(other)]
    Other,
}

#[derive(Debug)]
pub struct Failed(pub Ended, pub String);

impl<T: Into<String>> From<T> for Failed {
    fn from(why: T) -> Self {
        Failed(Ended::Other, why.into())
    }
}

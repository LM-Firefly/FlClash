//! What an app and its VPN extension leave for each other, as either may be gone.

use serde::{Deserialize, Serialize};
use serde_json::Value as Json;

use crate::Ended;

pub const DIRECTORY: &str = "mcp";
pub const GIVEN: &str = "mcp.json";
pub const PROFILE: &str = "profile.yaml";
/// Beside `DIRECTORY`. Each file is a list of `Counted`, named by a number that grows.
pub const CALLS: &str = "calls";

#[derive(Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Given {
    pub port: u16,
    #[serde(default)]
    pub allow_lan: bool,
    #[serde(default)]
    pub allow_tailscale: bool,
    pub token: String,
    pub version: String,
    pub core_logs: bool,
    pub close_connections: bool,
    pub test_url: String,
    pub trusted: bool,
    pub profile: Option<Current>,
    pub profiles: Json,
    pub file: Option<Written>,
    pub unreadable: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub modules: Vec<Module>,
}

#[derive(Serialize, Deserialize)]
pub struct Current {
    pub id: i64,
    pub name: String,
}

#[derive(Serialize, Deserialize)]
pub struct Written {
    pub size: u64,
    pub sections: Vec<(String, u64, u64)>,
    pub version: Option<String>,
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
pub struct Module {
    pub id: i64,
    pub name: Option<String>,
    pub enabled: bool,
}

/// Without a tool, the token was wrong.
#[derive(Serialize, Deserialize)]
pub struct Counted {
    pub client: String,
    pub ip: String,
    pub tool: String,
    pub ended: Ended,
    pub at: i64,
    pub calls: i64,
    pub millis: i64,
    pub longest: i64,
}

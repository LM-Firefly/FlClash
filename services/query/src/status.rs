use concord_proto::{ApiError, ErrorData};
use serde::Serialize;

/// The extension runs in the VPN itself, and leaves out what it has nothing to say of.
#[derive(Serialize)]
pub struct Status {
    /// Nothing asked of the run is on its way, so what follows is what came of it.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub settled: Option<bool>,
    pub running: bool,
    pub ready: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub suspended: Option<bool>,
    pub version: String,
    pub started_at: Option<u64>,
    pub profile: Option<Profile>,
    pub mode: String,
    pub node: Option<Picked>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tun: Option<Switch>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tun_error: Option<Option<Failure>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub system_proxy: Option<Switch>,
    /// Why the last start failed, or else why the config is not the one that runs.
    pub error: Option<Failure>,
}

#[derive(Clone, Serialize)]
pub struct Profile {
    #[serde(serialize_with = "crate::as_text")]
    pub id: i64,
    pub name: String,
}

#[derive(Serialize)]
pub struct Picked {
    pub group: String,
    pub name: String,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Switch {
    Off,
    Pending,
    On,
    Failed,
}

#[derive(Serialize)]
pub struct Failure {
    pub code: String,
    pub message: String,
}

impl From<&ApiError> for Failure {
    fn from(error: &ApiError) -> Self {
        let code = match &error.data {
            ErrorData::Rejected {
                reason: Some(reason),
                ..
            } => reason,
            data => data.kind(),
        };
        Failure {
            code: code.to_owned(),
            message: error.message.clone(),
        }
    }
}

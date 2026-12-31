use std::borrow::Cow;
use std::fmt::Display;

/// Why a run or a step of it failed, as `run.json` and the app take it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct RunError {
    pub code: Cow<'static, str>,
    pub message: String,
}

pub(crate) type Result<T> = std::result::Result<T, RunError>;

impl RunError {
    pub fn new(code: impl Into<Cow<'static, str>>, message: impl Into<String>) -> Self {
        let (code, message) = (code.into(), message.into());
        Self { code, message }
    }

    pub fn internal(error: impl Display) -> Self {
        Self::new("internal", error.to_string())
    }
}

impl From<std::io::Error> for RunError {
    fn from(error: std::io::Error) -> Self {
        Self::internal(error)
    }
}

impl From<serde_json::Error> for RunError {
    fn from(error: serde_json::Error) -> Self {
        Self::internal(error)
    }
}

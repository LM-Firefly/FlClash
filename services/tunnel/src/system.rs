//! Where the extensions of the two systems differ.

use std::time::Duration;

use crate::error::RunError;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum System {
    Ios,
    Ohos,
}

pub(crate) struct Limits {
    pub call: Duration,
    pub apply: Duration,
    pub last_usage: Duration,
    pub leave: Option<Duration>,
    pub exit: Duration,
}

impl System {
    pub const fn limits(self) -> Limits {
        match self {
            System::Ios => Limits {
                call: Duration::MAX,
                apply: Duration::MAX,
                last_usage: Duration::from_secs(2),
                leave: None,
                exit: Duration::from_secs(4),
            },
            System::Ohos => Limits {
                call: Duration::from_secs(30),
                apply: Duration::from_secs(50),
                last_usage: Duration::from_millis(500),
                leave: Some(Duration::from_secs(1)),
                exit: Duration::from_secs(3),
            },
        }
    }
}

// Of `NEProviderStopReason`, those that someone asked for.
const USER_INITIATED: i64 = 1;
const PROVIDER_DISABLED: i64 = 5;
const CONFIGURATION_DISABLED: i64 = 9;
const CONFIGURATION_REMOVED: i64 = 10;
const SUPERCEDED: i64 = 11;

pub(crate) fn lost(reason: i64) -> Option<RunError> {
    match reason {
        USER_INITIATED
        | PROVIDER_DISABLED
        | CONFIGURATION_DISABLED
        | CONFIGURATION_REMOVED
        | SUPERCEDED => None,
        _ => {
            let message = format!("The system stopped the tunnel ({reason})");
            Some(RunError::new(format!("system_{reason}"), message))
        }
    }
}

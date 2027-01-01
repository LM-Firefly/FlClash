//! What the Core and a server say of a failure, for who has neither at hand.

use concord_proto::types::Issue;
use concord_proto::{ApiError, ErrorData};

pub(in crate::engine) fn of_config(mut error: ApiError) -> ApiError {
    let message = &error.message;
    let message = message
        .strip_prefix("the profile made: ")
        .unwrap_or(message);
    let lacking = [
        (": proxy [", "there is no proxy or group"),
        (": rule set [", "there is no rule set"),
        (": sub-rule [", "there is no sub-rule"),
    ];
    let named = message.strip_suffix("] not found");
    let found = lacking.into_iter().find_map(|(what, there_is_no)| {
        let (place, name) = named?.rsplit_once(what)?;
        let place = place.strip_suffix(" error").unwrap_or(place);
        Some(format!("{place}: {there_is_no} called \"{name}\""))
    });
    let member = message.strip_suffix("' not found");
    let member = member.and_then(|named| named.rsplit_once(": '"));
    let found = found.or_else(|| {
        let (place, name) = member.filter(|(place, _)| place.starts_with("proxy group["))?;
        Some(format!(
            "{place}: there is no proxy, group or provider called \"{name}\""
        ))
    });
    let message = found.unwrap_or_else(|| message.to_owned());
    if let ErrorData::Rejected { issues, .. } = &mut error.data {
        if let [Issue { message: told, .. }] = &mut issues[..] {
            told.clone_from(&message);
        }
    }
    error.message = message;
    error
}

pub(super) fn of_download(error: ApiError) -> String {
    let ErrorData::Rejected {
        reason: Some(reason),
        status,
        ..
    } = &error.data
    else {
        return error.message;
    };
    let why = &error.message;
    match (reason.as_str(), status) {
        ("request_bad_response", Some(status @ (401 | 403 | 404 | 410))) => {
            format!("The server refused the link ({status}). The link may have expired.")
        }
        ("request_bad_response", Some(status @ 500..)) => {
            format!("The server of the link cannot be reached or does not work now ({status}).")
        }
        ("request_bad_response", Some(status)) => {
            format!("The server of the link answered with {status} and no file.")
        }
        ("rule_set_invalid" | "rule_set_empty", _) => "The link gives no rule set.".into(),
        ("request_dns", _) => format!("The server of the link was not found: {why}"),
        ("request_timeout", _) => "The server of the link did not answer in time.".into(),
        ("request_connection", _) => format!("The server of the link cannot be reached: {why}"),
        _ => error.message,
    }
}

pub(super) fn saying(mut error: ApiError, told: String) -> ApiError {
    if let ErrorData::Rejected { issues, .. } = &mut error.data {
        issues.retain(|issue| issue.message != error.message);
    }
    error.message = told;
    error
}

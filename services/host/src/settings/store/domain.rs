//! Where `shared_preferences` has put the settings since the first version.

use std::io;
use std::path::Path;

use objc2_core_foundation::{
    kCFPreferencesAnyHost, kCFPreferencesCurrentUser, CFArray, CFBoolean, CFDictionary, CFNumber,
    CFPreferencesCopyMultiple, CFPreferencesSetMultiple, CFPreferencesSynchronize, CFRetained,
    CFString, CFType, Type,
};
use serde_json::Value as Json;

use super::Values;
use crate::{Error, Result};

fn scope() -> [&'static CFString; 2] {
    // SAFETY: constants of the framework.
    unsafe { [kCFPreferencesCurrentUser, kCFPreferencesAnyHost] }
}

pub(super) fn read(domain: &str) -> Result<Values> {
    synchronize(domain)?;
    let (id, [user, host]) = (CFString::from_str(domain), scope());
    let all = CFPreferencesCopyMultiple(None, &id, user, host);
    // SAFETY: preferences have text keys, and every value is an object.
    let all = unsafe { CFRetained::cast_unchecked::<CFDictionary<CFString, CFType>>(all) };
    let (keys, values) = all.to_vecs();
    let held = keys.iter().zip(&values);
    let held = held.filter_map(|(key, value)| Some((key.to_string(), json(value)?)));
    Ok(held.collect())
}

pub(super) fn write(domain: &str, changes: &Values) -> Result<()> {
    let (mut keys, mut values, mut gone) = (vec![], vec![], vec![]);
    for (key, value) in changes {
        let key = CFString::from_str(key);
        if value.is_null() {
            gone.push(key);
            continue;
        }
        let value = preference(value).ok_or_else(|| failed(domain, "no preference holds it"))?;
        keys.push(key);
        values.push(value);
    }
    let [keys, gone] = [&keys, &gone].map(|keys| keys.iter().map(|key| &**key).collect::<Vec<_>>());
    let values: Vec<_> = values.iter().map(|value| &**value).collect();
    let set = CFDictionary::from_slices(&keys, &values);
    let gone = CFArray::from_objects(&gone);
    let (set, gone) = (Some(set.as_opaque()), Some(gone.as_opaque()));
    let (id, [user, host]) = (CFString::from_str(domain), scope());
    // SAFETY: text keys, with values that are property lists.
    unsafe { CFPreferencesSetMultiple(set, gone, &id, user, host) };
    synchronize(domain)
}

fn synchronize(domain: &str) -> Result<()> {
    let (id, [user, host]) = (CFString::from_str(domain), scope());
    match CFPreferencesSynchronize(&id, user, host) {
        true => Ok(()),
        false => Err(failed(domain, "the preferences are not to be had")),
    }
}

fn failed(domain: &str, why: &str) -> Error {
    let file = format!("~/Library/Preferences/{domain}.plist");
    Error::io(Path::new(&file))(io::Error::other(why))
}

fn json(value: &CFType) -> Option<Json> {
    if let Some(text) = value.downcast_ref::<CFString>() {
        return Some(text.to_string().into());
    }
    if let Some(flag) = value.downcast_ref::<CFBoolean>() {
        return Some(flag.as_bool().into());
    }
    let number = value.downcast_ref::<CFNumber>()?;
    let whole = number.as_i64().map(Json::from);
    whole.or_else(|| number.as_f64().map(Json::from))
}

fn preference(value: &Json) -> Option<CFRetained<CFType>> {
    match value {
        Json::String(text) => Some(CFString::from_str(text).into()),
        Json::Bool(flag) => Some(CFBoolean::new(*flag).retain().into()),
        Json::Number(number) => Some(match number.as_i64() {
            Some(whole) => CFNumber::new_i64(whole).into(),
            None => CFNumber::new_f64(number.as_f64()?).into(),
        }),
        _ => None,
    }
}

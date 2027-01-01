//! What MCP in the VPN extension of iOS and HarmonyOS needs of what only the app has, left where both
//! read. The app may be closed while it answers.

use std::fs;
use std::future::pending;
use std::io;
use std::path::Path;
use std::sync::Arc;

use concord_proto::ApiError;
use mcp::handed::{Current, Given, Module, Written, CALLS, DIRECTORY, GIVEN, PROFILE};
use serde_json::json;
use sha2::{Digest, Sha256};
use tokio::sync::watch;

use crate::api::Topic;
use crate::engine::asked::{handed as installed, profile_version};
use crate::engine::control::Engine;
use crate::error::Error;
use crate::files::{hex, profile_entries, read_text, remove, resolve, write_private};
use crate::listed_profiles::listed;
use crate::making::on_parse_stack;
use crate::mask::{masked, sections};
use crate::run::status::{NoticeKind, Shown};
use crate::settings::Settings;

/// Another one each time the extension has to read `mcp.json` again. Null once it is gone.
pub(crate) const HANDED: Topic<Option<String>> = Topic::new("mcp_handed");

const MADE_OF: [&str; 5] = [
    "appSettingProps",
    "currentProfileId",
    "mcp",
    "patchClashConfig",
    "profiles",
];
/// Modules have no topic of their own.
const TABLES: [&str; 1] = ["tables"];
const CHANGED: &str = "The permission has just changed. Ask again.";

/// Made again with each apply too, which may have downloaded the profile.
pub(crate) async fn hand_over(engine: Arc<Engine>, shown: Arc<Shown>) {
    let Some(directory) = engine
        .sources
        .shared
        .as_ref()
        .map(|shared| shared.join(DIRECTORY))
    else {
        return;
    };
    let mut applies = shown.applies();
    let mut told = None;
    loop {
        let seen = engine.topics.rev();
        let left = tokio::select! {
            biased;
            () = engine.topics.changed(&["mcp"], seen) => continue,
            left = leave(&engine, &directory) => left,
        };
        let mut failed = None;
        let (handed, modules) = match left {
            Ok(left) => left.unzip(),
            Err(error) => {
                // What is there may be more than the user still allows.
                let stays = remove(&directory).err().map(ApiError::from);
                engine.log(&format!("what MCP answers with: {error}"));
                let handed = stays.as_ref().map(|why| why.message.clone());
                failed = Some(stays.unwrap_or(error));
                (handed, None)
            }
        };
        let why = failed.as_ref().map(|why| why.message.clone());
        if let Some(failed) = failed.filter(|_| why != told) {
            shown.failed(NoticeKind::ActionFailed, &failed);
        }
        told = why;
        engine.topics.publish([HANDED.showing(&handed)].into());
        outdated(&engine, &mut applies, seen, modules).await;
    }
}

/// Returns once what was handed over after `seen` is no longer how it is.
async fn outdated(
    engine: &Engine,
    applies: &mut watch::Receiver<u64>,
    mut seen: u64,
    handed: Option<Vec<Module>>,
) {
    let others = seen;
    let modules_changed = async {
        let Some(handed) = handed else {
            return pending().await;
        };
        loop {
            engine.topics.changed(&TABLES, seen).await;
            seen = engine.topics.rev();
            let is_same = installed(engine).await.is_ok_and(|now| now == handed);
            if !is_same {
                return;
            }
        }
    };
    tokio::select! {
        () = engine.topics.changed(&MADE_OF, others) => {}
        Ok(()) = applies.changed() => {}
        () = modules_changed => {}
    }
}

fn trusts(settings: &Settings) -> bool {
    settings.mcp_is_on() && settings.mcp()["allowEditing"] == true
}

/// Leaves of what is there only what needs no trust, before anything that takes its time.
fn take_back(engine: &Engine, directory: &Path) -> Result<(), ApiError> {
    let given = read_text(&directory.join(GIVEN))?;
    let given = given.and_then(|given| serde_json::from_str::<Given>(&given).ok());
    let Some(given) = given.filter(|given| given.trusted) else {
        return Ok(());
    };
    let less = Given {
        trusted: false,
        file: None,
        unreadable: Some(CHANGED.into()),
        modules: vec![],
        ..given
    };
    let handed = give(directory, &less)?;
    engine
        .topics
        .publish([HANDED.showing(&Some(handed))].into());
    Ok(())
}

fn give(directory: &Path, given: &Given) -> Result<String, ApiError> {
    let given = json!(given).to_string();
    write_private(&directory.join(GIVEN), given.as_bytes())?;
    Ok(hex(&Sha256::digest(given)))
}

/// Broken off at any await, it has left nothing half done.
async fn leave(
    engine: &Engine,
    directory: &Path,
) -> Result<Option<(String, Vec<Module>)>, ApiError> {
    let shown = engine.sources.shown();
    if shown.is_ok_and(|(settings, _)| !trusts(&settings)) {
        take_back(engine, directory)?;
    }
    let home = engine.sources.host.home.clone();
    let read = engine.sources.state.run(move |state| {
        let (settings, profiles) = (state.settings(), listed(state)?);
        let current = profiles.iter().find(|profile| profile.current);
        let current = current.map(|profile| Current {
            id: profile.id,
            name: profile.name.clone(),
        });
        let path = current.as_ref().map(|current| {
            let [entry, _] = profile_entries(current.id);
            resolve(&home, &entry)
        });
        Ok((settings, profiles, current, path))
    });
    let (settings, profiles, profile, path) = read.await?;
    engine.sources.take_calls().await;
    if !settings.mcp_is_on() {
        remove(directory)?;
        return Ok(None);
    }
    let trusted = trusts(&settings);
    let modules = installed(engine).await?;
    let text = path.map(|path| read_text(&path)).transpose()?.flatten();
    let version = profile
        .as_ref()
        .zip(text.as_ref().filter(|_| trusted))
        .map(|(profile, text)| profile_version(profile.id, text));
    let made = match text {
        None => Err("No profile is chosen, or it has no file.".to_owned()),
        Some(text) => {
            let parsed = on_parse_stack(move || {
                let text = match trusted {
                    true => text.trim_start_matches('\u{feff}').to_owned(),
                    false => masked(&text)?,
                };
                let sections = sections(&text).unwrap_or_default();
                Ok((text, sections))
            });
            parsed.await?
        }
    };
    for made in [directory, &directory.with_file_name(CALLS)] {
        fs::create_dir_all(made).map_err(Error::io(made))?;
        shelter(made).map_err(Error::io(made))?;
    }
    let path = directory.join(PROFILE);
    let (file, unreadable) = match made {
        Ok((text, sections)) => {
            write_private(&path, text.as_bytes())?;
            let written = Written {
                size: text.len() as u64,
                sections: sections
                    .into_iter()
                    .map(|(name, start, end)| (name, start as u64, end as u64))
                    .collect(),
                version,
            };
            (Some(written), None)
        }
        Err(why) => {
            remove(&path)?;
            (None, Some(why))
        }
    };
    let mcp = settings.mcp();
    let given = Given {
        port: mcp["port"].as_u64().unwrap_or_default() as u16,
        allow_lan: mcp["allowLan"] == true,
        allow_tailscale: mcp["allowTailscale"] == true,
        token: mcp.text("token").to_owned(),
        version: engine.sources.host.build.clone(),
        core_logs: settings.app()["openLogs"] == true,
        close_connections: settings.app()["closeConnections"] == true,
        test_url: settings.patch().text("test-url").to_owned(),
        trusted,
        profile,
        profiles: json!(profiles),
        file,
        unreadable,
        modules: modules.clone(),
    };
    Ok(Some((give(directory, &given)?, modules)))
}

/// Of the files made in it: they can be read from the first time the phone is unlocked, and no
/// backup has them.
#[cfg(target_os = "ios")]
fn shelter(directory: &Path) -> io::Result<()> {
    use objc2_core_foundation::{
        kCFBooleanTrue, kCFURLFileProtectionCompleteUntilFirstUserAuthentication,
        kCFURLFileProtectionKey, kCFURLIsExcludedFromBackupKey, CFType, CFURL,
    };
    let refused = || io::Error::other("it cannot be protected");
    let url = CFURL::from_directory_path(directory).ok_or_else(refused)?;
    // SAFETY: the values are of the types the keys take, and no error is asked for.
    let is_set = unsafe {
        let class = kCFURLFileProtectionCompleteUntilFirstUserAuthentication;
        let set = |key, value| url.set_resource_property_for_key(key, value, std::ptr::null_mut());
        set(
            kCFURLFileProtectionKey,
            class.map(|class| -> &CFType { class }),
        ) && set(
            kCFURLIsExcludedFromBackupKey,
            kCFBooleanTrue.map(|yes| -> &CFType { yes }),
        )
    };
    is_set.then_some(()).ok_or_else(refused)
}

#[cfg(not(target_os = "ios"))]
fn shelter(_: &Path) -> io::Result<()> {
    Ok(())
}

use std::collections::BTreeMap;
use std::sync::Arc;

use serde::Deserialize;
use serde_json::json;
use tokio::sync::watch;

use super::actions::Action;
use super::control::Engine;
use super::running::HOTKEYS;
use crate::desktop::hotkey::{HotKeyModifier, HotKeySpec};
use crate::desktop::Platform;
use crate::settings::Settings;

type Refused = BTreeMap<Action, String>;

#[derive(Clone, Debug, PartialEq, Deserialize)]
pub(super) struct Binding {
    pub action: Action,
    pub key: Option<u32>,
    pub modifiers: Vec<HotKeyModifier>,
}

impl Binding {
    /// Whether the system can take it at all.
    pub fn is_global(&self) -> bool {
        let is_own = |modifier| matches!(modifier, HotKeyModifier::Fn | HotKeyModifier::CapsLock);
        !self.modifiers.iter().copied().all(is_own)
    }
}

/// Registers the hotkeys the settings name, and none while one is recorded, so
/// that the recorder is given a combination that is taken.
pub(super) async fn follow<P: Platform>(
    engine: Arc<Engine>,
    platform: Arc<P>,
    refuses: watch::Sender<Refused>,
) {
    let mut settings = engine.sources.settings.subscribe();
    let mut recordings = engine.recordings.subscribe();
    let mut held = None;
    while !engine.is_leaving() {
        let is_recording = *recordings.borrow_and_update() > 0;
        let shown = settings.borrow_and_update().clone();
        let wanted = match shown.filter(|_| !is_recording) {
            Some((settings, _)) => bindings(&settings),
            None => vec![],
        };
        if held.as_ref() != Some(&wanted) {
            let refused = register(&engine, &platform, &wanted).await;
            if !is_recording {
                let named = refused.iter().filter_map(|(action, why)| {
                    Some((json!(action).as_str()?.to_owned(), why.clone()))
                });
                let topic = HOTKEYS.showing(&named.collect());
                engine.topics.publish(BTreeMap::from([topic]));
                refuses.send_replace(refused);
            }
            held = Some(wanted);
        }
        let changed = tokio::select! {
            changed = settings.changed() => changed,
            changed = recordings.changed() => changed,
        };
        if changed.is_err() {
            return;
        }
    }
}

pub(super) fn bindings(settings: &Settings) -> Vec<Binding> {
    let bound = settings
        .hot_keys()
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|binding| {
            let binding = Binding::deserialize(binding).ok()?;
            (binding.key.is_some() && !binding.modifiers.is_empty()).then_some(binding)
        });
    bound.collect()
}

/// Answers why the system refused those it did, by action.
async fn register<P: Platform>(
    engine: &Arc<Engine>,
    platform: &Arc<P>,
    bindings: &[Binding],
) -> Refused {
    let specs = bindings.iter().map(|binding| HotKeySpec {
        id: binding.action as u32,
        key: binding.key.unwrap_or_default(),
        modifiers: binding.modifiers.clone(),
    });
    let pressed = {
        let (engine, platform) = (engine.clone(), platform.clone());
        let actions: Vec<_> = bindings.iter().map(|binding| binding.action).collect();
        move |id| {
            if let Some(action) = actions.iter().find(|action| **action as u32 == id) {
                engine.spawn(engine.clone().act(platform.clone(), *action));
            }
        }
    };
    let registered = platform.set_hot_keys(specs.collect(), pressed).await;
    if let (Err(reason), false) = (&registered, bindings.is_empty()) {
        engine.log(&format!("no hotkey is registered: {reason}"));
    }
    let mut refused = BTreeMap::new();
    for Binding { action, .. } in bindings {
        let reason = match &registered {
            Ok(failures) => {
                let mut failures = failures.iter();
                let failure = failures.find(|failure| failure.id == *action as u32);
                failure.map(|failure| &failure.reason)
            }
            Err(reason) => Some(reason),
        };
        if let Some(reason) = reason {
            if registered.is_ok() {
                engine.log(&format!("hotkey {action:?} not registered: {reason}"));
            }
            refused.insert(*action, reason.clone());
        }
    }
    refused
}

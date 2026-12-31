use concord_proto::ApiError;
use serde::Deserialize;
use serde_json::{Map, Value as Json};

use super::salvage::{decode, Field, Kind, Model};
use super::{defaults, SETTINGS};

/// Changes to single settings by JSON pointer, such as
/// `/patchClashConfig/mode`. A list or a map is replaced whole.
#[derive(Debug, Default, Deserialize)]
pub(crate) struct Edits {
    #[serde(default)]
    set: Map<String, Json>,
    /// Back to the default, which setting to null is not.
    #[serde(default)]
    unset: Vec<String>,
}

impl Edits {
    pub fn set(mut self, path: &str, value: impl Into<Json>) -> Self {
        self.set.insert(path.into(), value.into());
        self
    }

    pub(super) fn apply(&self, settings: &Json) -> Result<Json, ApiError> {
        let mut edited = settings.clone();
        let set = self.set.iter().map(|(path, value)| (path, Some(value)));
        let unset = self.unset.iter().map(|path| (path, None));
        for (path, value) in set.chain(unset) {
            let refused = |why| ApiError::invalid_field(path, why);
            let field = field_at(SETTINGS, path).ok_or_else(|| refused("no such setting"))?;
            let value = match value {
                Some(value) => taken(field, value),
                None => usual(field, path),
            };
            let value = value.ok_or_else(|| refused("not a value it takes"))?;
            let held = edited.pointer_mut(path);
            *held.ok_or_else(|| refused("nothing to change"))? = value;
        }
        Ok(edited)
    }
}

fn field_at(model: &'static Model, path: &str) -> Option<&'static Field> {
    let mut parts = path.strip_prefix('/')?.splitn(2, '/');
    let name = parts.next()?;
    let field = model.iter().find(|(field, ..)| *field == name)?;
    match (parts.next(), &field.1) {
        (None, _) => Some(field),
        (Some(rest), Kind::Model(model) | Kind::Mended(model) | Kind::MaybeModel(model)) => {
            field_at(model, &format!("/{rest}"))
        }
        _ => None,
    }
}

fn usual((_, kind, default): &Field, path: &str) -> Option<Json> {
    let usual = defaults().pointer(path).cloned();
    usual.or_else(|| kind.absent(default))
}

fn taken((_, kind, default): &Field, value: &Json) -> Option<Json> {
    if value.is_null() {
        return kind.absent(default).filter(Json::is_null);
    }
    let taken = match kind {
        Kind::Mended(model) => decode(model, value)?,
        kind => kind.decode(value)?,
    };
    let corrected = matches!(kind, Kind::With(_)) && !value.is_array() && taken != *value;
    (!corrected).then_some(taken)
}

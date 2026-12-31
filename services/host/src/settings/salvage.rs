//! Reads stored settings as the models in `lib/models` do: by field, each with
//! its default, and a value that cannot be read loses only itself.

use serde_json::{Map, Number, Value as Json};

use super::password;

pub(crate) enum Kind {
    Flag,
    Whole,
    Real,
    Text,
    Word(&'static [&'static str]),
    Texts,
    Wholes,
    Words(&'static [&'static str]),
    TextMap,
    WholeMap,
    /// Those of the words it lists, in their order.
    Picked(&'static [&'static str]),
    Model(&'static Model),
    /// Loses only what is damaged in it, so it is there even when all of it is.
    Mended(&'static Model),
    MaybeModel(&'static Model),
    Models(&'static Model),
    ModelMap(&'static Model),
    NamedModels(&'static [&'static str], &'static Model),
    Map(&'static Kind),
    Secret,
    With(fn(&Json) -> Option<Json>),
}

/// A name, how its value reads, and the JSON of its default, blank where it has
/// to be given.
pub(crate) type Field = (&'static str, Kind, &'static str);

pub(crate) type Model = [Field];

pub(crate) fn read(model: &Model, json: &Json) -> Json {
    let salvaged = || {
        let kept = json.as_object().map(|map| {
            let accepts = |kept: &Json| decode(model, kept).is_some();
            Json::Object(entries(map, &accepts))
        });
        decode(model, &kept.unwrap_or_else(empty))
    };
    let decoded = decode(model, json).or_else(salvaged);
    decoded.expect("what was accepted decodes")
}

fn parsed(default: &str) -> Json {
    serde_json::from_str(default).expect("a default is JSON")
}

fn empty() -> Json {
    Json::Object(Map::new())
}

pub(super) fn decode(model: &Model, json: &Json) -> Option<Json> {
    let given = json.as_object()?;
    let fields = model.iter().map(|(name, kind, default)| {
        let value = match given.get(*name).filter(|value| !value.is_null()) {
            Some(value) => kind.decode(value)?,
            None => kind.absent(default)?,
        };
        Some(((*name).to_owned(), value))
    });
    fields.collect::<Option<Map<_, _>>>().map(Json::Object)
}

impl Kind {
    /// What a field that is not given holds, unless it has to be.
    pub(super) fn absent(&self, default: &str) -> Option<Json> {
        match self {
            Kind::Model(model) | Kind::Mended(model) => decode(model, &parsed(default)),
            Kind::MaybeModel(_) => Some(Json::Null),
            _ => (!default.is_empty()).then(|| parsed(default)),
        }
    }

    pub(super) fn decode(&self, value: &Json) -> Option<Json> {
        let list = |item: &dyn Fn(&Json) -> Option<Json>| {
            let items = value.as_array()?.iter().map(item);
            items.collect::<Option<Vec<_>>>().map(Json::Array)
        };
        let map = |item: &dyn Fn(&Json) -> Option<Json>| {
            let entries = value.as_object()?.iter();
            let entries = entries.map(|(key, value)| Some((key.clone(), item(value)?)));
            entries.collect::<Option<Map<_, _>>>().map(Json::Object)
        };
        match self {
            Kind::Flag => value.is_boolean().then(|| value.clone()),
            Kind::Whole => whole(value),
            Kind::Real => value.as_f64().map(Json::from),
            Kind::Text => text(value),
            Kind::Word(words) => words.contains(&value.as_str()?).then(|| value.clone()),
            Kind::Texts => list(&text),
            Kind::Wholes => list(&whole),
            Kind::Words(words) => {
                let mut found = vec![];
                for word in value.as_array()? {
                    if !words.contains(&word.as_str()?) {
                        return None;
                    }
                    if !found.contains(word) {
                        found.push(word.clone());
                    }
                }
                Some(found.into())
            }
            Kind::TextMap => map(&text),
            Kind::WholeMap => map(&whole),
            Kind::Picked(words) => {
                let given = value.as_array()?;
                let picked = words.iter().map(|word| Json::from(*word));
                Some(picked.filter(|word| given.contains(word)).collect())
            }
            Kind::Model(model) | Kind::MaybeModel(model) => decode(model, value),
            Kind::Mended(model) => value.is_object().then(|| read(model, value)),
            Kind::Models(model) => list(&|value| decode(model, value)),
            Kind::ModelMap(model) => map(&|value| decode(model, value)),
            Kind::NamedModels(names, model) => {
                let known = |name: &String| names.contains(&name.as_str());
                let all_known = value.as_object()?.keys().all(known);
                all_known.then(|| map(&|value| decode(model, value)))?
            }
            Kind::Map(kind) => map(&|value| kind.decode(value)),
            Kind::Secret => password::hidden(value),
            Kind::With(read) => read(value),
        }
    }
}

pub(super) fn overlay(model: &Model, stored: &Json, read: &Json) -> Json {
    let (Some(stored), Some(read)) = (stored.as_object(), read.as_object()) else {
        return read.clone();
    };
    let mut merged = stored.clone();
    for (name, value) in read {
        let field = model.iter().find(|(field, ..)| field == name);
        let value = match (field, stored.get(name)) {
            (
                Some((_, Kind::Model(model) | Kind::Mended(model) | Kind::MaybeModel(model), _)),
                Some(stored),
            ) => overlay(model, stored, value),
            _ => value.clone(),
        };
        merged.insert(name.clone(), value);
    }
    merged.into()
}

fn text(value: &Json) -> Option<Json> {
    value.is_string().then(|| value.clone())
}

/// Dart's `toInt`, which cuts a fraction off and stops at the ends of an `i64`.
pub(super) fn whole(value: &Json) -> Option<Json> {
    let number = value.as_i64().or_else(|| Some(value.as_f64()? as i64));
    number.map(Json::from)
}

type Accepts<'a> = &'a dyn Fn(&Json) -> bool;

fn salvage(value: &Json, accepts: Accepts) -> Option<Json> {
    if accepts(value) {
        return Some(value.clone());
    }
    // Left empty, a list would read as one the user cleared.
    let kept = match value {
        Json::Object(map) => Some(entries(map, accepts))
            .filter(|kept| !kept.is_empty())
            .map(Json::Object),
        Json::Array(list) => Some(items(list, accepts))
            .filter(|kept| !kept.is_empty())
            .map(Json::Array),
        _ => None,
    };
    kept.filter(|kept| accepts(kept))
}

fn entries(map: &Map<String, Json>, accepts: Accepts) -> Map<String, Json> {
    let mut kept = Map::new();
    for (key, value) in map {
        let found = salvage(value, &|candidate| {
            let mut with = kept.clone();
            with.insert(key.clone(), candidate.clone());
            accepts(&Json::Object(with))
        });
        kept.extend(found.map(|value| (key.clone(), value)));
    }
    kept
}

fn items(list: &[Json], accepts: Accepts) -> Vec<Json> {
    let mut kept = vec![];
    for item in list {
        let found = salvage(item, &|candidate| {
            accepts(&Json::Array(
                [&kept[..], std::slice::from_ref(candidate)].concat(),
            ))
        });
        kept.extend(found);
    }
    kept
}

pub(crate) fn shown(value: &Json) -> String {
    match value {
        Json::String(text) => text.clone(),
        Json::Number(number) => number_text(number),
        other => other.to_string(),
    }
}

fn number_text(number: &Number) -> String {
    if let Some(whole) = number.as_i64() {
        return whole.to_string();
    }
    let number = number
        .as_f64()
        .expect("a JSON number is an i64, a u64 or an f64");
    let size = number.abs();
    if size != 0.0 && !(1e-6..1e21).contains(&size) {
        let text = format!("{number:e}");
        return match text.contains("e-") {
            true => text,
            false => text.replace('e', "e+"),
        };
    }
    let text = number.to_string();
    match text.contains('.') {
        true => text,
        false => text + ".0",
    }
}

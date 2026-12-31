use serde_json::{json, Value as Json};

use super::golden;
use crate::settings::salvage::Kind;
use crate::settings::{
    former, read, Model, DNS_KEYS, GENERAL_KEYS, GROUP_OPTIONS, NORMAL_DNS_KEYS, NTP_KEYS,
    OVERRIDES, PROVIDER_OPTIONS, REFUSED_EMPTY, SETTINGS, SNIFFED, SNIFFER_KEYS, TUN_KEYS,
};

/// The names only `model` has. It may leave out one that holds null.
fn unread(path: &str, found: &Json, model: &Json) -> Vec<String> {
    let (Some(found), Some(model)) = (found.as_object(), model.as_object()) else {
        assert_eq!(found, model, "{path}");
        return vec![];
    };
    let mut unread = vec![];
    for (name, value) in found {
        let path = format!("{path}/{name}");
        match model.get(name) {
            Some(held) => unread.extend(self::unread(&path, value, held)),
            None => assert!(value.is_null(), "no {path}"),
        }
    }
    let more = model.keys().filter(|name| !found.contains_key(*name));
    unread.extend(more.map(|name| format!("{path}/{name}")));
    unread
}

/// From `test/host/settings_samples_test.dart`.
fn sample_of(name: &str) -> [Json; 3] {
    if name == "settings" {
        let mut every = golden("settings/every");
        return ["settings", "probes", "taken"].map(|part| every[part].take());
    }
    let mut models = golden("settings");
    let taken = models["taken"][name].take();
    [models[name].take(), models["probes"].take(), taken]
}

#[test]
fn names_and_defaults_are_those_of_the_models() {
    let models = golden("settings");
    let compare = |name: &str, table: &Model| {
        let mut unread = unread("", &read(table, &json!({})), &sample_of(name)[0]);
        unread.sort();
        unread
    };
    let missing = compare("settings", SETTINGS);
    assert!(
        missing.is_empty(),
        "add these to services/host/src/settings/mod.rs or app.rs: {missing:?}"
    );
    assert_eq!(compare("overrides", OVERRIDES), [""; 0]);
    assert_eq!(compare("provider", PROVIDER_OPTIONS), ["/memberLayout"]);
    let columns = [
        "/id",
        "/memberLayout",
        "/name",
        "/profileId",
        "/proxies",
        "/type",
        "/use",
    ];
    assert_eq!(compare("group", GROUP_OPTIONS), columns);
    assert_eq!(compare("sniff", SNIFFED), [""; 0]);
    for (name, keys) in [
        ("dns", DNS_KEYS),
        ("normal dns", NORMAL_DNS_KEYS),
        ("refused empty dns", REFUSED_EMPTY),
        ("ntp", NTP_KEYS),
        ("sniffer", SNIFFER_KEYS),
        ("tun", TUN_KEYS),
        ("general", GENERAL_KEYS),
    ] {
        assert_eq!(json!(keys), models["keys"][name], "{name}");
    }
}

const MODELS: [(&str, &Model); 5] = [
    ("settings", SETTINGS),
    ("overrides", OVERRIDES),
    ("provider", PROVIDER_OPTIONS),
    ("sniff", SNIFFED),
    ("group", GROUP_OPTIONS),
];

fn words(model: &Model) -> Vec<&'static str> {
    let words = model.iter().flat_map(|(_, kind, _)| match kind {
        Kind::Word(words) => words.to_vec(),
        Kind::Model(model) | Kind::Mended(model) | Kind::MaybeModel(model) => words(model),
        Kind::ModelMap(model) => words(model),
        _ => vec![],
    });
    words.collect()
}

/// Each value by its path, a map that holds something being its values.
fn values(path: &str, value: &Json) -> Vec<(String, Json)> {
    match value.as_object().filter(|map| !map.is_empty()) {
        Some(map) => map
            .iter()
            .flat_map(|(name, value)| values(&format!("{path}/{name}"), value))
            .collect(),
        None => vec![(path.to_owned(), value.clone())],
    }
}

/// Those the app only reads as the host mended them. It must know the same words.
const MENDED: [&str; 6] = [
    "/currentProfileId",
    "/themeProps/primaryColor",
    "/themeProps/liquidGlass",
    "/appSettingProps/dashboardWidgets",
    "/proxiesStyleProps/iconStyle",
    "/proxiesStyleProps/cardType",
];

fn holds(found: &Json, given: &Json) -> bool {
    match (found.as_array(), given.as_array()) {
        (Some(found), Some(given)) => given.iter().all(|item| found.contains(item)),
        _ => found == given,
    }
}

#[test]
fn each_setting_takes_what_the_models_take() {
    for (name, model) in MODELS {
        let [_, probes, sample] = sample_of(name);
        let probes = probes.as_array().unwrap();
        for word in words(model) {
            assert!(probes.contains(&word.into()), "{name}: {word}");
        }
        let mut unread = vec![];
        for (path, default) in values("", &read(model, &json!({}))) {
            let Some(expected) = sample[&path[1..]].as_str() else {
                unread.push(path);
                continue;
            };
            let mut taken = json!({});
            for (index, probe) in probes.iter().enumerate() {
                let keys = path[1..].rsplit('/');
                let given = keys.fold(probe.clone(), |value, key| json!({key: value}));
                let given = match name {
                    "settings" => former::renamed(given.as_object().unwrap().clone()).into(),
                    _ => given,
                };
                let found = read(model, &given).pointer(&path).unwrap().clone();
                if found != default {
                    taken[index.to_string()] = found;
                }
            }
            let expected: Json = serde_json::from_str(expected).unwrap();
            if MENDED.contains(&path.as_str()) {
                for (index, probe) in probes.iter().enumerate() {
                    let index = index.to_string();
                    let as_given = expected.get(&index).unwrap_or(&default) == probe;
                    let found = taken.get(&index).unwrap_or(&default);
                    assert!(!as_given || holds(found, probe), "{path}: {probe}");
                }
                continue;
            }
            assert_eq!(taken, expected, "{name}{path}");
        }
        let by_itself: &[&str] = if name == "group" {
            &["/include-all"]
        } else {
            &[]
        };
        assert_eq!(unread, by_itself, "{name}");
    }
}

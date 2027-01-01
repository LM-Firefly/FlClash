//! The preferences of an app. A domain that is a path has them there.

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::Command;

use serde_json::{json, Map, Value as Json};

use crate::settings::store::Own;

const RELEASED: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>flutter.config</key><string>{"currentProfileId":7}</string>
<key>flutter.version</key><integer>3</integer>
<key>flutter.scale</key><real>1.5</real>
<key>flutter.seen</key><true/>
<key>NSWindow Frame</key><string>0 0 1 1</string>
</dict></plist>"#;

fn values(values: Json) -> Map<String, Json> {
    values.as_object().unwrap().clone()
}

#[test]
fn what_a_released_app_kept_is_read_and_only_that_is_cleared() {
    let home = tempfile::tempdir().unwrap();
    let domain = home.path().join("settings").to_str().unwrap().to_owned();
    fs::write(format!("{domain}.plist"), RELEASED).unwrap();
    let own = Own::Domain(domain.clone());
    let kept = json!({
        "config": r#"{"currentProfileId":7}"#, "version": 3, "scale": 1.5, "seen": true,
    });
    assert_eq!(own.read().unwrap(), values(kept));
    assert_eq!(own.config(), Some(json!({"currentProfileId": 7})));

    let changes = json!({"config": "{}", "version": 4, "scale": null, "seen": null});
    own.write(&values(changes)).unwrap();
    let seen_by_others = |key: &str| {
        let read = Command::new("/usr/bin/defaults")
            .args(["read", &domain, key])
            .output();
        let read = read.unwrap();
        let text = String::from_utf8(read.stdout).unwrap();
        read.status.success().then(|| text.trim().to_owned())
    };
    assert_eq!(seen_by_others("flutter.config").as_deref(), Some("{}"));
    assert_eq!(seen_by_others("flutter.version").as_deref(), Some("4"));
    assert_eq!(seen_by_others("flutter.scale"), None);

    own.clear().unwrap();
    assert_eq!(own.read().unwrap(), Map::new());
    assert_eq!(seen_by_others("flutter.config"), None);
    assert_eq!(seen_by_others("NSWindow Frame").as_deref(), Some("0 0 1 1"));
}

#[test]
fn the_settings_are_found_by_where_the_data_is() {
    let data = Path::new("/Users/me/Library/Application Support/com.follow.clash");
    let own = Own::of(data);
    assert!(
        matches!(&own, Own::Domain(id) if id == "com.follow.clash"),
        "{own:?}"
    );
}

#[test]
fn what_cannot_be_saved_is_told_each_time_with_its_file() {
    let home = tempfile::tempdir().unwrap();
    let allow = |mode| fs::set_permissions(home.path(), fs::Permissions::from_mode(mode)).unwrap();
    let domain = home.path().join("settings").to_str().unwrap().to_owned();
    fs::write(format!("{domain}.plist"), RELEASED).unwrap();
    let own = Own::Domain(domain);
    let kept = own.read().unwrap();
    allow(0o500);
    let told = [
        own.clear(),
        own.clear(),
        own.write(&values(json!({"config": "{}"}))),
    ];
    let held = own.read().unwrap();
    allow(0o700);
    for told in told {
        let told = told.unwrap_err().to_string();
        assert!(told.contains("settings.plist"), "{told}");
    }
    assert_eq!(held.len(), kept.len(), "{held:?}");
    own.clear().unwrap();
    assert_eq!(own.read().unwrap(), Map::new());
}

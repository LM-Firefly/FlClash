//! Settings from before there was a database, which held the profiles, rules
//! and scripts as well. Their names are the ones of the models of then.

use std::collections::HashMap;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};
use std::{fs, io};

use rusqlite::{Connection, OptionalExtension};
use serde_json::{json, Map, Value as Json};

use super::salvage::{Kind::*, Model};
use super::{read, EMPTY, NONE, NULL};
use crate::files::{profile_entries, resolve, script_entry};
use crate::label::trim;
use crate::{rule, Error, Result};

type Object = Map<String, Json>;

const MOVED: [&str; 9] = [
    "accessControl",
    "appSetting",
    "dav",
    "isAccessControl",
    "profiles",
    "proxiesStyle",
    "rules",
    "scriptProps",
    "scripts",
];

pub(super) fn is(config: &Object) -> bool {
    config
        .get("proxiesStyle")
        .is_some_and(|style| !style.is_null())
}

pub(super) fn forget(config: &mut Object) {
    config.retain(|name, _| !MOVED.contains(&name.as_str()));
}

/// Leaves the settings under the names of now in `config`, and answers its
/// rows, whose files it copies to `staging` under their new ids.
pub(crate) fn split(
    conn: &Connection,
    config: &mut Object,
    home: &Path,
    staging: &Path,
) -> Result<Option<Json>> {
    let mut former: Object = MOVED
        .iter()
        .filter_map(|name| config.remove_entry(*name))
        .collect();
    let mut take = |name: &str| former.remove(name).unwrap_or_default();
    let mut access = take("accessControl");
    if let Some(access) = access.as_object_mut() {
        access.insert("enable".into(), take("isAccessControl"));
    }
    if let Some(vpn) = config.get_mut("vpnProps").and_then(Json::as_object_mut) {
        let own = vpn.remove("accessControl").unwrap_or_default();
        let access = if access.is_null() { own } else { access };
        vpn.insert("accessControlProps".into(), access);
    }
    let mut app = take("appSetting");
    if app.is_null() {
        app = json!({});
    }
    config.insert("appSettingProps".into(), app);
    config.insert("davProps".into(), take("dav"));
    config.insert("proxiesStyleProps".into(), take("proxiesStyle"));

    let mut scripts = take("scripts");
    if items(&scripts).is_empty() {
        scripts = take("scriptProps")["scripts"].take();
    }
    let mut rows = Rows {
        ids: Ids::new(),
        conn,
        home,
        staging,
        rules: vec![],
        disabled: vec![],
    };
    let scripts = rows.scripts(items(&scripts))?;
    let global = rows.global_rules(items(&take("rules")));
    let profiles = rows.profiles(items(&take("profiles")), &global)?;
    let current = config.get("currentProfileId").and_then(Json::as_str);
    let current = current.and_then(|id| rows.ids.known(id));
    config.insert("currentProfileId".into(), current.into());
    let Rows {
        rules, disabled, ..
    } = rows;
    if profiles.is_empty() && rules.is_empty() && scripts.is_empty() {
        return Ok(None);
    }
    Ok(Some(json!({
        "profiles": profiles,
        "rules": rules,
        "scripts": scripts,
        "disabled_rules": disabled,
    })))
}

fn items(list: &Json) -> &[Json] {
    list.as_array().map(Vec::as_slice).unwrap_or_default()
}

/// As Dart's `snowflake` makes them.
pub(crate) fn fresh_id() -> i64 {
    const SINCE: i64 = 1_704_067_200_000;
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    let now = now.map_or(SINCE, |now| now.as_millis() as i64);
    (now - SINCE).max(0) << 22 | 1 << 12
}

/// An id as Dart's `snowflake` makes them, for each one that was text.
struct Ids {
    known: HashMap<String, i64>,
    next: i64,
}

impl Ids {
    fn new() -> Self {
        Ids {
            known: HashMap::new(),
            next: fresh_id(),
        }
    }

    fn of(&mut self, id: &str) -> i64 {
        *self.known.entry(id.to_owned()).or_insert_with(|| {
            self.next += 1;
            self.next
        })
    }

    fn known(&self, id: &str) -> Option<i64> {
        self.known.get(id).copied()
    }
}

const PROFILE: &Model = &[
    ("label", Text, "\"\""),
    ("currentGroupName", Text, NULL),
    ("url", Text, "\"\""),
    ("lastUpdateDate", Text, NULL),
    ("autoUpdateDuration", Whole, "0"),
    (
        "subscriptionInfo",
        MaybeModel(&[
            ("upload", Whole, "0"),
            ("download", Whole, "0"),
            ("total", Whole, "0"),
            ("expire", Whole, "0"),
        ]),
        NULL,
    ),
    ("autoUpdate", Flag, "true"),
    ("selectedMap", TextMap, EMPTY),
    ("unfoldSet", Texts, NONE),
];

struct Rows<'a> {
    ids: Ids,
    conn: &'a Connection,
    home: &'a Path,
    staging: &'a Path,
    rules: Vec<Json>,
    disabled: Vec<Json>,
}

impl Rows<'_> {
    fn scripts(&mut self, given: &[Json]) -> Result<Vec<Json>> {
        let mut rows = vec![];
        for script in given {
            let text = |name: &str| script[name].as_str();
            let (Some(id), Some(content), Some(label)) =
                (text("id"), text("content"), text("label"))
            else {
                continue;
            };
            let id = self.ids.of(id);
            self.place(&script_entry(id), |path| fs::write(path, content))?;
            rows.push(json!({
                "id": id,
                "label": label,
                "last_update_time": self.seconds("now", false)?,
                "url": null,
                "order": null,
            }));
        }
        Ok(rows)
    }

    fn place(&self, entry: &str, write: impl FnOnce(&Path) -> io::Result<()>) -> Result<()> {
        let path = resolve(self.staging, entry);
        let made = fs::create_dir_all(path.parent().unwrap_or(self.staging));
        made.and_then(|()| write(&path)).map_err(Error::io(&path))
    }

    fn rule(&mut self, given: &Json, profile: Option<i64>) -> i64 {
        let id = self.ids.of(given["id"].as_str().unwrap_or_default());
        let rule = rule::parse(given["value"].as_str().unwrap_or_default());
        self.rules.push(json!({
            "id": id,
            "profile_id": profile,
            "rule_action": rule.action,
            "content": rule.content,
            "rule_target": rule.target,
            "rule_provider": rule.provider,
            "sub_rule": rule.sub_rule,
            "no_resolve": rule.no_resolve,
            "src": rule.src,
            "custom_exit": false,
        }));
        id
    }

    fn global_rules(&mut self, given: &[Json]) -> Vec<i64> {
        given.iter().map(|rule| self.rule(rule, None)).collect()
    }

    fn profiles(&mut self, given: &[Json], global: &[i64]) -> Result<Vec<Json>> {
        let mut rows = vec![];
        for profile in given {
            let Some(former) = profile["id"].as_str() else {
                continue;
            };
            let id = self.ids.of(former);
            let script = self.overwrite(id, &profile["overwrite"], global);
            if is_a_name(former) {
                let source = self.home.join("profiles").join(format!("{former}.yaml"));
                let [entry, _] = profile_entries(id);
                if source.is_file() {
                    self.place(&entry, |path| fs::copy(&source, path).map(|_| ()))?;
                }
            }
            rows.push(self.profile(id, &read(PROFILE, profile), script)?);
        }
        Ok(rows)
    }

    fn profile(&self, id: i64, profile: &Json, script: Option<i64>) -> Result<Json> {
        let updated = match profile["lastUpdateDate"].as_str() {
            Some(date) => self.seconds(date, !date.ends_with('Z'))?,
            None => None,
        };
        let micros = profile["autoUpdateDuration"].as_i64().unwrap_or_default();
        Ok(json!({
            "id": id,
            "type": if profile["url"] == "" { "file" } else { "url" },
            "label": profile["label"],
            "current_group_name": profile["currentGroupName"],
            "url": profile["url"],
            "age_secret_key": null,
            "last_update_date": updated,
            "auto_update_duration_millis": micros / 1000,
            "subscription_info": profile["subscriptionInfo"],
            "auto_update": profile["autoUpdate"],
            "trust_inbounds": false,
            "selected_map": profile["selectedMap"],
            "unfold_set": profile["unfoldSet"],
            "script_id": script,
            "exit_targets": {},
            "order": null,
            "overrides": null,
        }))
    }

    /// A date without a zone is in the one this device is in.
    fn seconds(&self, date: &str, local: bool) -> Result<Option<i64>> {
        let sql = if local {
            "SELECT unixepoch(?, 'utc')"
        } else {
            "SELECT unixepoch(?)"
        };
        let found = self.conn.query_row(sql, [date], |row| row.get(0));
        Ok(found.optional()?.flatten())
    }

    /// Answers the script a profile runs, and takes in the rules of its own.
    fn overwrite(&mut self, profile: i64, given: &Json, global: &[i64]) -> Option<i64> {
        let runs_script = given["type"] == "script";
        let standard = &given["standardOverwrite"];
        for rule in items(&standard["addedRules"]) {
            self.rule(rule, Some(profile));
        }
        // A script profile used to skip the global rules it now runs with.
        let off: Vec<i64> = if runs_script {
            global.to_vec()
        } else {
            let off = items(&standard["disabledRuleIds"]).iter();
            let off = off.filter_map(|id| self.ids.known(id.as_str()?));
            off.collect()
        };
        let off = off.into_iter();
        let off = off.map(|rule| json!({"profile_id": profile, "rule_id": rule}));
        self.disabled.extend(off);
        let script = given["scriptOverwrite"]["scriptId"].as_str();
        script
            .filter(|_| runs_script)
            .and_then(|id| self.ids.known(id))
    }
}

/// One that climbed out of the directory could name any file.
fn is_a_name(id: &str) -> bool {
    trim(id) == id && crate::files::is_plain_name(id)
}

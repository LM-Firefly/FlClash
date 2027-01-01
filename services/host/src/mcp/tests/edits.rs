use std::path::Path;

use tokio::task::JoinHandle;

use super::*;
use crate::files::{module_entry, resolve, script_entry};
use crate::queries::{self, Empty};
use crate::recipe::{id, rows};
use crate::schema::MITM_MODULES;
use crate::tests::net::Web;

const EDITS: [(&str, bool); 9] = [
    ("add_rule", false),
    ("change_rule", true),
    ("move_rule", false),
    ("delete_rule", true),
    ("add_module", false),
    ("edit_module", true),
    ("switch_module", false),
    ("delete_module", true),
    ("edit_profile", true),
];
const RULE_SET: &str =
    "rule-providers:\n  work: {type: inline, behavior: domain, payload: [a.test]}\n";

fn put(home: &Path, entry: &str, text: &str) {
    let path = resolve(home, entry);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, text).unwrap();
}

fn module(id: i64, name: &str, url: Option<&str>) -> Json {
    json!({
        "id": id, "name": name, "url": url, "enabled": 0, "scripts": 0, "asks_consent": 0,
        "last_update_time": 1, "arguments": {}, "resources": {},
    })
}

/// What the Core makes of a module with one argument, and with a script if it `asks`.
fn read_as(asks: bool, issues: Json) -> Json {
    let argument = json!({
        "name": "Token", "kind": {"type": "text"}, "number": false, "default": "none", "line": 1,
    });
    json!({
        "format": "surge", "meta": {"name": "Its own"}, "arguments": [argument], "resources": [],
        "declaredScripts": if asks { vec![1] } else { vec![] }, "asksConsent": false,
        "issues": issues, "views": {}, "rules": [], "ruleSets": [],
        "network": {"routeAddress": ["10.0.0.0/8"]}, "ignored": [],
    })
}

impl Bench {
    async fn editing() -> Self {
        let mut bench = bench().await;
        bench.allow(true).await;
        bench
    }

    fn home(&self) -> &Path {
        self.phone.home.path()
    }

    fn stored(&self, id: i64) -> String {
        fs::read_to_string(self.home().join(format!("profiles/{id}.yaml"))).unwrap()
    }

    /// The rules there are, each as written, and their version.
    async fn rules(&self, of: &Json) -> (Vec<String>, Json) {
        let mut listed = self.told("list_added_rules", of.clone()).await;
        let rules = listed["rules"].as_array().unwrap().iter();
        let rules = rules.map(|rule| rule["rule"].as_str().unwrap().to_owned());
        (rules.collect(), listed["version"].take())
    }

    /// Makes the change with the version of what is there.
    async fn rule(&self, tool: &str, of: &Json, more: Json) -> Result<Json, String> {
        let mut given = of.clone();
        given["version"] = self.rules(of).await.1;
        for (name, value) in more.as_object().unwrap() {
            given[name] = value.clone();
        }
        let texts = self.call(tool, given).await?;
        Ok(serde_json::from_str(&texts[0]).unwrap())
    }

    async fn modules(&self) -> Vec<Json> {
        let state = &self.phone.engine().sources.state;
        let read =
            state.run(|state| Ok(queries::all(&MITM_MODULES)(&state.database.conn, Empty {})?));
        rows(read.await.unwrap())
    }

    async fn module_version(&self, name: &str) -> Json {
        self.told("read_module", json!({"name": name})).await["version"].take()
    }
}

#[tokio::test]
async fn until_editing_is_allowed_no_tool_changes_anything() {
    let mut bench = Bench::editing().await;
    let home = json!({"scope": "profile"});
    let (_, version) = bench.rules(&home).await;
    bench.allow(false).await;
    let listed = bench.ask(MODERN, "tools/list", json!({})).await.unwrap();
    let listed = listed.body["result"]["tools"].as_array().unwrap().clone();
    for (name, takes_away) in EDITS {
        let tool = listed.iter().find(|tool| tool["name"] == name).unwrap();
        let hints = &tool["annotations"];
        assert_eq!(hints["readOnlyHint"], false, "{name}");
        assert_eq!(hints["destructiveHint"], takes_away, "{name}");
        let why = bench.call(name, json!({})).await.unwrap_err();
        assert!(why.starts_with("Editing is off"), "{name}: {why}");
    }
    let given = json!({"scope": "profile", "rule": "DOMAIN,a.test,DIRECT", "version": version});
    let why = bench.call("add_rule", given).await.unwrap_err();
    assert!(why.starts_with("Editing is off"), "{why}");
    let listed = bench.told("list_added_rules", home).await;
    assert_eq!(
        (&listed["count"], &listed["version"]),
        (&json!(0), &Json::Null)
    );
}

#[tokio::test]
async fn a_module_keeps_what_the_user_gave_it_until_editing_is_allowed() {
    const TEXT: &str = "#!arguments=Token:none\n[Script]\nA = type=http-request,\
         pattern=^https://a.test,script-path=https://{{{Token}}}.test/a.js\n";
    let mut row = module(5, "s3cr3t-key", Some("https://a.test/s3cr3t-key.sgmodule"));
    row["arguments"] = json!({"Token": "s3cr3t"});
    let home = tempfile::tempdir().unwrap();
    put(home.path(), &module_entry(5), TEXT);
    let mut bench = bench_at(home, json!({"mitm_modules": [row]})).await;
    let file = |url: &str, state: &str| {
        json!({
            "url": url, "kind": "script", "lines": [3], "state": state,
            "error": {"reason": "network", "detail": format!("no {url}")},
        })
    };
    let files = [
        file("https://a.test/", "ok"),
        file("https://s3cr3t.test/a.js", "failed"),
    ];
    let status = json!({
        "name": "5", "enabled": false, "inForce": false, "resources": files,
        "refusedRules": ["DOMAIN,s3cr3t.test,x"],
    });
    let core = bench.phone.core.clone();
    core.always("mitm.moduleStatus", json!({"modules": [status]}));

    let listed = bench.call("list_modules", json!({})).await.unwrap();
    let read = bench
        .call("read_module", json!({"name": "5"}))
        .await
        .unwrap();
    assert_eq!(read[1], TEXT);
    assert!(!listed.concat().contains("s3cr3t"), "{listed:?}");
    assert!(!read.concat().contains("s3cr3t"), "{read:?}");
    let told: Json = serde_json::from_str(&read[0]).unwrap();
    assert_eq!(
        (&told["name"], &told["version"]),
        (&Json::Null, &Json::Null)
    );
    assert_eq!(told["not_taken_count"], 1, "{told}");
    let missing = json!([{"number": 2, "state": "failed", "error": "network"}]);
    assert_eq!(told["files_not_there"], missing);
    let part = bench.call("read_module", json!({"name": "-key"})).await;
    assert!(
        part.unwrap_err().contains("-key"),
        "its name can be guessed"
    );

    bench.allow(true).await;
    let told = bench.told("read_module", json!({"name": "-key"})).await;
    assert_eq!(told["name"], "s3cr3t-key");
    assert_eq!(told["arguments"][0]["value"], "s3cr3t");
    assert_eq!(
        told["files_not_there"][0]["url"],
        "https://s3cr3t.test/a.js"
    );
    assert!(told["version"].is_string());
}

#[tokio::test]
async fn rules_are_edited_where_they_are_and_outlive_an_update() {
    let web = Web::serving(|_| {
        let text = format!("{SIMPLE}# new\n");
        format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{text}",
            text.len()
        )
    });
    let web = web.await;
    let url = format!("http://127.0.0.1:{}/sub", web.port);
    let home = tempfile::tempdir().unwrap();
    let mut bench = bench_at(home, json!({})).await;
    bench.allow(true).await;
    let row = json!({"id": 2, "set": {"url": url}});
    bench.phone.app.result("profiles.update", row).await;
    let of = json!({"scope": "profile", "profile": "Work"});
    for (tool, more, left) in [
        (
            "add_rule",
            json!({"rule": "DOMAIN,one.test,a"}),
            vec!["one.test,a"],
        ),
        (
            "add_rule",
            json!({"rule": "DOMAIN,two.test,DIRECT", "position": 2}),
            vec!["one.test,a", "two.test,DIRECT"],
        ),
        (
            "move_rule",
            json!({"position": 2, "to": 1}),
            vec!["two.test,DIRECT", "one.test,a"],
        ),
        (
            "change_rule",
            json!({"position": 1, "rule": "DOMAIN,two.test,REJECT"}),
            vec!["two.test,REJECT", "one.test,a"],
        ),
        ("delete_rule", json!({"position": 1}), vec!["one.test,a"]),
    ] {
        let answer = bench.rule(tool, &of, more).await.expect(tool);
        let (rules, version) = bench.rules(&of).await;
        let left: Vec<_> = left.iter().map(|rule| format!("DOMAIN,{rule}")).collect();
        assert_eq!(rules, left, "{tool}");
        assert_eq!(
            (&answer["profile"], &answer["version"]),
            (&json!("Work"), &version)
        );
        assert_eq!(answer["in_effect"], false, "{answer}");
        assert_eq!(answer["used"], false, "{answer}");
    }
    let updated = bench.told("update_profiles", json!({"name": "Work"})).await;
    assert_eq!(updated["failed"], json!([]), "{updated}");
    assert!(bench.stored(2).ends_with("# new\n"));
    assert_eq!(bench.rules(&of).await.0, ["DOMAIN,one.test,a"]);
}

#[tokio::test]
async fn a_rule_that_cannot_be_saved_leaves_the_rules_as_they_were() {
    let bench = Bench::editing().await;
    let of = json!({"scope": "profile"});
    let kept = json!({"rule": "DOMAIN,one.test,DIRECT"});
    bench.rule("add_rule", &of, kept).await.unwrap();
    let before = bench.rules(&of).await;
    for (tool, more, why) in [
        (
            "add_rule",
            json!({"rule": "DOMAIN,a.test,nowhere"}),
            "nowhere",
        ),
        ("add_rule", json!({"rule": "RULE-SET,work,DIRECT"}), "work"),
        ("add_rule", json!({"rule": "a.test"}), "a.test"),
        (
            "change_rule",
            json!({"position": 1, "rule": "DOMAIN,a.test,nowhere"}),
            "nowhere",
        ),
        (
            "change_rule",
            json!({"rule": "MATCH,DIRECT"}),
            "position is missing",
        ),
        ("move_rule", json!({"to": 1}), "position is missing"),
        ("delete_rule", json!({}), "position is missing"),
        (
            "delete_rule",
            json!({"position": 0}),
            "position has to be a number from 1 on",
        ),
        (
            "move_rule",
            json!({"position": 1, "to": 0}),
            "to has to be a number from 1 on",
        ),
        (
            "delete_rule",
            json!({"position": 2}),
            "There is no position 2",
        ),
        (
            "add_rule",
            json!({"rule": "MATCH,DIRECT", "position": 3}),
            "There is no position 3",
        ),
    ] {
        let refused = bench.rule(tool, &of, more.clone()).await.unwrap_err();
        assert!(refused.contains(why), "{tool} {more}: {refused}");
        assert_eq!(bench.rules(&of).await, before, "{tool} {more}");
    }
}

#[tokio::test]
async fn a_change_is_made_only_to_what_was_read() {
    let mut bench = Bench::editing().await;
    let of = |name: &str| json!({"scope": "profile", "profile": name});
    let of_current = json!({"scope": "profile"});
    let rule = |version: &Json| json!({"rule": "DOMAIN,a.test,DIRECT", "version": version});
    let (_, version) = bench.rules(&of_current).await;
    let text = bench.told("read_profile", json!({})).await["version"].take();
    bench.set("/currentProfileId", 2).await;
    let stale = "changed since that version was read";
    // Both have no rules and the same text.
    let refused = bench.rule("add_rule", &of_current, rule(&version)).await;
    assert!(refused.unwrap_err().contains(stale));
    let given = json!({"content": "rules: []\n", "version": text});
    let refused = bench.call("edit_profile", given).await.unwrap_err();
    assert!(refused.contains(stale), "{refused}");
    assert_eq!(bench.stored(2), SIMPLE);

    bench
        .rule("add_rule", &of("Home"), rule(&version))
        .await
        .unwrap();
    let refused = bench.rule("add_rule", &of("Home"), rule(&version)).await;
    assert!(refused.unwrap_err().contains(stale));
    let given = json!({"scope": "global", "rule": "MATCH,DIRECT"});
    let refused = bench.call("add_rule", given).await.unwrap_err();
    assert_eq!(refused, "version is missing");
    assert_eq!(bench.rules(&of("Home")).await.0.len(), 1);
    assert_eq!(bench.rules(&of("Work")).await.0.len(), 0);
}

#[tokio::test]
async fn a_rule_the_current_profile_skips_is_not_told_as_in_effect() {
    let mut bench = Bench::editing().await;
    bench.phone.runs().await;
    let of = json!({"scope": "global"});
    let with_set = format!("{SIMPLE}{RULE_SET}");
    put(bench.home(), "profiles/2.yaml", &with_set);
    let switch = |enabled: bool| json!({"position": 1, "enabled": enabled, "profile": "Home"});
    let rule = |rule: &str| json!({"scope": "global", "rule": rule, "position": 1});
    let steps = [
        ("add_rule", rule("RULE-SET,work,DIRECT"), false),
        ("change_rule", rule("RULE-SET,work,REJECT"), false),
        ("add_rule", rule("RULE-SET,work,REJECT"), false),
        (
            "move_rule",
            json!({"scope": "global", "position": 1, "to": 2}),
            false,
        ),
        // The other one of the same text is skipped still.
        ("switch_rule", switch(false), true),
        ("switch_rule", switch(true), false),
    ];
    let (mut told, mut expected) = (vec![], vec![]);
    for (tool, mut given, in_effect) in steps {
        given["version"] = bench.rules(&of).await.1;
        let texts = bench.call(tool, given).await.expect(tool);
        let answer: Json = serde_json::from_str(&texts[0]).unwrap();
        assert_eq!(answer["saved"], true, "{tool}: {answer}");
        let why = answer["why_not"].as_str().unwrap_or_default();
        let is_told_why = why.contains("no rule set \"work\"");
        told.push((tool, answer["in_effect"] == true, is_told_why));
        expected.push((tool, in_effect, !in_effect));
    }
    assert_eq!(told, expected);
    put(bench.home(), "profiles/1.yaml", &with_set);
    let more = json!({"rule": "RULE-SET,work,DIRECT", "position": 1});
    let answer = bench.rule("change_rule", &of, more).await.unwrap();
    assert_eq!(answer["in_effect"], true, "{answer}");
}

#[tokio::test]
async fn a_global_rule_is_tried_in_every_profile_that_takes_it() {
    let mut bench = Bench::editing().await;
    let of = json!({"scope": "global"});
    let set = json!({"rule": "RULE-SET,work,DIRECT"});
    put(
        bench.home(),
        "profiles/1.yaml",
        &format!("{SIMPLE}{RULE_SET}"),
    );
    let gone = json!({"rule": "RULE-SET,gone,DIRECT"});
    let refused = bench.rule("add_rule", &of, gone).await.unwrap_err();
    assert!(refused.contains("no rule set called \"gone\""), "{refused}");
    assert!(bench.rules(&of).await.0.is_empty());

    // A rule set or a target only one of them has is no fault, and neither is a profile broken
    // before.
    bench.rule("add_rule", &of, set.clone()).await.unwrap();
    let first = json!({"position": 1});
    bench.rule("delete_rule", &of, first).await.unwrap();
    put(
        bench.home(),
        "profiles/2.yaml",
        &SIMPLE.replace("name: a", "name: b"),
    );
    let target = json!({"rule": "DOMAIN,one.test,b"});
    bench.rule("add_rule", &of, target).await.unwrap();
    let nowhere = json!({"rule": "DOMAIN,one.test,nowhere"});
    assert!(bench.rule("add_rule", &of, nowhere.clone()).await.is_err());
    bench.spoil(2);
    bench.rule("add_rule", &of, set).await.unwrap();
    let before = bench.rules(&of).await;
    assert_eq!(before.0, ["RULE-SET,work,DIRECT", "DOMAIN,one.test,b"]);

    bench.spoil(1);
    for (tool, more) in [
        ("add_rule", nowhere),
        (
            "change_rule",
            json!({"rule": "DOMAIN,two.test,nowhere", "position": 1}),
        ),
    ] {
        let refused = bench.rule(tool, &of, more).await.unwrap_err();
        assert!(refused.contains("No profile that loads"), "{refused}");
        assert_eq!(bench.rules(&of).await, before);
    }
    bench
        .rule("delete_rule", &of, json!({"position": 1}))
        .await
        .unwrap();

    put(bench.home(), "profiles/1.yaml", SIMPLE);
    put(bench.home(), "profiles/2.yaml", SIMPLE);
    let state = &bench.phone.engine().sources.state;
    let read = state.run(|state| {
        let of = queries::Rules { profile: None };
        Ok(queries::rules(&state.database.conn, of)?)
    });
    let rule = id(&rows(read.await.unwrap())[0]);
    let disable = json!({"profile": 1, "rule": rule, "disabled": true});
    bench.phone.app.result("rules.disable", disable).await;
    let more = json!({"rule": "DOMAIN,two.test,a", "position": 1});
    let answer = bench.rule("change_rule", &of, more).await.unwrap();
    assert_eq!(answer["in_effect"], false, "{answer}");
    assert_eq!(answer["used"], true, "{answer}");
    assert!(answer["why_not"]
        .as_str()
        .unwrap()
        .contains("turned off for the current profile"));
}

#[tokio::test]
async fn the_text_of_a_profile_is_edited_only_if_it_still_loads() {
    let home = tempfile::tempdir().unwrap();
    let mut own = profile("");
    own["id"] = 3.into();
    own["type"] = "custom".into();
    own["label"] = "Rows".into();
    let mut bench = bench_at(home, json!({"profiles": [own]})).await;
    bench.allow(true).await;
    let edit = async |bench: &Bench, name: &str, more: Json| {
        let read = bench.call("read_profile", json!({"name": name})).await;
        let head = read.map(|texts| serde_json::from_str::<Json>(&texts[0]).unwrap());
        let mut given = json!({"name": name, "version": head.unwrap_or_default()["version"]});
        if given["version"].is_null() {
            given["version"] = "none".into();
        }
        for (name, value) in more.as_object().unwrap() {
            given[name] = value.clone();
        }
        bench.call("edit_profile", given).await
    };
    for (name, more, why) in [
        ("Work", json!({"content": "proxies: ["}), ""),
        (
            "Work",
            json!({"content": "rules: ['MATCH,nowhere']\n"}),
            "nowhere",
        ),
        ("Work", json!({"old_text": "a", "content": "b"}), "2 times"),
        (
            "Work",
            json!({"old_text": "none", "content": "b"}),
            "not in the profile",
        ),
        ("Rows", json!({"content": "rules: []\n"}), "custom profile"),
    ] {
        let refused = edit(&bench, name, more.clone()).await.unwrap_err();
        assert!(refused.contains(why), "{more}: {refused}");
        assert_eq!(bench.stored(2), SIMPLE, "{more}");
    }
    let more = json!({"old_text": "port: 1080", "content": "port: 1081"});
    let answer = edit(&bench, "Work", more).await.unwrap().concat();
    assert!(answer.contains("update by hand"), "{answer}");
    let expected = SIMPLE.replace("1080", "1081");
    assert_eq!(bench.stored(2), expected);
    edit(&bench, "Work", json!({"content": SIMPLE}))
        .await
        .unwrap();
    assert_eq!(bench.stored(2), SIMPLE);
}

#[tokio::test]
async fn a_trial_keeps_no_output_of_a_script() {
    let home = tempfile::tempdir().unwrap();
    put(
        home.path(),
        &script_entry(9),
        "const main = (config) => config;",
    );
    let mut own = profile("");
    own["id"] = 3.into();
    own["label"] = "Scripted".into();
    own["script_id"] = 9.into();
    put(home.path(), "profiles/3.yaml", SIMPLE);
    let script = json!({"id": 9, "label": "One", "last_update_time": 1});
    let mut bench = bench_at(home, json!({"scripts": [script], "profiles": [own]})).await;
    bench.allow(true).await;
    let kept = |bench: &Bench| {
        let kept = fs::read_dir(bench.home().join("cache/compose"));
        kept.map_or(0, Iterator::count)
    };
    let before = kept(&bench);
    for port in [1081, 1082] {
        let version = bench
            .told("read_profile", json!({"name": "Scripted"}))
            .await["version"]
            .take();
        let content = SIMPLE.replace("1080", &port.to_string());
        let given = json!({"name": "Scripted", "content": content, "version": version});
        bench.call("edit_profile", given).await.unwrap();
    }
    assert_eq!(kept(&bench), before);
}

#[tokio::test]
async fn modules_are_edited_as_far_as_their_text_is_the_users() {
    let home = tempfile::tempdir().unwrap();
    put(home.path(), &module_entry(5), "#!name=Linked\n[General]\n");
    let linked = module(5, "Linked", Some("https://a.test/m.sgmodule"));
    let mut bench = bench_at(home, json!({"mitm_modules": [linked]})).await;
    bench.allow(true).await;
    let core = bench.phone.core.clone();
    core.always("mitm.readModule", read_as(true, json!({})));

    let given = json!({"text": "#!name=Its own\n[Script]\n", "enabled": true});
    let answer = bench.told("add_module", given).await;
    assert_eq!(answer["in_effect"], false, "decryption is off: {answer}");
    let stored = bench.modules().await;
    let own = stored.iter().find(|row| row["name"] == "Its own").unwrap();
    assert_eq!((&own["enabled"], &own["accepted"]), (&json!(1), &json!(1)));

    let version = bench.module_version("Linked").await;
    let given = json!({"name": "Linked", "text": "[General]\n", "version": version});
    let refused = bench.call("edit_module", given).await.unwrap_err();
    assert!(refused.contains("comes from a link"), "{refused}");
    for (arguments, why) in [
        (json!({"Token": "mine"}), None),
        (json!({"Other": "mine"}), Some("no argument Other")),
    ] {
        let version = bench.module_version("Linked").await;
        let given = json!({"name": "Linked", "arguments": arguments, "version": version});
        let answer = bench.call("edit_module", given).await;
        assert_eq!(answer.is_ok(), why.is_none(), "{answer:?}");
        assert!(why.is_none_or(|why| answer.unwrap_err().contains(why)));
    }
    let linked = bench.modules().await.into_iter().find(|row| row["id"] == 5);
    assert_eq!(linked.unwrap()["arguments"], json!({"Token": "mine"}));

    let issue = json!({"index": 2, "kind": "invalid", "message": "unreadable"});
    core.always(
        "mitm.readModule",
        read_as(false, json!({"rewrite": [issue]})),
    );
    let given = json!({"text": "#!name=Bad\nbad\n", "enabled": true});
    let refused = bench.call("add_module", given).await.unwrap_err();
    assert!(refused.contains("line 2: unreadable"), "{refused}");
    let version = bench.module_version("Its own").await;
    let given = json!({"name": "Its own", "version": version});
    bench.call("delete_module", given).await.unwrap();
    let left = bench.modules().await;
    assert_eq!(left.iter().map(id).collect::<Vec<_>>(), [5]);
}

/// Asks for a change whose module the Core takes long to read.
async fn asked_slowly(bench: &Bench, tool: &str, given: Json) -> JoinHandle<Option<Reply>> {
    let core = &bench.phone.core;
    let before = core.count("mitm.readModule");
    core.next("mitm.readModule", Answer::Withheld);
    let body = message("tools/call", &json!({"name": tool, "arguments": given}));
    let head = head(FORMER, &bench.token, &[]);
    let port = bench.port;
    let asked = tokio::spawn(async move { send(port, &head, &body).await });
    until(|| core.count("mitm.readModule") > before).await;
    asked
}

#[tokio::test]
async fn what_changes_while_the_core_checks_is_not_written_over() {
    let home = tempfile::tempdir().unwrap();
    put(home.path(), &module_entry(5), "#!name=Mine\n[General]\n");
    let mut bench = bench_at(home, json!({"mitm_modules": [module(5, "Mine", None)]})).await;
    bench.allow(true).await;
    let core = bench.phone.core.clone();
    for (is_allowed, why) in [
        (true, "changed since that version"),
        (false, "Editing is off"),
    ] {
        let version = bench.module_version("Mine").await;
        let given = json!({"name": "Mine", "enabled": true, "version": version});
        let asked = asked_slowly(&bench, "switch_module", given).await;
        if is_allowed {
            let row = json!({"id": 5, "set": {"arguments": {"Token": "mine"}}});
            bench.phone.app.result("modules.update", row).await;
        }
        bench.allow(is_allowed).await;
        core.release("mitm.readModule", Answer::Result(read_as(false, json!({}))));
        let result = asked.await.unwrap().unwrap().body["result"].take();
        let told = result["content"][0]["text"].as_str().unwrap();
        assert!(told.contains(why), "{told}");
        assert_eq!(bench.modules().await[0]["enabled"], 0);
    }
}

#[tokio::test]
async fn a_client_that_leaves_ends_what_it_asked_for() {
    let bench = Bench::editing().await;
    let given = json!({"text": "#!name=Its own\n[Script]\n", "enabled": true});
    asked_slowly(&bench, "add_module", given).await.abort();
    until(|| bench.phone.core.count("$/cancel") > 0).await;
    assert!(bench.modules().await.is_empty());
}

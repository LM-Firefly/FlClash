use serde_json::json;

use super::*;

const WANTED: Wanted = Wanted {
    mode: "rule",
    sort: "none",
    test_url: "usual",
};

fn groups(members: &[&str]) -> Groups {
    let nodes = members
        .iter()
        .map(|name| json!({"name": name, "type": "ss"}));
    let nodes = nodes.collect::<Vec<_>>();
    let group = |name: &str, now: &str, url: &str, all: Json| {
        json!({
            "name": name, "type": "Selector", "now": now, "all": all, "testUrl": url,
            "hidden": name == "Hidden", "icon": "", "emptyFallback": "",
        })
    };
    let listed = json!({
        "order": ["Proxy", "Auto", "Hidden"],
        "groups": [
            group("Proxy", "Auto", "", json!([&["Auto"], members].concat())),
            group("Auto", members[0], "own", json!(members)),
            group("Hidden", members[0], "", json!(members)),
        ],
        "nodes": nodes,
    });
    let groups = Groups::default();
    lock(&groups.held).list(serde_json::from_value(listed).unwrap());
    groups
}

impl Groups {
    fn measured(&self, url: &str, name: &str, delay: i32) {
        let delays = &mut lock(&self.held).delays;
        delays
            .entry(url.into())
            .or_default()
            .insert(name.into(), delay);
    }

    fn names(&self, wanted: Wanted) -> Vec<String> {
        let auto = self.shown(wanted).remove(1);
        auto.members.into_iter().map(|(name, _)| name).collect()
    }
}

#[test]
fn a_group_in_another_shows_the_delay_of_the_node_it_leads_to() {
    let groups = groups(&["One", "Two"]);
    groups.measured("own", "One", 42);
    groups.measured("usual", "One", 99);
    let shown = groups.shown(WANTED);
    let names: Vec<_> = shown.iter().map(|group| group.name.as_str()).collect();
    assert_eq!(names, ["Proxy", "Auto"]);
    let members = |name: &str, delay| (name.to_owned(), delay);
    assert_eq!(
        shown[0].members,
        [
            members("Auto", Some(42)),
            members("One", Some(99)),
            members("Two", None)
        ]
    );
    assert_eq!((shown[0].delay, shown[1].delay), (Some(42), Some(42)));
}

#[test]
fn the_members_are_in_the_order_the_app_has_them_in() {
    // By UTF-8 the last two would change places.
    let groups = groups(&["b", "\u{fb00}", "😀", "a"]);
    let by = |sort| Wanted { sort, ..WANTED };
    assert_eq!(groups.names(WANTED), ["b", "\u{fb00}", "😀", "a"]);
    assert_eq!(groups.names(by("name")), ["a", "b", "😀", "\u{fb00}"]);
    for (name, delay) in [("b", -1), ("a", 80), ("😀", 20)] {
        groups.measured("own", name, delay);
    }
    assert_eq!(groups.names(by("delay")), ["😀", "a", "\u{fb00}", "b"]);
    groups.measured("own", "a", 10);
    assert_eq!(groups.names(by("delay"))[0], "😀", "the menu may be open");
    groups.sort_again();
    assert_eq!(groups.names(by("delay"))[0], "a");
}

#[test]
fn a_long_group_is_cut_and_keeps_what_is_selected() {
    let names: Vec<_> = (0..=LIMIT).map(|number| number.to_string()).collect();
    let groups = groups(&names.iter().map(String::as_str).collect::<Vec<_>>());
    groups.picked(json!({"Auto": "100"}));
    let auto = groups.shown(WANTED).remove(1);
    assert_eq!((auto.is_cut, auto.size), (true, 101));
    assert_eq!(auto.members.len(), LIMIT + 1);
    assert_eq!([&auto.members[0].0, &auto.members[1].0], ["100", "0"]);
}

#[test]
fn the_groups_stay_while_the_core_runs_no_config() {
    let groups = groups(&["One"]);
    let change = |change: Json| {
        let change = serde_json::from_value(change).unwrap();
        lock(&groups.held).change(vec![change]);
        groups.shown(WANTED).len()
    };
    let none = json!({"order": [], "removed": ["Proxy", "Auto", "Hidden", "One"]});
    assert_eq!(change(none), 2);
    let other = json!({
        "name": "Other", "type": "Selector", "testUrl": "", "hidden": false,
        "icon": "", "emptyFallback": "",
    });
    assert_eq!(change(json!({"order": ["Other"], "groups": [other]})), 1);
}

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;
use std::sync::Mutex;

use age::encrypt_and_armor;
use age::secrecy::ExposeSecret;
use age::x25519::Identity;
use concord_common::sync::lock;
use concord_config::read_document;
use concord_config::share_link::decode_subscription_bytes;
use concord_config::subscription::info_file;
use concord_proto::types::{ProviderKind, ProviderNameParams};
use serde_json::{json, Value as Json};

use super::{
    config, config_of, fake_ip, is_config, ranges, Answer, Files, Final, Lacking, Last, Listed,
};
use crate::files::{profile_entries, resolve, script_entry, FINAL_CONFIG};
use crate::recipe::Setup;
use crate::settings::Settings;
use crate::state::State;
use crate::tests::fetch::{profile, App};

const SOURCE: &str = "rules: ['DOMAIN,old.example,DIRECT']\n";
const SCRIPT: &str = "function main(config) { return config; }";

struct Bench {
    app: App,
    setup: Setup,
    last: Mutex<Last>,
}

/// Its profile has a script.
async fn bench() -> Bench {
    bench_with(json!({})).await
}

async fn bench_with(settings: Json) -> Bench {
    bench_of(settings, json!([])).await
}

async fn bench_of(settings: Json, rules: Json) -> Bench {
    let mut row = profile("https://a.example/");
    row["extend_type"] = "script".into();
    row["script_id"] = 1.into();
    let app = App::new(&json!({
        "profiles": [row],
        "scripts": [{"id": 1, "label": "script", "last_update_time": 1}],
        "rules": rules,
    }));
    let settings = Settings::read(&settings);
    let read = |state: &mut State| Ok(Setup::read(&state.database.conn, settings, Some(1))?);
    let bench = Bench {
        setup: app.state.run(read).await.unwrap(),
        app,
        last: Mutex::default(),
    };
    for (file, text) in [(bench.source(), SOURCE), (bench.script(), SCRIPT)] {
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, text).unwrap();
    }
    bench
}

impl Bench {
    fn source(&self) -> PathBuf {
        let [source, _] = profile_entries(1);
        resolve(self.app.home.path(), &source)
    }

    fn script(&self) -> PathBuf {
        resolve(self.app.home.path(), &script_entry(1))
    }

    fn file(&self) -> PathBuf {
        resolve(self.app.home.path(), FINAL_CONFIG)
    }

    fn make(&self) -> Answer<Final> {
        let host = &self.app.host;
        let source = self.setup.source(host, None).unwrap();
        config(
            host,
            &self.setup.recipe(host, false, source),
            &self.last,
            |_, made| Ok(made),
        )
        .1
    }

    fn list(&self) -> Listed {
        let host = &self.app.host;
        let source = self.setup.source(host, None).unwrap();
        let recipe = self.setup.recipe(host, false, source);
        let read = |files: &Files, made: Final| Ok((files.text()?, made.sha256));
        let (text, sha256) = config(host, &recipe, &self.last, read).1.unwrap();
        let (files, picks) = (Files::of(host), BTreeMap::new());
        files.listed(&text, sha256, Some(1), &picks, "").unwrap()
    }

    fn text(&self) -> String {
        fs::read_to_string(self.file()).unwrap()
    }

    /// The script's output is written first, once the source and the script are read.
    fn before_a_write(&self, does: impl FnOnce() + Send + 'static) {
        *lock(&self.app.host.writes.before) = Some(Box::new(does));
    }
}

#[tokio::test]
async fn a_file_that_changes_while_it_is_read_is_read_again() {
    type File = fn(&Bench) -> PathBuf;
    let newer = "rules: ['DOMAIN,newer.example,DIRECT']\n";
    let script = "function main() { return {rules: ['DOMAIN,newer.example,DIRECT']}; }";
    for (file, newer) in [(Bench::source as File, newer), (Bench::script, script)] {
        let bench = bench().await;
        let changed = file(&bench);
        bench.before_a_write(move || fs::write(changed, newer).unwrap());
        bench.make().unwrap();
        assert!(bench.text().contains("old.example"), "{}", bench.text());
        bench.make().unwrap();
        assert!(bench.text().contains("newer.example"), "{}", bench.text());
    }
}

#[tokio::test]
async fn the_fake_addresses_are_those_of_the_newer_file() {
    let bench = bench().await;
    let dns = |range: &str| {
        let dns = json!({
            "enable": true, "enhanced-mode": "fake-ip", "fake-ip-range": range,
            "nameserver": ["192.0.2.1"],
        });
        format!("dns: {dns}\n")
    };
    fs::write(bench.source(), dns("198.18.0.1/16")).unwrap();
    let (source, newer) = (bench.source(), dns("10.0.0.1/9"));
    bench.before_a_write(move || fs::write(source, newer).unwrap());
    bench.make().unwrap();
    let host = &bench.app.host;
    let source = bench.setup.source(host, None).unwrap();
    let recipe = bench.setup.recipe(host, false, source);
    assert_eq!(fake_ip(host, &recipe, &bench.last).1, ["10.0.0.1/9"]);
}

#[test]
fn a_switch_the_core_takes_for_on_or_off_gives_its_ranges_or_none() {
    let given = |enable: Json, ipv6: Json| {
        let dns = json!({
            "enable": enable, "enhanced-mode": "fake-ip", "ipv6": ipv6,
            "fake-ip-range": "198.18.0.1/16", "fake-ip-range6": "fc00::/18",
        });
        ranges(&read_document(json!({ "dns": dns }).to_string().as_bytes()).unwrap()).len()
    };
    assert_eq!(given(json!("yes"), json!(1)), 2);
    assert_eq!(given(json!("on"), json!("off")), 1);
    assert_eq!(given(json!("false"), json!(true)), 0);
}

#[tokio::test]
async fn a_config_is_made_again_only_for_other_files_or_when_its_own_is_another() {
    let bench = bench().await;
    let output = bench.app.home.path().join("cache/compose");
    let is_made = |bench: &Bench| {
        let _ = fs::remove_dir_all(&output);
        bench.make().unwrap();
        output.exists()
    };
    assert!(is_made(&bench));
    let text = bench.text();
    assert!(!is_made(&bench));
    fs::write(bench.file(), "rules: []\n").unwrap();
    assert!(is_made(&bench));
    assert_eq!(bench.text(), text);
    fs::remove_file(bench.file()).unwrap();
    assert!(is_made(&bench));
    assert_eq!(bench.text(), text);
    fs::write(bench.source(), "rules: []\nproxies: []\n").unwrap();
    assert!(is_made(&bench));
    assert_ne!(bench.text(), text);
}

#[tokio::test]
async fn a_config_made_while_the_data_is_erased_is_written_nowhere() {
    let bench = bench().await;
    let writes = bench.app.host.writes.clone();
    bench.before_a_write(move || writes.end());
    assert!(bench.make().is_err());
    assert!(!bench.file().exists());
    assert!(!bench.app.home.path().join("cache/compose").exists());
}

#[tokio::test]
async fn a_subscription_with_a_recipe_is_taken_without_it() {
    let bench = bench().await;
    let recipe = format!("compose: {{source: {{path: other.yaml}}}}\n{SOURCE}");
    is_config(recipe.as_bytes()).unwrap();
    fs::write(bench.source(), recipe).unwrap();
    bench.make().unwrap();
    let text = bench.text();
    assert!(
        text.contains("old.example") && !text.contains("compose"),
        "{text}"
    );
}

#[cfg(unix)]
#[tokio::test]
async fn a_link_out_of_the_apps_directory_is_not_followed() {
    let (bench, other) = (bench().await, tempfile::NamedTempFile::new().unwrap());
    fs::write(other.path(), SOURCE).unwrap();
    fs::remove_file(bench.source()).unwrap();
    std::os::unix::fs::symlink(other.path(), bench.source()).unwrap();
    let refused = bench.make().err().unwrap();
    assert!(
        refused
            .message
            .contains("not a file of the app's directory"),
        "{refused}"
    );
}

#[tokio::test]
async fn a_developer_build_takes_nothing_of_the_device() {
    for developer_build in [false, true] {
        let settings = json!({"patchClashConfig": {"tun": {"enable": true}}});
        let mut bench = bench_with(settings).await;
        bench.app.host.developer_build = developer_build;
        let source = "listeners: [{name: L, type: socks, port: 7}]\n\
                      ntp: {enable: true, write-to-system: true}\n";
        fs::write(bench.source(), source).unwrap();
        let host = &bench.app.host;
        let source = bench.setup.source(host, None).unwrap();
        config(
            host,
            &bench.setup.recipe(host, true, source),
            &bench.last,
            |_, made| Ok(made),
        )
        .1
        .unwrap();
        let made = read_document(bench.text().as_bytes()).unwrap().root;
        assert_eq!(made["tun"]["enable"], !developer_build);
        assert_eq!(made["ntp"]["write-to-system"], false);
        assert_eq!(made["listeners"], json!([]));
    }
}

#[tokio::test]
async fn an_added_rule_waits_for_the_rule_set_or_sub_rule_it_names() {
    let rules = json!([
        {"id": 1, "profile_id": 1, "rule_action": "RULE_SET", "rule_provider": "ads",
         "rule_target": "REJECT", "order": "a"},
        {"id": 2, "profile_id": null, "rule_action": "AND",
         "content": "((NETWORK,TCP),(RULE-SET,ads))", "rule_target": "DIRECT"},
        {"id": 3, "profile_id": 1, "rule_action": "SUB_RULE", "content": "(NETWORK,UDP)",
         "sub_rule": "calls", "order": "b"},
        {"id": 4, "profile_id": 1, "rule_action": "DOMAIN", "content": "kept.example",
         "rule_target": "DIRECT", "order": "c"},
    ]);
    let bench = bench_of(json!({}), rules).await;
    let added = [
        "RULE-SET,ads,REJECT",
        "SUB-RULE,(NETWORK,UDP),calls",
        "DOMAIN,kept.example,DIRECT",
        "AND,((NETWORK,TCP),(RULE-SET,ads)),DIRECT",
    ];
    let lines = |bench: &Bench| {
        let document = read_document(bench.text().as_bytes()).unwrap();
        let lines = document.rules.unwrap();
        lines.iter().map(str::to_owned).collect::<Vec<_>>()
    };
    let own = "DOMAIN,old.example,DIRECT";
    let skipped = bench.make().unwrap().left_out.skipped_rules;
    let skipped = skipped.iter();
    let skipped: Vec<_> = skipped
        .map(|it| (&*it.rule, it.lacking, &*it.name))
        .collect();
    let expected = [
        (added[0], Lacking::RuleSet, "ads"),
        (added[1], Lacking::SubRule, "calls"),
        (added[3], Lacking::RuleSet, "ads"),
    ];
    assert_eq!(skipped, expected);
    assert_eq!(lines(&bench), [added[2], own]);

    let sets = "rule-providers: {ads: {type: inline, behavior: domain, payload: [a.example]}}\n";
    let subs = "sub-rules: {calls: ['MATCH,DIRECT']}\n";
    fs::write(bench.source(), format!("{SOURCE}{sets}{subs}")).unwrap();
    assert_eq!(bench.make().unwrap().left_out.skipped_rules, []);
    assert_eq!(lines(&bench), [&added[..], &[own]].concat());

    fs::write(bench.source(), "rules: ['RULE-SET,ads,DIRECT']\n").unwrap();
    assert!(
        bench.make().is_err(),
        "the subscription's own is no such rule"
    );
}

#[tokio::test]
async fn an_added_rule_may_name_the_tailnet_while_it_is_joined() {
    for is_joined in [true, false] {
        let rules = json!([
            {"id": 1, "profile_id": 1, "rule_action": "SUB_RULE", "content": "(NETWORK,UDP)",
             "sub_rule": "TAILSCALE"},
        ]);
        let tailscale = json!({"tailscale": {"enable": is_joined}});
        let skipped = bench_of(tailscale, rules).await.make().unwrap();
        assert_eq!(skipped.left_out.skipped_rules.is_empty(), is_joined);
    }
}

#[tokio::test]
async fn a_config_holds_nothing_of_the_controller() {
    let bench = bench().await;
    let controller = "external-controller: 192.0.2.1:9090\nsecret: s\n\
                      external-controller-cors: {allow-private-network: true}\n\
                      external-ui: ui\nexternal-ui-name: board\n";
    fs::write(bench.source(), format!("{controller}{SOURCE}")).unwrap();
    bench.make().unwrap();
    let made = read_document(bench.text().as_bytes()).unwrap().root;
    for key in read_document(controller.as_bytes()).unwrap().root.keys() {
        assert!(!made.contains_key(key), "{key}");
    }
}

#[tokio::test]
async fn of_two_providers_with_one_name_the_kind_asked_for_is_found_else_the_rule_set() {
    let bench = bench().await;
    let source = "proxy-providers: {both: {type: http, url: 'https://a.example/'}}\n\
                  rule-providers: {both: {type: http, url: 'https://b.example/', behavior: domain}}\n";
    fs::write(bench.source(), source).unwrap();
    let listed = bench.list();
    assert_eq!(listed.providers.len(), 2);
    for (asked, found) in [
        (None, ProviderKind::Rule),
        (Some(ProviderKind::Rule), ProviderKind::Rule),
        (Some(ProviderKind::Proxy), ProviderKind::Proxy),
    ] {
        let named = ProviderNameParams {
            name: "both".into(),
            kind: asked,
        };
        assert_eq!(listed.provider(&named).unwrap().kind, found);
        let has_nodes = found == ProviderKind::Proxy;
        assert_eq!(listed.remote(&named).unwrap().has_nodes(), has_nodes);
    }
}

#[tokio::test]
async fn a_config_lists_what_the_file_of_its_provider_holds() {
    let bench = bench().await;
    let source =
        "proxy-providers: {sub: {type: http, url: 'https://a.example/', path: ../state.db}}\n\
                  proxy-groups: [{name: G, type: select, use: [sub]}]\n";
    fs::write(bench.source(), source).unwrap();
    let listed = bench.list();
    let remote = &listed.remotes[0];
    assert!(remote.is_for_host());
    let place = resolve(&bench.app.host.home, "profiles/providers/1/proxies");
    assert_eq!(remote.path.parent(), Some(&*place));
    assert_eq!(listed.providers[0].count, 0);

    fs::create_dir_all(place).unwrap();
    let nodes = "proxies: [{name: n, type: socks5, server: 192.0.2.1, port: 1}]\n";
    fs::write(&remote.path, nodes).unwrap();
    fs::write(info_file(&remote.path), "upload=1; total=4").unwrap();
    let listed = bench.list();
    let [provider] = &listed.providers[..] else {
        panic!("{:?}", listed.providers);
    };
    assert_eq!(provider.count, 1);
    assert_eq!(provider.subscription_info.as_ref().unwrap().total, 4);
    let groups = listed.proxies.groups;
    let group = groups.iter().find(|group| group.name == "G").unwrap();
    assert_eq!(group.all.as_ref().unwrap(), &["n"]);
}

#[tokio::test]
async fn a_file_lands_only_where_the_recipe_puts_the_providers_of_the_profile() {
    let bench = bench().await;
    let files = Files::of(&bench.app.host);
    let home = bench.app.host.home.display();
    for (path, is_for_host) in [
        (format!("{home}/profiles/providers/1/proxies/a"), true),
        (format!("{home}/profiles/providers/2/proxies/a"), false),
        (format!("{home}/profiles/providers/1/../../2.yaml"), false),
        (format!("{home}/providers/rules/a"), false),
        (format!("{home}/state.db"), false),
        ("state.db".into(), false),
        ("/etc/hosts".into(), false),
    ] {
        let sub = json!({"type": "http", "url": "https://a.example/", "path": path});
        let text = json!({"proxy-providers": {"sub": sub}}).to_string();
        let listed = files.listed(
            text.as_bytes(),
            String::new(),
            Some(1),
            &BTreeMap::new(),
            "",
        );
        let listed = listed.unwrap();
        assert_eq!(listed.remotes[0].is_for_host(), is_for_host, "{path}");
    }
}

#[tokio::test]
#[allow(deprecated)]
async fn a_key_of_the_wrong_format_is_told_from_one_that_does_not_decrypt() {
    let mine = Identity::generate();
    let key = |identity: &Identity| identity.to_string().expose_secret().to_owned();
    let body = encrypt_and_armor(&mine.to_public(), SOURCE.as_bytes()).unwrap();
    let mut damaged = body.clone();
    damaged.truncate(body.len() / 2);
    let (right, other) = (key(&mine), key(&Identity::generate()));
    let typo = &right[..right.len() - 1];
    for (body, key, reason) in [
        (&body, typo, "age_key_invalid"),
        (&body, &other, "age_undecryptable"),
        (&damaged, &right, "age_undecryptable"),
    ] {
        let refused = config_of(body.clone().into(), key).await.unwrap_err();
        let data = serde_json::to_value(&refused.data).unwrap();
        assert_eq!(data["reason"], reason);
        assert!(!format!("{refused:?}").contains(key), "{refused:?}");
    }
    let made = config_of(body.into(), &right).await.unwrap();
    assert_eq!(made.as_deref(), Some(SOURCE));
}

#[test]
fn the_sample_has_each_kind_of_share_link_the_core_reads() {
    let links: Vec<String> =
        serde_json::from_str(include_str!("../../tests/share_links.json")).unwrap();
    for link in &links {
        let nodes = decode_subscription_bytes(link.as_bytes()).unwrap();
        assert_eq!(nodes.len(), 1, "{link}");
    }
    let source = include_str!("../../../../concord/crates/config/src/share_link/decode.rs");
    let (_, arms) = source.split_once("match scheme {").unwrap();
    let (arms, _) = arms.split_once("_ => {}").unwrap();
    let mut read: Vec<_> = arms.split('"').skip(1).step_by(2).collect();
    let is_download = |scheme: &str| ["http", "https"].contains(&scheme);
    read.retain(|scheme| !is_download(scheme));
    read.sort_unstable();
    let mut listed: Vec<_> = links
        .iter()
        .map(|link| link.split_once("://").unwrap().0)
        .collect();
    listed.sort_unstable();
    assert_eq!(listed, read);
}

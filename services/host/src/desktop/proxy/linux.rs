use std::os::unix::fs::PermissionsExt;
use std::path::Path;

use super::command::read;
use super::{local_pac_port, without_wininet_local, Found, ProxyCommand, Target, PROXY_HOST};
use crate::desktop::Platform;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Backend {
    Gnome,
    Mate,
    Kde,
}

const FALLBACK_BACKENDS: [Backend; 2] = [Backend::Gnome, Backend::Kde];
const KDE_CONFIG_WRITERS: [&str; 2] = ["kwriteconfig6", "kwriteconfig5"];
const PROXY_TYPES: [&str; 3] = ["http", "https", "socks"];

pub fn start_plan(target: &Target) -> Option<Vec<ProxyCommand>> {
    let (home, backend, tool) = environment()?;
    Some(start_commands(target, &home, backend, tool))
}

pub fn stop_plan() -> Option<Vec<ProxyCommand>> {
    let (home, backend, tool) = environment()?;
    Some(stop_commands(&home, backend, tool))
}

pub async fn found(platform: &impl Platform, port: u16) -> Found {
    let known = tokio::task::spawn_blocking(environment).await;
    let Some((home, backend, tool)) = known.ok().flatten() else {
        return vec![];
    };
    found_in(platform, port, &home, backend, tool).await
}

/// All of a kind that is on has to be what the app sets, since they go off as one.
async fn found_in(
    platform: &impl Platform,
    port: u16,
    home: &str,
    backend: Backend,
    tool: &str,
) -> Found {
    let mut found = vec![];
    if backend == Backend::Kde {
        let set = kde_port(platform, port, home, tool).await;
        found.extend(set.map(|port| (port, kde_stop(home, tool))));
    }
    let schema = gsettings_schema(backend);
    let listed = read(platform, "gsettings", &["list-recursively", schema]).await;
    let set = gsettings_port(&listed, schema, port);
    found.extend(set.map(|port| (port, vec![gsettings_stop(schema)])));
    found
}

fn gsettings_port(listed: &str, schema: &str, port: u16) -> Option<u16> {
    let value = |key: &str| {
        let start = format!("{schema}{key} ");
        let mut lines = listed.lines();
        let value = lines.find_map(|line| line.strip_prefix(&start))?;
        Some(value.trim_matches('\''))
    };
    let port_text = port.to_string();
    let is_set = |kind: &str| {
        value(&format!(".{kind} host")) == Some(PROXY_HOST)
            && value(&format!(".{kind} port")) == Some(&port_text)
    };
    match value(" mode")? {
        "auto" => local_pac_port(value(" autoconfig-url")?),
        "manual" => PROXY_TYPES.into_iter().all(is_set).then_some(port),
        _ => None,
    }
}

async fn kde_port(platform: &impl Platform, port: u16, home: &str, tool: &str) -> Option<u16> {
    let reader = tool.replace("kwrite", "kread");
    let value = async |key: &str| {
        let arguments = kde_key(home, key);
        let arguments: Vec<_> = arguments.iter().map(String::as_str).collect();
        let read = read(platform, &reader, &arguments).await;
        read.trim().to_owned()
    };
    match value("ProxyType").await.as_str() {
        "1" => {
            for kind in PROXY_TYPES {
                if value(&format!("{kind}Proxy")).await != kde_address(kind, port) {
                    return None;
                }
            }
            Some(port)
        }
        "2" => local_pac_port(&value("Proxy Config Script").await),
        _ => None,
    }
}

fn environment() -> Option<(String, Backend, &'static str)> {
    let home = std::env::var("HOME").ok().filter(|home| !home.is_empty())?;
    let desktop = std::env::var("XDG_CURRENT_DESKTOP").ok();
    let (backend, tool) = resolve(desktop.as_deref(), executable_on_path)?;
    Some((home, backend, tool))
}

fn preferred_backend(desktop: Option<&str>) -> Option<Backend> {
    let desktops: Vec<String> = desktop
        .unwrap_or_default()
        .split(':')
        .map(|value| value.trim().to_uppercase())
        .filter(|value| !value.is_empty())
        .collect();
    let has = |name: &str| desktops.iter().any(|desktop| desktop == name);
    if has("KDE") {
        Some(Backend::Kde)
    } else if has("MATE") {
        Some(Backend::Mate)
    } else if ["GNOME", "CINNAMON", "BUDGIE", "UNITY"]
        .into_iter()
        .any(has)
    {
        Some(Backend::Gnome)
    } else {
        None
    }
}

/// A known desktop only uses its own backend; an unknown one takes the first
/// backend whose tool is installed.
fn resolve(
    desktop: Option<&str>,
    mut available: impl FnMut(&str) -> bool,
) -> Option<(Backend, &'static str)> {
    let mut tool_for = |backend| match backend {
        Backend::Gnome | Backend::Mate => available("gsettings").then_some("gsettings"),
        Backend::Kde => KDE_CONFIG_WRITERS.into_iter().find(|tool| available(tool)),
    };
    match preferred_backend(desktop) {
        Some(backend) => tool_for(backend).map(|tool| (backend, tool)),
        None => FALLBACK_BACKENDS
            .into_iter()
            .find_map(|backend| tool_for(backend).map(|tool| (backend, tool))),
    }
}

fn executable_on_path(name: &str) -> bool {
    let Some(paths) = std::env::var_os("PATH") else {
        return false;
    };
    std::env::split_paths(&paths).any(|dir| {
        std::fs::metadata(dir.join(name))
            .is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & 0o111 != 0)
    })
}

fn gsettings_schema(backend: Backend) -> &'static str {
    match backend {
        Backend::Mate => "org.mate.system.proxy",
        _ => "org.gnome.system.proxy",
    }
}

fn start_commands(target: &Target, home: &str, backend: Backend, tool: &str) -> Vec<ProxyCommand> {
    let gsettings = |schema| match target {
        Target::Pac { url } => gsettings_pac(url, schema),
        Target::Manual {
            port,
            bypass_domain,
        } => gsettings_start(*port, bypass_domain, schema),
    };
    if backend != Backend::Kde {
        return gsettings(gsettings_schema(backend));
    }
    let kde = match target {
        Target::Pac { url } => vec![
            kde_write(tool, home, "Proxy Config Script", url),
            kde_write(tool, home, "ProxyType", "2"),
            kde_reparse(),
        ],
        Target::Manual {
            port,
            bypass_domain,
        } => kde_start(*port, bypass_domain, home, tool),
    };
    with_gtk_settings(kde, gsettings(gsettings_schema(Backend::Gnome)))
}

/// GTK programs on Plasma, Firefox among them, read the GNOME proxy settings
/// rather than kioslaverc. A Plasma without gsettings or the GNOME schema has
/// no such program to reach, so these never fail the KDE setup.
fn with_gtk_settings(
    mut commands: Vec<ProxyCommand>,
    gsettings: Vec<ProxyCommand>,
) -> Vec<ProxyCommand> {
    commands.extend(gsettings.into_iter().map(|command| ProxyCommand {
        optional: true,
        ..command
    }));
    commands
}

fn gsettings_pac(url: &str, schema: &str) -> Vec<ProxyCommand> {
    vec![
        ProxyCommand::new("gsettings", ["set", schema, "autoconfig-url", url]),
        ProxyCommand::new("gsettings", ["set", schema, "mode", "auto"]),
    ]
}

fn gsettings_start(port: u16, bypass_domain: &[String], schema: &str) -> Vec<ProxyCommand> {
    let port = port.to_string();
    let mut commands = vec![ProxyCommand::new(
        "gsettings",
        [
            "set",
            schema,
            "ignore-hosts",
            &gsettings_string_list(&without_wininet_local(bypass_domain)),
        ],
    )];
    for proxy_type in PROXY_TYPES {
        let section = format!("{schema}.{proxy_type}");
        commands.push(ProxyCommand::new(
            "gsettings",
            ["set", &section, "host", PROXY_HOST],
        ));
        commands.push(ProxyCommand::new(
            "gsettings",
            ["set", &section, "port", &port],
        ));
    }
    commands.push(ProxyCommand::new(
        "gsettings",
        ["set", schema, "mode", "manual"],
    ));
    commands
}

fn stop_commands(home: &str, backend: Backend, tool: &str) -> Vec<ProxyCommand> {
    let gsettings = vec![gsettings_stop(gsettings_schema(backend))];
    if backend != Backend::Kde {
        return gsettings;
    }
    with_gtk_settings(kde_stop(home, tool), gsettings)
}

fn gsettings_stop(schema: &str) -> ProxyCommand {
    ProxyCommand::new("gsettings", ["set", schema, "mode", "none"])
}

fn kde_stop(home: &str, tool: &str) -> Vec<ProxyCommand> {
    vec![kde_write(tool, home, "ProxyType", "0"), kde_reparse()]
}

fn kde_start(port: u16, bypass_domain: &[String], home: &str, tool: &str) -> Vec<ProxyCommand> {
    let mut commands = vec![kde_write(
        tool,
        home,
        "NoProxyFor",
        &without_wininet_local(bypass_domain).join(","),
    )];
    for proxy_type in PROXY_TYPES {
        commands.push(kde_write(
            tool,
            home,
            &format!("{proxy_type}Proxy"),
            &kde_address(proxy_type, port),
        ));
    }
    commands.push(kde_write(tool, home, "ProxyType", "1"));
    commands.push(kde_reparse());
    commands
}

fn kde_address(proxy_type: &str, port: u16) -> String {
    let scheme = if proxy_type == "socks" {
        "socks"
    } else {
        "http"
    };
    format!("{scheme}://{PROXY_HOST}:{port}")
}

fn kde_write(tool: &str, home: &str, key: &str, value: &str) -> ProxyCommand {
    let mut arguments = kde_key(home, key);
    arguments.push(value.to_owned());
    ProxyCommand::new(tool, arguments)
}

fn kde_key(home: &str, key: &str) -> Vec<String> {
    let file = Path::new(home).join(".config").join("kioslaverc");
    let file = file.to_string_lossy();
    let words = ["--file", &file, "--group", "Proxy Settings", "--key", key];
    words.map(str::to_owned).into()
}

/// Running KIO programs keep the settings they read at startup until this
/// signal, which is what the KDE proxy settings page sends after saving.
fn kde_reparse() -> ProxyCommand {
    ProxyCommand {
        optional: true,
        ..ProxyCommand::new(
            "dbus-send",
            [
                "--session",
                "--type=signal",
                "/KIO/Scheduler",
                "org.kde.KIO.Scheduler.reparseSlaveConfiguration",
                "string:",
            ],
        )
    }
}

fn gsettings_string_list(values: &[&str]) -> String {
    let items: Vec<String> = values
        .iter()
        .map(|value| format!("'{}'", value.replace('\\', "\\\\").replace('\'', "\\'")))
        .collect();
    format!("[{}]", items.join(", "))
}

#[cfg(test)]
mod tests {
    use concord_common::sync::lock;

    use super::*;
    use crate::desktop::tests::Fake;

    fn manual(bypass_domain: &[String]) -> Target<'_> {
        Target::Manual {
            port: 7890,
            bypass_domain,
        }
    }

    fn pac() -> Target<'static> {
        Target::Pac {
            url: "http://127.0.0.1:5/flclash.pac?v=0".into(),
        }
    }

    fn programs(commands: &[ProxyCommand]) -> Vec<&str> {
        let mut programs: Vec<&str> = commands.iter().map(|c| c.program.as_str()).collect();
        programs.dedup();
        programs
    }

    fn listed(mode: &str, host: &str, url: &str) -> String {
        let schema = "org.gnome.system.proxy";
        let kinds = ["http", "https", "socks"]
            .map(|kind| format!("{schema}.{kind} host '{host}'\n{schema}.{kind} port 7890\n"));
        let kinds = kinds.concat();
        format!("{schema} autoconfig-url '{url}'\n{schema} mode '{mode}'\n{kinds}")
    }

    #[tokio::test]
    async fn only_what_the_app_may_have_set_is_found_on_gnome() {
        let ours = "http://127.0.0.1:5/flclash.pac?v=0";
        for (mode, host, url, port) in [
            ("manual", "127.0.0.1", "", Some(7890)),
            ("manual", "10.0.0.1", ours, None),
            ("none", "127.0.0.1", ours, None),
            ("auto", "127.0.0.1", ours, Some(5)),
            ("auto", "127.0.0.1", "http://example.com/proxy.pac", None),
        ] {
            let fake = Fake::default().answers("gsettings", 0, &listed(mode, host, url));
            let found = found_in(&fake, 7890, "/home/user", Backend::Gnome, "gsettings").await;
            let off = vec![gsettings_stop("org.gnome.system.proxy")];
            let expected = port.map(|port| (port, off));
            assert_eq!(found, Vec::from_iter(expected), "{mode} {host} {url}");
            assert_eq!(lock(&fake.ran).len(), 1);
        }
        let fake = Fake::default().answers("gsettings", 0, &listed("manual", "127.0.0.1", ""));
        let found = found_in(&fake, 7999, "/home/user", Backend::Gnome, "gsettings").await;
        assert_eq!(found, []);
    }

    #[tokio::test]
    async fn only_what_the_app_may_have_set_is_found_on_kde() {
        let http = "http://127.0.0.1:7890\n";
        let socks = "socks://127.0.0.1:7890\n";
        let pac = "http://127.0.0.1:5/flclash.pac?v=0\n";
        for (answers, port) in [
            (vec!["1\n", http, http, socks], Some(7890)),
            (vec!["1\n", http, http, "socks://10.0.0.1:7890\n"], None),
            (vec!["2\n", pac], Some(5)),
            (vec!["0\n"], None),
        ] {
            let mut fake = Fake::default().answers("gsettings", 1, "");
            for answer in &answers {
                fake = fake.answers(
                    "kreadconfig6 --file /home/user/.config/kioslaverc",
                    0,
                    answer,
                );
            }
            let found = found_in(&fake, 7890, "/home/user", Backend::Kde, "kwriteconfig6").await;
            let expected = port.map(|port| (port, kde_stop("/home/user", "kwriteconfig6")));
            assert_eq!(found, Vec::from_iter(expected), "{answers:?}");
        }
    }

    #[test]
    fn checks_each_fallback_tool_once_for_unknown_desktops() {
        let mut checked = Vec::new();
        let resolved = resolve(Some("UNKNOWN"), |tool| {
            checked.push(tool.to_owned());
            tool == "kwriteconfig5"
        });
        assert_eq!(resolved, Some((Backend::Kde, "kwriteconfig5")));
        assert_eq!(checked, ["gsettings", "kwriteconfig6", "kwriteconfig5"]);
    }

    #[test]
    fn prefers_kwriteconfig6_for_kde() {
        let resolved = resolve(Some("KDE"), |_| true);
        assert_eq!(resolved, Some((Backend::Kde, "kwriteconfig6")));
    }

    #[test]
    fn falls_back_to_gsettings_for_xfce_when_available() {
        let resolved = resolve(Some("XFCE"), |tool| tool == "gsettings");
        assert_eq!(resolved, Some((Backend::Gnome, "gsettings")));
    }

    #[test]
    fn does_not_use_an_unrelated_backend_for_a_known_desktop() {
        assert_eq!(resolve(Some("KDE"), |tool| tool == "gsettings"), None);
    }

    #[test]
    fn reads_colon_separated_desktops_case_insensitively() {
        assert_eq!(
            preferred_backend(Some("ubuntu:gnome")),
            Some(Backend::Gnome)
        );
        assert_eq!(
            preferred_backend(Some("X-Cinnamon:MATE")),
            Some(Backend::Mate)
        );
        assert_eq!(preferred_backend(Some("")), None);
    }

    #[test]
    fn builds_gnome_commands_without_duplicate_port_writes() {
        let commands = start_commands(
            &manual(&["localhost".into()]),
            "/home/user",
            Backend::Gnome,
            "gsettings",
        );
        let args: Vec<Vec<&str>> = commands
            .iter()
            .map(|c| c.args.iter().map(String::as_str).collect())
            .collect();
        assert_eq!(
            args,
            [
                vec![
                    "set",
                    "org.gnome.system.proxy",
                    "ignore-hosts",
                    "['localhost']"
                ],
                vec!["set", "org.gnome.system.proxy.http", "host", "127.0.0.1"],
                vec!["set", "org.gnome.system.proxy.http", "port", "7890"],
                vec!["set", "org.gnome.system.proxy.https", "host", "127.0.0.1"],
                vec!["set", "org.gnome.system.proxy.https", "port", "7890"],
                vec!["set", "org.gnome.system.proxy.socks", "host", "127.0.0.1"],
                vec!["set", "org.gnome.system.proxy.socks", "port", "7890"],
                vec!["set", "org.gnome.system.proxy", "mode", "manual"],
            ]
        );
    }

    #[test]
    fn leaves_out_the_wininet_local_entry() {
        let bypass = ["<local>".to_owned(), "*.lan".to_owned()];
        let gnome = start_commands(&manual(&bypass), "/home/user", Backend::Gnome, "gsettings");
        assert_eq!(gnome[0].args[3], "['*.lan']");
        let kde = start_commands(
            &manual(&bypass),
            "/home/user",
            Backend::Kde,
            "kwriteconfig6",
        );
        assert_eq!(kde[0].args[5..], ["NoProxyFor", "*.lan"]);
    }

    #[test]
    fn builds_mate_commands_with_the_mate_schema() {
        let start = start_commands(&manual(&[]), "/home/user", Backend::Mate, "gsettings");
        assert!(start
            .iter()
            .all(|c| c.args[1].starts_with("org.mate.system.proxy")));
        let stop = stop_commands("/home/user", Backend::Mate, "gsettings");
        assert_eq!(
            stop[0].args,
            ["set", "org.mate.system.proxy", "mode", "none"]
        );
    }

    #[test]
    fn formats_gsettings_string_lists() {
        assert_eq!(gsettings_string_list(&[]), "[]");
        assert_eq!(
            gsettings_string_list(&[r"a\b", "it's"]),
            r"['a\\b', 'it\'s']"
        );
    }

    #[test]
    fn points_every_kde_proxy_at_the_listener_and_tells_kio_to_reload() {
        for commands in [
            start_commands(
                &manual(&["localhost".into()]),
                "/home/user",
                Backend::Kde,
                "kwriteconfig6",
            ),
            stop_commands("/home/user", Backend::Kde, "kwriteconfig6"),
        ] {
            let reload = commands.iter().find(|c| c.program == "dbus-send").unwrap();
            assert!(reload.optional);
            assert_eq!(
                programs(&commands),
                ["kwriteconfig6", "dbus-send", "gsettings"]
            );
            assert!(commands[0]
                .args
                .contains(&"/home/user/.config/kioslaverc".to_owned()));
        }
        let start = start_commands(&manual(&[]), "/home/user", Backend::Kde, "kwriteconfig6");
        let proxies: Vec<(&str, &str)> = start
            .iter()
            .filter(|c| c.program == "kwriteconfig6" && c.args[5].ends_with("Proxy"))
            .map(|c| (c.args[5].as_str(), c.args[6].as_str()))
            .collect();
        assert_eq!(
            proxies,
            [
                ("httpProxy", "http://127.0.0.1:7890"),
                ("httpsProxy", "http://127.0.0.1:7890"),
                ("socksProxy", "socks://127.0.0.1:7890"),
            ]
        );
    }

    #[test]
    fn points_gsettings_at_the_pac_url_in_auto_mode() {
        for (backend, schema) in [
            (Backend::Gnome, "org.gnome.system.proxy"),
            (Backend::Mate, "org.mate.system.proxy"),
        ] {
            let args: Vec<Vec<String>> = start_commands(&pac(), "/home/user", backend, "gsettings")
                .into_iter()
                .map(|command| command.args)
                .collect();
            assert_eq!(
                args,
                [
                    vec![
                        "set",
                        schema,
                        "autoconfig-url",
                        "http://127.0.0.1:5/flclash.pac?v=0"
                    ],
                    vec!["set", schema, "mode", "auto"],
                ]
            );
        }
    }

    #[test]
    fn points_kde_at_the_pac_url_and_tells_kio_to_reload() {
        let commands = start_commands(&pac(), "/home/user", Backend::Kde, "kwriteconfig6");
        let keys: Vec<(&str, &str)> = commands
            .iter()
            .filter(|c| c.program == "kwriteconfig6")
            .map(|c| (c.args[5].as_str(), c.args[6].as_str()))
            .collect();
        assert_eq!(
            keys,
            [
                ("Proxy Config Script", "http://127.0.0.1:5/flclash.pac?v=0"),
                ("ProxyType", "2"),
            ]
        );
        assert_eq!(
            programs(&commands),
            ["kwriteconfig6", "dbus-send", "gsettings"]
        );
    }

    #[test]
    fn mirrors_kde_into_the_gnome_settings_gtk_programs_read() {
        let gnome = |commands: Vec<ProxyCommand>| -> Vec<(Vec<String>, bool)> {
            commands
                .into_iter()
                .filter(|c| c.program == "gsettings")
                .map(|c| (c.args, c.optional))
                .collect()
        };
        let bypass = ["localhost".to_owned()];
        for (kde, expected) in [
            (
                start_commands(
                    &manual(&bypass),
                    "/home/user",
                    Backend::Kde,
                    "kwriteconfig6",
                ),
                start_commands(&manual(&bypass), "/home/user", Backend::Gnome, "gsettings"),
            ),
            (
                start_commands(&pac(), "/home/user", Backend::Kde, "kwriteconfig6"),
                start_commands(&pac(), "/home/user", Backend::Gnome, "gsettings"),
            ),
            (
                stop_commands("/home/user", Backend::Kde, "kwriteconfig6"),
                stop_commands("/home/user", Backend::Gnome, "gsettings"),
            ),
        ] {
            let mirrored = gnome(kde);
            assert!(mirrored.iter().all(|(_, optional)| *optional));
            let expected: Vec<Vec<String>> = expected.into_iter().map(|c| c.args).collect();
            let mirrored: Vec<Vec<String>> = mirrored.into_iter().map(|(args, _)| args).collect();
            assert_eq!(mirrored, expected);
        }
    }
}

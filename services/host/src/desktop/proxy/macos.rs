use super::command::{self, Refusal};
use super::{
    local_pac_port, without_wininet_local, Found, ProxyCommand, ProxyFailure, Target, PROXY_HOST,
};
use crate::desktop::Platform;

pub const NETWORKSETUP: &str = "/usr/sbin/networksetup";
/// What it ends with when the system wants an administrator's password.
const NEEDS_ADMIN: i32 = 14;
/// What reads each, and what turns it on and off.
const MANUAL: [(&str, &str); 3] = [
    ("-getwebproxy", "-setwebproxystate"),
    ("-getsecurewebproxy", "-setsecurewebproxystate"),
    ("-getsocksfirewallproxy", "-setsocksfirewallproxystate"),
];
const AUTO: (&str, &str) = ("-getautoproxyurl", "-setautoproxystate");
const LONGEST_MESSAGE: usize = 512;

pub type Plan = Vec<Vec<ProxyCommand>>;

pub fn start_plan(services: &[String], target: &Target) -> Plan {
    let each = services.iter();
    each.map(|service| start_commands(service, target))
        .collect()
}

pub async fn start(platform: &impl Platform, plan: Plan) -> Result<(), ProxyFailure> {
    change(platform, plan, true).await
}

pub async fn stop(platform: &impl Platform) -> Result<(), ProxyFailure> {
    let services = network_services(platform).await?;
    change(platform, vec![stop_commands(&services)], false).await
}

/// Read with the tool that turns them off, for which a name means the same
/// service: each network location of the system may have one of that name.
pub async fn found(platform: &impl Platform, port: u16) -> Result<Found, ProxyFailure> {
    let mut found = vec![];
    for service in network_services(platform).await? {
        for (get, state) in MANUAL.into_iter().chain([AUTO]) {
            let told = command::read(platform, NETWORKSETUP, &[get, &service]).await;
            let off = || vec![networksetup(&[state, &service, "off"])];
            found.extend(leads_to(&told, port).map(|port| (port, off())));
        }
    }
    Ok(found)
}

fn leads_to(told: &str, port: u16) -> Option<u16> {
    let value = |name: &str| {
        let mut lines = told.lines();
        lines.find_map(|line| line.strip_prefix(name)?.strip_prefix(": "))
    };
    if value("Enabled") != Some("Yes") {
        return None;
    }
    if let Some(url) = value("URL") {
        return local_pac_port(url);
    }
    let is_own = value("Server") == Some(PROXY_HOST) && value("Port") == Some(&port.to_string());
    is_own.then_some(port)
}

/// What `stop` runs, for an app without a `Platform`.
pub fn left_plan() -> std::io::Result<Vec<ProxyCommand>> {
    let mut listing = std::process::Command::new(NETWORKSETUP);
    let listed = listing.arg("-listallnetworkservices").output()?;
    let services = parse_network_services(&String::from_utf8_lossy(&listed.stdout));
    Ok(stop_commands(&services))
}

/// A service that refuses does not keep the others from being changed.
pub async fn change(
    platform: &impl Platform,
    plan: Plan,
    is_start: bool,
) -> Result<(), ProxyFailure> {
    let (mut refusals, mut needs_admin) = (vec![], false);
    let mut is_unchanged = true;
    for commands in plan {
        for command in commands {
            let Err(refusal) = run(platform, &command).await else {
                is_unchanged = false;
                continue;
            };
            needs_admin |= refusal.code == Some(NEEDS_ADMIN);
            if !refusals.contains(&refusal.message) {
                refusals.push(refusal.message);
            }
            if is_start {
                break;
            }
        }
    }
    if refusals.is_empty() {
        return Ok(());
    }
    Err(ProxyFailure {
        message: shortened(&refusals.join("; ")),
        needs_admin,
        is_unchanged,
    })
}

fn shortened(message: &str) -> String {
    message.chars().take(LONGEST_MESSAGE).collect()
}

/// Without the service and the hosts, which are the user's own.
async fn run(platform: &impl Platform, command: &ProxyCommand) -> Result<(), Refusal> {
    let shown = format!("networksetup {}", command.args[0]);
    command::run(platform, command, &shown).await
}

pub async fn network_services(platform: &impl Platform) -> Result<Vec<String>, ProxyFailure> {
    let listed = platform
        .run(NETWORKSETUP, &["-listallnetworkservices"], None)
        .await
        .map_err(|error| {
            ProxyFailure::unchanged(format!("networksetup could not start: {error}"))
        })?;
    if let Some(code) = listed.code.or(listed.signal).filter(|code| *code != 0) {
        let failed = command::exited("networksetup -listallnetworkservices", code, &listed);
        return Err(ProxyFailure::unchanged(shortened(&failed)));
    }
    let services = parse_network_services(&listed.stdout);
    if services.is_empty() {
        return Err(ProxyFailure::unchanged("no network service is enabled"));
    }
    Ok(services)
}

fn parse_network_services(stdout: &str) -> Vec<String> {
    stdout
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .filter(|line| !line.starts_with('*'))
        .filter(|line| !line.starts_with("An asterisk "))
        .map(str::to_owned)
        .collect()
}

fn networksetup(args: &[&str]) -> ProxyCommand {
    ProxyCommand::new(NETWORKSETUP, args.iter().copied())
}

fn start_commands(service: &str, target: &Target) -> Vec<ProxyCommand> {
    match target {
        Target::Manual {
            port,
            bypass_domain,
        } => manual_commands(service, *port, bypass_domain),
        Target::Pac { url } => vec![
            networksetup(&["-setwebproxystate", service, "off"]),
            networksetup(&["-setsecurewebproxystate", service, "off"]),
            networksetup(&["-setsocksfirewallproxystate", service, "off"]),
            networksetup(&["-setautoproxyurl", service, url]),
            networksetup(&["-setautoproxystate", service, "on"]),
        ],
    }
}

fn manual_commands(service: &str, port: u16, bypass_domain: &[String]) -> Vec<ProxyCommand> {
    let port = port.to_string();
    vec![
        networksetup(&["-setautoproxystate", service, "off"]),
        networksetup(&["-setwebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsecurewebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsocksfirewallproxy", service, PROXY_HOST, &port]),
        bypass_command(service, bypass_domain),
        networksetup(&["-setwebproxystate", service, "on"]),
        networksetup(&["-setsecurewebproxystate", service, "on"]),
        networksetup(&["-setsocksfirewallproxystate", service, "on"]),
    ]
}

/// A shutdown may refuse the later ones, so what cuts programs off goes first.
fn stop_commands(services: &[String]) -> Vec<ProxyCommand> {
    let manual = services
        .iter()
        .flat_map(|service| MANUAL.map(|(_, state)| networksetup(&[state, service, "off"])));
    let rest = services.iter().flat_map(|service| {
        [
            networksetup(&[AUTO.1, service, "off"]),
            bypass_command(service, &[]),
        ]
    });
    manual.chain(rest).collect()
}

fn bypass_command(service: &str, bypass_domain: &[String]) -> ProxyCommand {
    let mut args = vec!["-setproxybypassdomains", service];
    let domains = without_wininet_local(bypass_domain);
    if domains.is_empty() {
        args.push("Empty");
    } else {
        args.extend(domains);
    }
    networksetup(&args)
}

#[cfg(test)]
mod tests {
    use concord_common::sync::lock;

    use super::*;
    use crate::desktop::tests::Fake;

    #[tokio::test]
    async fn a_service_that_refuses_leaves_the_others_set() {
        let target = Target::Manual {
            port: 7890,
            bypass_domain: &[],
        };
        let plan = || start_plan(&["Wi-Fi".into(), "LAN".into()], &target);
        let refuses = |fake: Fake, start| fake.ends(start, Some(NEEDS_ADMIN), None);
        let wifi = "/usr/sbin/networksetup -setautoproxystate Wi-Fi";
        let mut fake = refuses(Fake::default(), wifi);
        for _ in 0..8 {
            fake = fake.ends("/usr/sbin/networksetup", Some(0), None);
        }
        let failed = start(&fake, plan()).await.unwrap_err();
        assert_eq!(
            failed.message,
            "networksetup -setautoproxystate exited with 14: bad key"
        );
        assert!(failed.needs_admin && !failed.is_unchanged);
        let ran = lock(&fake.ran).clone();
        assert_eq!(ran.len(), 9);
        assert!(ran[1..].iter().all(|line| line.contains(" LAN ")));

        let fake = refuses(Fake::default(), NETWORKSETUP);
        let failed = start(&refuses(fake, NETWORKSETUP), plan()).await;
        assert!(failed.unwrap_err().is_unchanged);
    }

    #[tokio::test]
    async fn services_that_cannot_be_listed_are_told_with_the_reason() {
        let fake = Fake::default().ends(NETWORKSETUP, Some(5), None);
        let failed = network_services(&fake).await.unwrap_err();
        assert_eq!(
            failed.message,
            "networksetup -listallnetworkservices exited with 5: bad key"
        );
        assert!(failed.is_unchanged);
    }

    #[tokio::test]
    async fn only_what_the_app_may_have_set_is_found_where_it_would_be_turned_off() {
        let manual = |enabled: &str, server: &str, port: u16| {
            format!("Enabled: {enabled}\nServer: {server}\nPort: {port}\nAuthenticated Proxy Enabled: 0\n")
        };
        let auto = |enabled: &str, url: &str| format!("URL: {url}\nEnabled: {enabled}\n");
        let ours = "http://127.0.0.1:5/flclash.pac?v=0";
        let mut fake = Fake::default().answers(
            "/usr/sbin/networksetup -listallnetworkservices",
            0,
            "An asterisk (*) denotes that a network service is disabled.\nWi-Fi\nLAN\nUSB\n",
        );
        for answer in [
            manual("No", "127.0.0.1", 7890),
            manual("Yes", "127.0.0.1", 7890),
            manual("Yes", "127.0.0.1", 7890),
            auto("No", ours),
            manual("Yes", "127.0.0.1", 8080),
            manual("Yes", "10.0.0.1", 7890),
            manual("No", "", 0),
            auto("Yes", ours),
            manual("No", "", 0),
            manual("No", "", 0),
            manual("No", "", 0),
            auto("Yes", "http://example.com/proxy.pac"),
        ] {
            fake = fake.answers(NETWORKSETUP, 0, &answer);
        }
        let found = found(&fake, 7890).await.unwrap();
        let found = found
            .iter()
            .map(|(port, off)| format!("{port} {}", off[0].args.join(" ")));
        let expected = [
            "7890 -setsecurewebproxystate Wi-Fi off",
            "7890 -setsocksfirewallproxystate Wi-Fi off",
            "5 -setautoproxystate LAN off",
        ];
        assert_eq!(found.collect::<Vec<_>>(), expected);
        let ran = lock(&fake.ran);
        assert_eq!(ran.len(), 13);
        assert!(ran.iter().all(|line| line.starts_with(NETWORKSETUP)));
    }

    #[test]
    fn a_clear_first_turns_off_what_leaves_programs_without_a_network() {
        let commands = stop_commands(&["Wi-Fi".into(), "LAN".into()]);
        let args = commands.iter().map(|command| command.args[..2].join(" "));
        let expected = [
            "-setwebproxystate Wi-Fi",
            "-setsecurewebproxystate Wi-Fi",
            "-setsocksfirewallproxystate Wi-Fi",
            "-setwebproxystate LAN",
            "-setsecurewebproxystate LAN",
            "-setsocksfirewallproxystate LAN",
            "-setautoproxystate Wi-Fi",
            "-setproxybypassdomains Wi-Fi",
            "-setautoproxystate LAN",
            "-setproxybypassdomains LAN",
        ];
        assert_eq!(args.collect::<Vec<_>>(), expected);
    }

    #[test]
    fn filters_the_service_list_header_disabled_services_and_blanks() {
        let services = parse_network_services(
            "An asterisk (*) denotes that a network service is disabled.\n\
             Wi-Fi\n\
             *Thunderbolt Bridge\n\
             USB 10/100/1000 LAN\n\n",
        );
        assert_eq!(services, ["Wi-Fi", "USB 10/100/1000 LAN"]);
    }

    #[test]
    fn passes_bypass_domains_as_separate_arguments() {
        let command = bypass_command("Wi-Fi", &["localhost".into(), "*.lan".into()]);
        assert_eq!(
            command.args,
            ["-setproxybypassdomains", "Wi-Fi", "localhost", "*.lan"]
        );
    }

    #[test]
    fn leaves_out_the_wininet_local_entry() {
        let command = bypass_command("Wi-Fi", &["<local>".into(), "*.lan".into()]);
        assert_eq!(command.args, ["-setproxybypassdomains", "Wi-Fi", "*.lan"]);
        assert_eq!(
            bypass_command("Wi-Fi", &["<local>".into()]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn uses_empty_when_clearing_bypass_domains() {
        assert_eq!(
            bypass_command("Wi-Fi", &[]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn configures_values_before_enabling_proxy_states() {
        let flags: Vec<_> = manual_commands("Wi-Fi", 7890, &[])
            .into_iter()
            .map(|command| command.args[0].clone())
            .collect();
        assert_eq!(
            flags,
            [
                "-setautoproxystate",
                "-setwebproxy",
                "-setsecurewebproxy",
                "-setsocksfirewallproxy",
                "-setproxybypassdomains",
                "-setwebproxystate",
                "-setsecurewebproxystate",
                "-setsocksfirewallproxystate",
            ]
        );
    }

    #[test]
    fn turns_the_manual_proxies_off_before_pointing_at_the_pac_url() {
        let target = Target::Pac {
            url: "http://127.0.0.1:5/flclash.pac?v=0".into(),
        };
        let args: Vec<Vec<String>> = start_commands("Wi-Fi", &target)
            .into_iter()
            .map(|command| command.args)
            .collect();
        assert_eq!(
            args,
            [
                vec!["-setwebproxystate", "Wi-Fi", "off"],
                vec!["-setsecurewebproxystate", "Wi-Fi", "off"],
                vec!["-setsocksfirewallproxystate", "Wi-Fi", "off"],
                vec![
                    "-setautoproxyurl",
                    "Wi-Fi",
                    "http://127.0.0.1:5/flclash.pac?v=0"
                ],
                vec!["-setautoproxystate", "Wi-Fi", "on"],
            ]
        );
    }
}

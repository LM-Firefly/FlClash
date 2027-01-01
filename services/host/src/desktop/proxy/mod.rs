#[cfg(any(target_os = "linux", target_os = "macos", test))]
mod command;
#[cfg(any(target_os = "linux", all(test, unix)))]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
mod linux;
#[cfg(any(target_os = "macos", test))]
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
mod macos;
mod pac;
#[cfg(windows)]
mod windows;
#[cfg(any(windows, test))]
mod wininet;

#[cfg(any(target_os = "linux", target_os = "macos"))]
use std::{io::ErrorKind, net::Ipv4Addr, time::Duration};

#[cfg(any(target_os = "linux", target_os = "macos"))]
use tokio::{net::TcpStream, time::timeout};

#[cfg(target_os = "macos")]
use super::network::location;
use super::network::NetworkService;
use super::Platform;
#[cfg(target_os = "macos")]
pub use macos::NETWORKSETUP;
#[cfg(windows)]
pub use windows::clear_stale;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProxySettings {
    pub port: u32,
    pub bypass_domain: Vec<String>,
    pub pac_script: Option<String>,
}

#[cfg(any(target_os = "linux", target_os = "macos", test))]
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct ProxyCommand {
    pub program: String,
    pub args: Vec<String>,
    pub optional: bool,
}

/// Why the system's proxy did not become what was asked, for the user to read.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProxyFailure {
    pub message: String,
    pub needs_admin: bool,
    /// False too when some of it may have been set.
    pub is_unchanged: bool,
}

impl ProxyFailure {
    pub fn unchanged(message: impl Into<String>) -> Self {
        Self {
            is_unchanged: true,
            ..message.into().into()
        }
    }
}

impl From<String> for ProxyFailure {
    fn from(message: String) -> Self {
        Self {
            message,
            needs_admin: false,
            is_unchanged: false,
        }
    }
}

const PROXY_HOST: &str = "127.0.0.1";

/// WinINet's entry for hosts without a dot, kept in a list that may come from
/// Windows; networksetup and the Linux settings would take it for a host.
#[cfg(any(target_os = "linux", target_os = "macos", test))]
fn without_wininet_local(bypass_domain: &[String]) -> Vec<&str> {
    bypass_domain
        .iter()
        .map(String::as_str)
        .filter(|domain| domain.trim() != "<local>")
        .collect()
}

const PAC_PATH: &str = "/flclash.pac";
const PAC_PORT_PLACEHOLDER: &str = "%mixed-port%";

/// Of a PAC script this app serves.
fn local_pac_port(url: &str) -> Option<u16> {
    let rest = url
        .strip_prefix("http://")?
        .strip_prefix(PROXY_HOST)?
        .strip_prefix(':')?;
    let (port, path) = rest.split_at(rest.find('/')?);
    let path = path.split_once('?').map_or(path, |(path, _)| path);
    (path == PAC_PATH).then(|| parse_port(port)).flatten()
}

fn parse_port(digits: &str) -> Option<u16> {
    if digits.is_empty() || digits.len() > 5 || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    digits.parse::<u16>().ok().filter(|port| *port != 0)
}

/// What the system proxy points at: the mixed port itself, or a PAC script
/// served from this process.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Target<'a> {
    Manual {
        port: u16,
        bypass_domain: &'a [String],
    },
    Pac {
        url: String,
    },
}

fn target(proxy: &ProxySettings) -> Option<Target<'_>> {
    let port = u16::try_from(proxy.port).ok().filter(|&port| port != 0)?;
    Some(match &proxy.pac_script {
        None => Target::Manual {
            port,
            bypass_domain: &proxy.bypass_domain,
        },
        Some(script) => {
            let script = script.replace(PAC_PORT_PLACEHOLDER, &port.to_string());
            Target::Pac {
                url: pac::serve(script)?,
            }
        }
    })
}

#[cfg(not(target_os = "linux"))]
fn unusable() -> ProxyFailure {
    ProxyFailure::unchanged("its port or PAC script cannot be used")
}

#[cfg(windows)]
pub(super) async fn set(
    platform: &impl Platform,
    mut proxy: ProxySettings,
    _: Option<NetworkService>,
) -> Result<Vec<NetworkService>, ProxyFailure> {
    if proxy.pac_script.is_none() {
        let (entries, skipped) = wininet::bypass_list(&proxy.bypass_domain);
        for entry in skipped {
            platform.log(&format!("the system proxy leaves out the bypass {entry}"));
        }
        proxy.bypass_domain = entries;
    }
    native(move || Ok(windows::start(&target(&proxy).ok_or_else(unusable)?)?)).await?;
    Ok(vec![])
}

#[cfg(windows)]
pub(super) async fn clear(_: &impl Platform) -> Result<(), ProxyFailure> {
    native(|| Ok(windows::stop()?)).await
}

#[cfg(windows)]
pub(super) async fn clear_unserved(_: &impl Platform, port: u16) -> Result<(), ProxyFailure> {
    native(move || Ok(windows::clear_unserved(Some(port))?)).await
}

#[cfg(windows)]
async fn native(
    change: impl FnOnce() -> Result<(), ProxyFailure> + Send + 'static,
) -> Result<(), ProxyFailure> {
    match tokio::task::spawn_blocking(change).await {
        Ok(changed) => changed,
        Err(error) => Err(error.to_string().into()),
    }
}

#[cfg(target_os = "macos")]
pub(super) async fn set(
    platform: &impl Platform,
    proxy: ProxySettings,
    only: Option<NetworkService>,
) -> Result<Vec<NetworkService>, ProxyFailure> {
    let location = location().unwrap_or_default();
    let mut names = macos::network_services(platform).await?;
    if let Some(only) = only {
        names.retain(|name| *name == only.name && location == only.location);
    }
    let services = names.iter().map(|name| NetworkService {
        location: location.clone(),
        name: name.clone(),
    });
    let services = services.collect();
    let plan = move || target(&proxy).map(|target| macos::start_plan(&names, &target));
    let plan = tokio::task::spawn_blocking(plan).await.ok().flatten();
    macos::start(platform, plan.ok_or_else(unusable)?).await?;
    Ok(services)
}

#[cfg(target_os = "macos")]
pub(super) async fn clear(platform: &impl Platform) -> Result<(), ProxyFailure> {
    macos::stop(platform).await
}

#[cfg(target_os = "macos")]
pub(super) async fn clear_unserved(
    platform: &impl Platform,
    port: u16,
) -> Result<(), ProxyFailure> {
    let commands = unserved(macos::found(platform, port).await?).await;
    macos::change(platform, vec![commands], false).await
}

#[cfg(target_os = "linux")]
pub(super) async fn set(
    platform: &impl Platform,
    proxy: ProxySettings,
    _: Option<NetworkService>,
) -> Result<Vec<NetworkService>, ProxyFailure> {
    let plan = move || target(&proxy).and_then(|target| linux::start_plan(&target));
    command::run_until_failure(platform, planned(plan).await?).await?;
    Ok(vec![])
}

#[cfg(target_os = "linux")]
pub(super) async fn clear(platform: &impl Platform) -> Result<(), ProxyFailure> {
    Ok(command::run_every(platform, planned(linux::stop_plan).await?).await?)
}

#[cfg(target_os = "linux")]
pub(super) async fn clear_unserved(
    platform: &impl Platform,
    port: u16,
) -> Result<(), ProxyFailure> {
    let commands = unserved(linux::found(platform, port).await).await;
    Ok(command::run_every(platform, commands).await?)
}

/// What turns off each proxy the app may have set, with the port it leads to.
#[cfg(any(target_os = "linux", target_os = "macos", test))]
type Found = Vec<(u16, Vec<ProxyCommand>)>;

#[cfg(any(target_os = "linux", target_os = "macos"))]
async fn unserved(found: Found) -> Vec<ProxyCommand> {
    let mut commands = vec![];
    for (port, off) in found {
        let connected = TcpStream::connect((Ipv4Addr::LOCALHOST, port));
        let connected = timeout(Duration::from_secs(1), connected).await;
        // Whatever else keeps it from an answer, somebody may be there.
        if matches!(connected, Ok(Err(error)) if error.kind() == ErrorKind::ConnectionRefused) {
            commands.extend(off);
        }
    }
    commands
}

/// What `clear` does, for an app whose host was ended.
#[cfg(any(target_os = "linux", target_os = "macos"))]
pub fn clear_left() {
    #[cfg(target_os = "linux")]
    let commands = linux::stop_plan().unwrap_or_default();
    #[cfg(target_os = "macos")]
    let commands = macos::left_plan().unwrap_or_default();
    for command in commands {
        let mut program = std::process::Command::new(command.program);
        let _ = program.args(command.args).status();
    }
}

/// It looks for programs on every disk the path names.
#[cfg(target_os = "linux")]
async fn planned(
    plan: impl FnOnce() -> Option<Vec<ProxyCommand>> + Send + 'static,
) -> Result<Vec<ProxyCommand>, ProxyFailure> {
    let commands = tokio::task::spawn_blocking(plan).await.ok().flatten();
    commands.ok_or_else(|| ProxyFailure::unchanged("no proxy commands for this desktop"))
}

#[cfg(test)]
mod tests {
    use super::{local_pac_port, target, ProxySettings};

    #[cfg(any(target_os = "linux", target_os = "macos"))]
    #[tokio::test]
    async fn a_proxy_somebody_serves_is_left_on() {
        use super::{unserved, ProxyCommand};

        let bind = || std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = |listener: &std::net::TcpListener| listener.local_addr().unwrap().port();
        let (served, gone) = (bind(), bind());
        let off = |name: &str| vec![ProxyCommand::new(name, ["off"])];
        let found = vec![(port(&served), off("served")), (port(&gone), off("gone"))];
        drop(gone);
        assert_eq!(unserved(found).await, off("gone"));
    }

    #[test]
    fn reads_only_the_pac_urls_this_app_serves() {
        for (url, port) in [
            ("http://127.0.0.1:51234/flclash.pac?v=3", Some(51234)),
            ("http://127.0.0.1:51234/flclash.pac", Some(51234)),
            ("http://127.0.0.1:51234/proxy.pac", None),
            ("http://127.0.0.1:51234", None),
            ("http://10.0.0.1:51234/flclash.pac", None),
            ("https://127.0.0.1:51234/flclash.pac", None),
        ] {
            assert_eq!(local_pac_port(url), port, "{url}");
        }
    }

    #[cfg(target_os = "linux")]
    #[tokio::test]
    async fn a_desktop_without_commands_is_left_as_it_was() {
        let failure = super::planned(|| None).await.unwrap_err();
        assert!(failure.is_unchanged);
    }

    #[test]
    fn rejects_ports_outside_the_tcp_port_range() {
        let made = |port, script: Option<&str>| {
            let proxy = ProxySettings {
                port,
                bypass_domain: vec![],
                pac_script: script.map(str::to_owned),
            };
            target(&proxy).is_some()
        };
        assert!(!made(0, None));
        assert!(!made(65536, None));
        assert!(!made(0, Some("")));
        assert!(made(65535, None));
    }
}

mod authorization;
mod helper;
#[cfg(unix)]
mod launch;
mod lifecycle;
mod portable;
#[cfg(unix)]
mod privilege;
mod query;
mod run;
mod system;
#[cfg(target_os = "macos")]
mod system_proxy;
mod usage;

use std::collections::VecDeque;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use concord_common::sync::lock;
use tokio::io::{duplex, DuplexStream};
use tokio::sync::{mpsc, oneshot};

use super::autostart::LoginItem;
use super::hotkey::{HotKeyFailure, HotKeySpec};
use super::network::{NetworkService, NetworkState};
use super::platform::{Means, Output, Places, Platform, RootStep, Unix};
use super::proxy::{ProxyFailure, ProxySettings};
use super::tray::{TrayContent, TraySignal, TraySignalKind};
use super::wifi::WifiSsidPermission;
use crate::passwords::Password;

type Dialled = (DuplexStream, Option<u32>);

/// A desktop that does what a test tells it and notes what it is asked.
#[derive(Default)]
pub(crate) struct Fake {
    means: Option<Means>,
    /// Where a Core dials, once something listens.
    door: Mutex<Option<mpsc::UnboundedSender<Dialled>>>,
    /// Errors for the next times something is to listen; `WouldBlock` never
    /// answers.
    deaf: Mutex<VecDeque<io::ErrorKind>>,
    /// Whether the last listener was still there, each time one was opened.
    crowded: Mutex<Vec<bool>>,
    helper: Mutex<Option<mpsc::UnboundedSender<DuplexStream>>>,
    /// What each program answers in turn, by how its command line starts.
    programs: Mutex<Vec<(&'static str, Output)>>,
    pub ran: Mutex<Vec<String>>,
    password: Option<&'static str>,
    helper_installed: bool,
    pub elevates: bool,
    alive: bool,
    pub proxies: Arc<Mutex<Vec<String>>>,
    pub services: Mutex<Vec<NetworkService>>,
    /// The port each time one left behind was looked for, after this many changes.
    pub unserved: Mutex<Vec<(u16, usize)>>,
    /// How the next changes of it end, once each is told; then all succeed.
    pub changes: Mutex<VecDeque<oneshot::Receiver<Result<(), ProxyFailure>>>>,
    pub logged: Mutex<Vec<String>>,
    pub bound: Mutex<Vec<HotKeySpec>>,
    pub unbindable: Mutex<Vec<HotKeyFailure>>,
    pressed: Mutex<Option<Heard<u32>>>,
    pub tray: Mutex<Option<TrayContent>>,
    pub titles: Mutex<Vec<String>>,
    clicked: Mutex<Option<Heard<TraySignal>>>,
    screens: Mutex<Option<Heard<bool>>>,
    networks: Mutex<Option<Heard<NetworkState>>>,
    /// The name of the Wi-Fi, for a host that may read it.
    pub ssid: Mutex<Option<String>>,
    pub copied: Mutex<String>,
    pub login_item: Mutex<LoginItem>,
    /// How often that was written.
    pub registered: Mutex<usize>,
    pub yielded: Mutex<usize>,
    /// How often links were claimed.
    pub claimed: Arc<Mutex<usize>>,
    /// How often the app was started.
    pub started: Mutex<usize>,
    pub notified: Mutex<Vec<String>>,
    cannot_notify: bool,
    /// What the user's root store has, in DER.
    pub roots: Mutex<Vec<Vec<u8>>>,
    /// Has the user refuse every change of it.
    pub refuses_roots: bool,
}

type Heard<T> = Box<dyn Fn(T) + Send>;

impl Fake {
    pub fn without_notifications() -> Self {
        Fake {
            cannot_notify: true,
            ..Fake::default()
        }
    }

    pub fn press(&self, id: u32) {
        lock(&self.pressed).as_ref().unwrap()(id);
    }

    pub fn click(&self, item_id: u32) {
        let kind = TraySignalKind::ItemSelected;
        lock(&self.clicked).as_ref().unwrap()(TraySignal { kind, item_id });
    }

    pub fn is_watched(&self) -> bool {
        lock(&self.networks).is_some()
    }

    pub fn join(&self, network: NetworkState) {
        lock(&self.networks).as_ref().unwrap()(network);
    }

    #[cfg(target_os = "macos")]
    pub fn light(&self, seen: bool) {
        lock(&self.screens).as_ref().unwrap()(seen);
    }

    fn dial(&self, pid: u32) -> Option<DuplexStream> {
        let (ours, theirs) = duplex(1 << 16);
        let door = lock(&self.door).clone()?;
        door.send((theirs, Some(pid))).ok()?;
        Some(ours)
    }

    pub fn answers(self, program: &'static str, code: i32, stdout: &str) -> Self {
        let output = Output {
            code: Some(code),
            signal: None,
            stdout: stdout.into(),
            stderr: String::new(),
        };
        lock(&self.programs).push((program, output));
        self
    }

    pub fn ends(self, program: &'static str, code: Option<i32>, signal: Option<i32>) -> Self {
        let output = Output {
            code,
            signal,
            stdout: String::new(),
            stderr: "bad key\n".into(),
        };
        lock(&self.programs).push((program, output));
        self
    }

    #[cfg(target_os = "macos")]
    pub fn fails(self, program: &'static str, code: i32, stderr: &str) -> Self {
        let output = Output {
            code: Some(code),
            stderr: stderr.into(),
            ..Output::default()
        };
        lock(&self.programs).push((program, output));
        self
    }

    async fn change_proxy(&self, change: String) -> Result<(), ProxyFailure> {
        lock(&self.proxies).push(change);
        let end = lock(&self.changes).pop_front();
        match end {
            Some(end) => end.await.unwrap(),
            None => Ok(()),
        }
    }
}

impl Platform for Fake {
    type Stream = DuplexStream;
    type HelperStream = DuplexStream;
    type Listener = mpsc::UnboundedReceiver<Dialled>;

    async fn listen(&self, _: &str) -> io::Result<Self::Listener> {
        let deaf = lock(&self.deaf).pop_front();
        match deaf {
            Some(io::ErrorKind::WouldBlock) => return std::future::pending().await,
            Some(error) => return Err(error.into()),
            None => {}
        }
        let (door, peers) = mpsc::unbounded_channel();
        let last = lock(&self.door).replace(door);
        lock(&self.crowded).push(last.is_some_and(|last| !last.is_closed()));
        Ok(peers)
    }

    async fn accept(listener: &mut Self::Listener) -> io::Result<Dialled> {
        listener
            .recv()
            .await
            .ok_or_else(|| io::ErrorKind::BrokenPipe.into())
    }

    async fn dial_helper(&self) -> io::Result<DuplexStream> {
        let (ours, theirs) = duplex(1 << 16);
        let helper = lock(&self.helper).clone();
        let helper = helper.ok_or(io::ErrorKind::ConnectionRefused)?;
        helper
            .send(theirs)
            .map_err(|_| io::ErrorKind::ConnectionRefused)?;
        Ok(ours)
    }

    async fn run(
        &self,
        program: &str,
        arguments: &[&str],
        input: Option<&str>,
    ) -> io::Result<Output> {
        let line = [&[program], arguments].concat().join(" ");
        let mut programs = lock(&self.programs);
        let found = programs
            .iter()
            .position(|(start, _)| line.starts_with(start));
        let line = match input {
            Some(input) => format!("{line} < {}", input.trim_end()),
            None => line,
        };
        lock(&self.ran).push(line);
        found
            .map(|index| programs.remove(index).1)
            .ok_or_else(|| io::ErrorKind::NotFound.into())
    }

    async fn is_alive(&self, _: u32) -> bool {
        self.alive
    }

    fn means(&self) -> Means {
        self.means.unwrap_or(Means::Setuid(Unix::MacOs))
    }

    fn helper_installed(&self) -> bool {
        self.helper_installed
    }

    async fn services_starting(&self) -> bool {
        false
    }

    async fn install_windows_helper(&self) -> bool {
        false
    }

    async fn start_elevated(&self, program: PathBuf, arguments: String) -> bool {
        let program = program.file_name().unwrap_or_default().to_string_lossy();
        lock(&self.ran).push(format!("{program} {arguments}"));
        self.elevates
    }

    async fn root_store(&self, step: RootStep, certificate: Vec<u8>) -> io::Result<bool> {
        let mut roots = lock(&self.roots);
        match step {
            RootStep::Find => {}
            _ if self.refuses_roots => return Err(io::Error::other("refused")),
            RootStep::Add => roots.push(certificate.clone()),
            RootStep::Remove => roots.retain(|held| *held != certificate),
        }
        Ok(roots.contains(&certificate))
    }

    async fn ask_sudo_password(&self) -> Option<Password> {
        self.password.map(|password| password.to_owned().into())
    }

    fn watch_network(&self, heard: impl Fn(NetworkState) + Send + 'static) {
        *lock(&self.networks) = Some(Box::new(heard));
    }

    async fn ssid(&self, _: Option<String>) -> Result<Option<String>, String> {
        Ok(lock(&self.ssid).clone())
    }

    async fn wifi_permission(&self, asks: bool) -> WifiSsidPermission {
        match asks {
            true => WifiSsidPermission::Granted,
            false => WifiSsidPermission::Denied,
        }
    }

    async fn set_proxy(
        &self,
        proxy: ProxySettings,
        only: Option<NetworkService>,
    ) -> Result<Vec<NetworkService>, ProxyFailure> {
        let script = proxy.pac_script.map(|script| format!(" {script}"));
        let hosts = proxy.bypass_domain.join(",");
        let mut change = format!("{} [{hosts}]{}", proxy.port, script.unwrap_or_default());
        if let Some(service) = &only {
            change = format!("{change} on {}", service.name);
        }
        self.change_proxy(change).await?;
        Ok(only.map_or_else(|| lock(&self.services).clone(), |service| vec![service]))
    }

    async fn clear_proxy(&self) -> Result<(), ProxyFailure> {
        self.change_proxy("cleared".into()).await
    }

    async fn clear_unserved_proxy(&self, port: u16) -> Result<(), ProxyFailure> {
        let changes = lock(&self.proxies).len();
        lock(&self.unserved).push((port, changes));
        Ok(())
    }

    fn can_autostart(&self) -> bool {
        true
    }

    fn login_item(&self) -> LoginItem {
        *lock(&self.login_item)
    }

    fn repoint_autostart(&self) {
        *lock(&self.login_item) = LoginItem::On;
    }

    fn set_autostart(&self, enabled: bool) {
        *lock(&self.login_item) = match enabled {
            true => LoginItem::On,
            false => LoginItem::Absent,
        };
        *lock(&self.registered) += 1;
    }

    async fn claim_links(&self) -> io::Result<()> {
        *lock(&self.claimed) += 1;
        Ok(())
    }

    async fn set_hot_keys(
        &self,
        specs: Vec<HotKeySpec>,
        pressed: impl Fn(u32) + Send + 'static,
    ) -> Result<Vec<HotKeyFailure>, String> {
        *lock(&self.bound) = specs;
        *lock(&self.pressed) = Some(Box::new(pressed));
        Ok(lock(&self.unbindable).clone())
    }

    fn listen_tray(&self, heard: impl Fn(TraySignal) + Send + 'static) {
        *lock(&self.clicked) = Some(Box::new(heard));
    }

    async fn show_tray(&self, content: TrayContent) -> Result<(), String> {
        lock(&self.titles).push(content.title.clone());
        *lock(&self.tray) = Some(content);
        Ok(())
    }

    async fn set_tray_title(&self, title: String) {
        lock(&self.titles).push(title);
    }

    async fn open_tray_menu(&self) {}

    async fn hide_tray(&self) {
        *lock(&self.tray) = None;
    }

    async fn watch_screens(&self, heard: impl Fn(bool) + Send + 'static) {
        *lock(&self.screens) = Some(Box::new(heard));
    }

    async fn copy(&self, text: String) -> Result<(), String> {
        *lock(&self.copied) = text;
        Ok(())
    }

    fn log(&self, message: &str) {
        lock(&self.logged).push(message.to_owned());
    }

    fn yield_foreground(&self) {
        *lock(&self.yielded) += 1;
    }

    fn start_app(&self) {
        *lock(&self.started) += 1;
    }

    async fn notify(&self, text: String) -> Result<(), String> {
        if self.cannot_notify {
            return Err("there is nothing to show it".into());
        }
        lock(&self.notified).push(text);
        Ok(())
    }
}

pub(crate) fn places(home: &Path) -> Places {
    Places {
        app: home.join("the app"),
        core: home.join("It's a Core"),
        core_manifest: home.join("manifest.json"),
        packaged_helper: home.join("helper"),
        installed_helper: home.join("helper"),
    }
}

/// Under a paused clock this passes at once, after all that can run has run.
async fn quiet() {
    tokio::time::sleep(Duration::from_millis(1)).await;
}

fn shared<T>(value: T) -> Arc<T> {
    Arc::new(value)
}

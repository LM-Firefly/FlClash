use std::future::Future;
use std::io;
use std::path::PathBuf;
use std::sync::Arc;

use tokio::io::{AsyncRead, AsyncWrite};

use super::autostart::LoginItem;
use super::hotkey::{HotKeyFailure, HotKeySpec};
use super::network::{NetworkService, NetworkState};
use super::proxy::{ProxyFailure, ProxySettings};
use super::tray::{TrayContent, TraySignal};
use super::wifi::WifiSsidPermission;
use crate::passwords::Password;

#[derive(Clone, Debug)]
pub struct Places {
    /// The app's own program, which the system starts at login.
    pub app: PathBuf,
    pub core: PathBuf,
    pub core_manifest: PathBuf,
    pub packaged_helper: PathBuf,
    pub installed_helper: PathBuf,
}

#[derive(Clone, Debug, Default)]
pub struct Output {
    pub code: Option<i32>,
    /// Without a code, None when how it ended was told to another part of this
    /// process.
    pub signal: Option<i32>,
    pub stdout: String,
    pub stderr: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Means {
    Helper,
    Setuid(Unix),
    /// The Helper's Core would refuse the data directory, so the app starts it,
    /// and it has the rights the app has.
    Direct {
        elevated: bool,
    },
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Unix {
    MacOs,
    Linux,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RootStep {
    Find,
    Add,
    Remove,
}

pub(super) type Log = Arc<dyn Fn(&str) + Send + Sync>;

pub trait Platform: Send + Sync + 'static {
    type Stream: AsyncRead + AsyncWrite + Send + Unpin + 'static;
    type HelperStream: AsyncRead + AsyncWrite + Send + Unpin + 'static;
    type Listener: Send + 'static;

    /// Only this user and an administrator may connect, until it is dropped.
    fn listen(&self, address: &str) -> impl Future<Output = io::Result<Self::Listener>> + Send;

    /// The next peer and its process id. Dropping the future loses none.
    fn accept(
        listener: &mut Self::Listener,
    ) -> impl Future<Output = io::Result<(Self::Stream, Option<u32>)>> + Send;

    fn dial_helper(&self) -> impl Future<Output = io::Result<Self::HelperStream>> + Send;

    fn run(
        &self,
        program: &str,
        arguments: &[&str],
        input: Option<&str>,
    ) -> impl Future<Output = io::Result<Output>> + Send;

    /// False only once the system knows no such process.
    fn is_alive(&self, pid: u32) -> impl Future<Output = bool> + Send;

    fn means(&self) -> Means;

    fn helper_installed(&self) -> bool;

    fn services_starting(&self) -> impl Future<Output = bool> + Send;

    fn install_windows_helper(&self) -> impl Future<Output = bool> + Send;

    /// As an administrator, on Windows alone. False when it did not start, the
    /// user's refusal included.
    fn start_elevated(
        &self,
        program: PathBuf,
        arguments: String,
    ) -> impl Future<Output = bool> + Send;

    /// Answers whether the user's root store on Windows then has exactly this
    /// certificate, in DER. The system asks the user before it changes one.
    fn root_store(
        &self,
        step: RootStep,
        certificate: Vec<u8>,
    ) -> impl Future<Output = io::Result<bool>> + Send;

    fn ask_sudo_password(&self) -> impl Future<Output = Option<Password>> + Send;

    /// `heard` is told of the network at once, and of each change.
    fn watch_network(&self, heard: impl Fn(NetworkState) + Send + 'static);

    /// Of the Wi-Fi on `interface`, or the default one. None off Wi-Fi, and when
    /// the user withholds it.
    fn ssid(
        &self,
        interface: Option<String>,
    ) -> impl Future<Output = Result<Option<String>, String>> + Send;

    /// For the name of the Wi-Fi. One that `asks` waits for the user's answer.
    fn wifi_permission(&self, asks: bool) -> impl Future<Output = WifiSsidPermission> + Send;

    /// Tells the network services it was set for, on macOS: all, or `only` one.
    fn set_proxy(
        &self,
        proxy: ProxySettings,
        only: Option<NetworkService>,
    ) -> impl Future<Output = Result<Vec<NetworkService>, ProxyFailure>> + Send;

    /// Also takes away what someone else set.
    fn clear_proxy(&self) -> impl Future<Output = Result<(), ProxyFailure>> + Send;

    /// Takes away only a proxy at this port, or a PAC script of the app, that
    /// nobody serves: what a run left that could not end.
    fn clear_unserved_proxy(
        &self,
        port: u16,
    ) -> impl Future<Output = Result<(), ProxyFailure>> + Send;

    fn can_autostart(&self) -> bool;

    fn login_item(&self) -> LoginItem;

    /// Changes only what a `Stale` one starts.
    fn repoint_autostart(&self);

    fn set_autostart(&self, enabled: bool);

    /// Has the system open links of the app's schemes with it. The bundle on
    /// macOS says so by itself.
    fn claim_links(&self) -> impl Future<Output = io::Result<()>> + Send;

    /// In place of those before. `pressed` is given the id of one.
    fn set_hot_keys(
        &self,
        specs: Vec<HotKeySpec>,
        pressed: impl Fn(u32) + Send + 'static,
    ) -> impl Future<Output = Result<Vec<HotKeyFailure>, String>> + Send;

    fn listen_tray(&self, heard: impl Fn(TraySignal) + Send + 'static);

    fn show_tray(&self, content: TrayContent) -> impl Future<Output = Result<(), String>> + Send;

    fn set_tray_title(&self, title: String) -> impl Future<Output = ()> + Send;

    fn open_tray_menu(&self) -> impl Future<Output = ()> + Send;

    fn hide_tray(&self) -> impl Future<Output = ()> + Send;

    /// `heard` is told whether anyone sees the screens, at each change; never
    /// where the tray shows no speeds.
    fn watch_screens(
        &self,
        heard: impl Fn(bool) + Send + 'static,
    ) -> impl Future<Output = ()> + Send;

    fn copy(&self, text: String) -> impl Future<Output = Result<(), String>> + Send;

    fn log(&self, message: &str);

    /// Lets the app take the foreground, which the system gives to whom the user clicked.
    fn yield_foreground(&self);

    fn start_app(&self);

    /// Fails where no notification can be shown. A click on one is
    /// `TraySignalKind::IconActivated`.
    fn notify(&self, text: String) -> impl Future<Output = Result<(), String>> + Send;
}

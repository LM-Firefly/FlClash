#[cfg(unix)]
#[path = "unix.rs"]
mod own;
#[cfg(windows)]
#[path = "windows.rs"]
mod own;

use std::io;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use arboard::Clipboard;
use concord_common::sync::lock;
#[cfg(target_os = "macos")]
use door::resident::Bundle;
use interprocess::local_socket::tokio::{prelude::*, Listener, Stream};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWriteExt};
use tokio::process::Command;
use tokio::task::spawn_blocking;
use tokio::time::{sleep, timeout};

use super::autostart::{self, LoginItem};
use super::hotkey::{self, HotKeyFailure, HotKeySpec};
use super::launch::was_told_to_another;
#[cfg(not(target_os = "macos"))]
use super::links;
#[cfg(target_os = "macos")]
use super::main_thread::on_main;
use super::network::{self, NetworkService, NetworkState};
use super::platform::{Log, Means, Output, Places, Platform, RootStep};
use super::proxy::{self, ProxyFailure, ProxySettings};
use super::session::token;
use super::tray::{self, TrayContent, TraySignal};
use super::wifi::{self, WifiSsidPermission};
use crate::access;
use crate::passwords::{Password, Passwords};

/// Names the app, and what it registers with the system.
const APP: &str = "FlClash";
/// How long the last session on an address may take to give it up.
const FREE_WITHIN: Duration = Duration::from_secs(1);
const FREE_CHECKED_EVERY: Duration = Duration::from_millis(20);

/// The computer this runs on.
#[derive(Clone)]
pub struct System {
    means: Means,
    places: Places,
    log: Log,
    passwords: Passwords,
    /// Linux has what was copied only for as long as this is there.
    clipboard: Arc<Mutex<Option<Clipboard>>>,
    /// As it was when this started, for the app may be moved since.
    #[cfg(target_os = "macos")]
    bundle: Option<Bundle>,
}

/// What the build puts in `directory`, which the app starts from too.
pub fn places(directory: &Path, app: &Path) -> Places {
    let program = |name: &str| directory.join(format!("{name}{}", std::env::consts::EXE_SUFFIX));
    let packaged_helper = program(env!("HELPER_SERVICE_NAME"));
    Places {
        app: app.into(),
        core: program("FlClashCore"),
        core_manifest: directory.join("manifest.json"),
        installed_helper: own::installed_helper(&packaged_helper),
        packaged_helper,
    }
}

/// Where the Core is to dial, new each time. The Helper takes no other form.
pub fn address() -> String {
    own::address(&token())
}

impl System {
    pub fn new(
        places: Places,
        data: &Path,
        log: impl Fn(&str) + Send + Sync + 'static,
        passwords: Passwords,
    ) -> Self {
        System {
            means: own::means(&places, data),
            #[cfg(target_os = "macos")]
            bundle: Bundle::around(&places.app),
            places,
            log: Arc::new(log),
            passwords,
            clipboard: Arc::default(),
        }
    }
}

pub struct Door {
    listener: Listener,
    log: Log,
}

impl Platform for System {
    type Stream = Stream;
    type HelperStream = own::HelperStream;
    type Listener = Door;

    async fn listen(&self, address: &str) -> io::Result<Door> {
        let listening = async {
            loop {
                match access::listen(address) {
                    // Windows closes the last session's end in the background.
                    Err(error) if cfg!(windows) && is_denied(&error) => {
                        sleep(FREE_CHECKED_EVERY).await;
                    }
                    listener => return listener,
                }
            }
        };
        let listener = timeout(FREE_WITHIN, listening).await;
        Ok(Door {
            listener: listener.unwrap_or_else(|_| access::listen(address))?,
            log: self.log.clone(),
        })
    }

    async fn accept(door: &mut Door) -> io::Result<(Stream, Option<u32>)> {
        loop {
            let stream = door.listener.accept().await?;
            match access::admit(&stream) {
                Ok(pid) => return Ok((stream, pid)),
                Err(error) => (door.log)(&format!("a peer was turned away: {error}")),
            }
        }
    }

    async fn dial_helper(&self) -> io::Result<own::HelperStream> {
        own::dial_helper().await
    }

    async fn run(
        &self,
        program: &str,
        arguments: &[&str],
        input: Option<&str>,
    ) -> io::Result<Output> {
        let mut command = Command::new(program);
        #[cfg(target_os = "macos")]
        own::outlast_logout(&mut command);
        let mut child = command
            .args(arguments)
            .stdin(match input {
                Some(_) => Stdio::piped(),
                None => Stdio::null(),
            })
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()?;
        let (given, stdout, stderr) =
            (child.stdin.take(), child.stdout.take(), child.stderr.take());
        let giving = async move {
            if let (Some(mut pipe), Some(input)) = (given, input) {
                // One that needs no password may have ended before it reads it.
                let _ = pipe.write_all(input.as_bytes()).await;
            }
        };
        let ((), stdout, stderr, ended) =
            tokio::join!(giving, read(stdout), read(stderr), child.wait());
        let (code, signal) = match ended {
            Ok(status) => (status.code(), own::signal(status)),
            Err(error) if was_told_to_another(&error) => (None, None),
            Err(error) => return Err(error),
        };
        Ok(Output {
            code,
            signal,
            stdout: stdout?,
            stderr: stderr?,
        })
    }

    async fn is_alive(&self, pid: u32) -> bool {
        own::is_alive(self, pid).await
    }

    fn means(&self) -> Means {
        self.means
    }

    fn helper_installed(&self) -> bool {
        own::helper_installed(&self.places.installed_helper)
    }

    async fn services_starting(&self) -> bool {
        own::services_starting(self).await
    }

    async fn install_windows_helper(&self) -> bool {
        own::install_helper(self.places.packaged_helper.clone()).await
    }

    async fn start_elevated(&self, program: PathBuf, arguments: String) -> bool {
        own::start_elevated(program, arguments).await
    }

    #[cfg(windows)]
    async fn root_store(&self, step: RootStep, certificate: Vec<u8>) -> io::Result<bool> {
        let taken = spawn_blocking(move || super::trust::root_store::take(step, &certificate));
        taken.await?
    }

    #[cfg(not(windows))]
    async fn root_store(&self, _: RootStep, _: Vec<u8>) -> io::Result<bool> {
        Err(io::ErrorKind::Unsupported.into())
    }

    async fn ask_sudo_password(&self) -> Option<Password> {
        self.passwords.ask().await
    }

    fn watch_network(&self, heard: impl Fn(NetworkState) + Send + 'static) {
        network::listen(self.log.clone(), heard);
    }

    async fn ssid(&self, interface: Option<String>) -> Result<Option<String>, String> {
        wifi::ssid(interface).await
    }

    async fn wifi_permission(&self, asks: bool) -> WifiSsidPermission {
        match asks {
            true => wifi::request_permission().await,
            false => wifi::check_permission().await,
        }
    }

    async fn set_proxy(
        &self,
        settings: ProxySettings,
        only: Option<NetworkService>,
    ) -> Result<Vec<NetworkService>, ProxyFailure> {
        proxy::set(self, settings, only).await
    }

    async fn clear_proxy(&self) -> Result<(), ProxyFailure> {
        proxy::clear(self).await
    }

    async fn clear_unserved_proxy(&self, port: u16) -> Result<(), ProxyFailure> {
        proxy::clear_unserved(self, port).await
    }

    fn can_autostart(&self) -> bool {
        autostart::can_autostart()
    }

    fn login_item(&self) -> LoginItem {
        autostart::login_item(APP, &self.places.app.to_string_lossy())
    }

    fn repoint_autostart(&self) {
        autostart::repoint_autostart(APP, &self.places.app.to_string_lossy());
    }

    fn set_autostart(&self, enabled: bool) {
        autostart::set_autostart(APP, &self.places.app.to_string_lossy(), enabled);
    }

    #[cfg(target_os = "linux")]
    async fn claim_links(&self) -> io::Result<()> {
        links::linux::claim(self, APP, &self.places.app.to_string_lossy()).await
    }

    #[cfg(windows)]
    async fn claim_links(&self) -> io::Result<()> {
        let app = self.places.app.to_string_lossy().into_owned();
        spawn_blocking(move || links::windows::claim(&app)).await?
    }

    #[cfg(target_os = "macos")]
    async fn claim_links(&self) -> io::Result<()> {
        Ok(())
    }

    async fn set_hot_keys(
        &self,
        specs: Vec<HotKeySpec>,
        pressed: impl Fn(u32) + Send + 'static,
    ) -> Result<Vec<HotKeyFailure>, String> {
        let set = move || {
            hotkey::listen(pressed)?;
            hotkey::set_hot_keys(specs)
        };
        on_main(set).await?
    }

    fn listen_tray(&self, heard: impl Fn(TraySignal) + Send + 'static) {
        tray::listen(heard);
    }

    async fn show_tray(&self, content: TrayContent) -> Result<(), String> {
        on_main(|| tray::show(content)).await?
    }

    async fn set_tray_title(&self, title: String) {
        let _ = on_main(|| tray::set_title(title)).await;
    }

    async fn open_tray_menu(&self) {
        let _ = on_main(tray::open_menu).await;
    }

    async fn hide_tray(&self) {
        let _ = on_main(tray::hide).await;
    }

    #[cfg(target_os = "macos")]
    async fn watch_screens(&self, heard: impl Fn(bool) + Send + 'static) {
        let _ = on_main(|| super::screens::listen(heard)).await;
    }

    #[cfg(not(target_os = "macos"))]
    async fn watch_screens(&self, _: impl Fn(bool) + Send + 'static) {}

    async fn copy(&self, text: String) -> Result<(), String> {
        let held = self.clipboard.clone();
        let copied = spawn_blocking(move || {
            let mut held = lock(&held);
            let mut clipboard = held.take().map_or_else(Clipboard::new, Ok)?;
            clipboard.set_text(text)?;
            *held = Some(clipboard);
            Ok(())
        });
        let copied = copied.await.map_err(|error| error.to_string())?;
        copied.map_err(|error: arboard::Error| error.to_string())
    }

    fn log(&self, message: &str) {
        (self.log)(message);
    }

    #[cfg(windows)]
    fn yield_foreground(&self) {
        use windows_sys::Win32::UI::WindowsAndMessaging::{AllowSetForegroundWindow, ASFW_ANY};

        // SAFETY: it takes no pointer.
        unsafe { AllowSetForegroundWindow(ASFW_ANY) };
    }

    #[cfg(not(windows))]
    fn yield_foreground(&self) {}

    fn start_app(&self) {
        self.yield_foreground();
        #[cfg(not(target_os = "macos"))]
        let mut starting = Command::new(autostart::started(&self.places.app.to_string_lossy()));
        #[cfg(target_os = "macos")]
        let Some(mut starting) = self.bundle.as_ref().map(|bundle| bundle.opening()) else {
            return self.log("this is in no app that could be started");
        };
        #[cfg(target_os = "linux")]
        own::allow_huge_pages(&mut starting);
        let started = starting
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
        if let Err(error) = started {
            self.log(&format!("the app could not be started: {error}"));
        }
    }

    #[cfg(windows)]
    async fn notify(&self, text: String) -> Result<(), String> {
        on_main(move || tray::notify(APP, &text)).await?
    }

    #[cfg(unix)]
    async fn notify(&self, text: String) -> Result<(), String> {
        let shown = super::notification::show(APP, &text).await;
        shown.map_err(|error| error.to_string())
    }
}

/// Only macOS binds what it draws to the main thread.
#[cfg(not(target_os = "macos"))]
async fn on_main<T: Send + 'static>(
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<T, String> {
    let done = spawn_blocking(work).await;
    done.map_err(|error| error.to_string())
}

fn is_denied(error: &io::Error) -> bool {
    error.kind() == io::ErrorKind::PermissionDenied
}

async fn read(pipe: Option<impl AsyncRead + Unpin>) -> io::Result<String> {
    let mut bytes = vec![];
    if let Some(mut pipe) = pipe {
        pipe.read_to_end(&mut bytes).await?;
    }
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

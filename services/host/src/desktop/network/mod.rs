#[cfg_attr(not(windows), allow(dead_code))]
mod facts;
#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(any(target_os = "linux", test))]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
mod netlink;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
use linux as platform;
#[cfg(target_os = "macos")]
use macos as platform;
#[cfg(target_os = "macos")]
pub use macos::location;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
#[cfg(windows)]
use windows as platform;

use super::platform::Log;
use crate::on_demand::Kind;

/// What carries the traffic below any VPN.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Egress {
    pub kind: Kind,
    /// As the system names it to those that read its Wi-Fi; None for the default one.
    pub interface: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkState {
    pub wifi: bool,
    pub vpn: bool,
    /// None without a default route. The Core's own TUN never counts.
    pub egress: Option<Egress>,
    /// Names the desktop's default uplink, its gateway and its networks, and the sleep it was
    /// read after; `None` without a default route. Compared for equality only.
    pub uplink: Option<String>,
    /// The one with the default route, on macOS alone.
    pub service: Option<NetworkService>,
}

/// Has a proxy of its own.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkService {
    /// The network location, each with services of its own.
    pub location: String,
    pub name: String,
}

type Listener = Box<dyn Fn(NetworkState) + Send>;

/// One switch reaches the OS as a burst of interface, address and route
/// notifications. Kept short because a late report leaves the Core resolving
/// with the old network's DNS cache, while an extra one costs only a cache
/// clear: a staged Linux reconnect (link, DHCP, router advertisement) may
/// report once per stage.
const QUIET: Duration = Duration::from_millis(300);
const MAX_DELAY: Duration = Duration::from_secs(1);

enum Signal {
    Listen,
    Changed,
}

static LISTENER: Mutex<Option<Listener>> = Mutex::new(None);
static SIGNALS: OnceLock<Option<Sender<Signal>>> = OnceLock::new();

pub(super) fn listen(log: Log, listener: impl Fn(NetworkState) + Send + 'static) {
    if let Ok(mut current) = LISTENER.lock() {
        *current = Some(Box::new(listener));
    }
    if let Some(signals) = SIGNALS.get_or_init(|| start(log)) {
        #[cfg(windows)]
        platform::refresh();
        let _ = signals.send(Signal::Listen);
    }
}

#[derive(Clone)]
pub struct Notifier {
    signals: Sender<Signal>,
    log: Log,
}

impl Notifier {
    pub fn changed(&self) {
        let _ = self.signals.send(Signal::Changed);
    }

    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    fn stopped(&self, error: &std::io::Error) {
        (self.log)(&format!(
            "changes of the network are missed from now on: {error}"
        ));
    }
}

fn start(log: Log) -> Option<Sender<Signal>> {
    let (sender, receiver) = mpsc::channel();
    platform::watch(Notifier {
        signals: sender.clone(),
        log,
    });
    std::thread::Builder::new()
        .name("network-watch".to_owned())
        .spawn(move || run(receiver))
        .ok()?;
    Some(sender)
}

/// Pooled connections do not outlive a sleep, and the uplink can read the same after one.
struct Wakes {
    slept: Duration,
    count: u64,
}

impl Wakes {
    fn new(slept: Duration) -> Self {
        Self { slept, count: 0 }
    }

    fn stamp(&mut self, uplink: Option<String>, slept: Duration) -> Option<String> {
        if slept > self.slept + Duration::from_secs(1) {
            self.count += 1;
        }
        self.slept = slept;
        uplink.map(|uplink| format!("{} {uplink}", self.count))
    }
}

fn run(receiver: Receiver<Signal>) {
    let mut wakes = Wakes::new(platform::slept());
    while let Ok(signal) = receiver.recv() {
        if matches!(signal, Signal::Changed) && !settle(&receiver, QUIET, MAX_DELAY) {
            return;
        }
        let Some(mut state) = platform::state() else {
            continue;
        };
        state.uplink = wakes.stamp(state.uplink, platform::slept());
        if let Ok(listener) = LISTENER.lock() {
            if let Some(listener) = listener.as_ref() {
                listener(state);
            }
        }
    }
}

/// Waits until `quiet` passes without a signal, or `max` since the first one;
/// false once every sender is gone.
fn settle(receiver: &Receiver<Signal>, quiet: Duration, max: Duration) -> bool {
    let deadline = Instant::now() + max;
    loop {
        let wait = quiet.min(deadline.saturating_duration_since(Instant::now()));
        if wait.is_zero() {
            return true;
        }
        match receiver.recv_timeout(wait) {
            Ok(_) => {}
            Err(RecvTimeoutError::Timeout) => return true,
            Err(RecvTimeoutError::Disconnected) => return false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_same_uplink_after_a_sleep_is_another() {
        let uplink = || Some("en0".to_owned());
        let mut wakes = Wakes::new(Duration::from_secs(60));
        let awake = wakes.stamp(uplink(), Duration::from_secs(60));
        assert_eq!(wakes.stamp(uplink(), Duration::from_millis(60_400)), awake);

        let woken = wakes.stamp(uplink(), Duration::from_secs(3_600));
        assert_ne!(woken, awake);
        assert_eq!(wakes.stamp(uplink(), Duration::from_secs(3_600)), woken);
    }

    #[test]
    fn a_sleep_seen_without_an_uplink_still_marks_the_next_one() {
        let uplink = || Some("en0".to_owned());
        let mut wakes = Wakes::new(Duration::ZERO);
        let awake = wakes.stamp(uplink(), Duration::ZERO);

        assert_eq!(wakes.stamp(None, Duration::from_secs(30)), None);
        assert_ne!(wakes.stamp(uplink(), Duration::from_secs(30)), awake);
    }

    #[test]
    fn settles_once_the_burst_goes_quiet() {
        let (sender, receiver) = mpsc::channel();
        let started = Instant::now();
        let burst = std::thread::spawn(move || {
            for _ in 0..5 {
                sender.send(Signal::Changed).unwrap();
                std::thread::sleep(Duration::from_millis(20));
            }
            sender
        });
        assert!(settle(
            &receiver,
            Duration::from_millis(80),
            Duration::from_secs(5)
        ));
        let elapsed = started.elapsed();
        assert!(elapsed >= Duration::from_millis(160), "{elapsed:?}");
        drop(burst.join());
    }

    #[test]
    fn a_burst_that_never_stops_settles_at_the_cap() {
        let (sender, receiver) = mpsc::channel();
        let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let flag = stop.clone();
        let burst = std::thread::spawn(move || {
            while !flag.load(std::sync::atomic::Ordering::Relaxed) {
                let _ = sender.send(Signal::Changed);
                std::thread::sleep(Duration::from_millis(10));
            }
        });
        let started = Instant::now();
        assert!(settle(
            &receiver,
            Duration::from_millis(50),
            Duration::from_millis(200)
        ));
        assert!(started.elapsed() < Duration::from_millis(400));
        stop.store(true, std::sync::atomic::Ordering::Relaxed);
        burst.join().unwrap();
    }

    #[test]
    fn stops_when_the_watchers_are_gone() {
        let (sender, receiver) = mpsc::channel::<Signal>();
        drop(sender);
        assert!(!settle(
            &receiver,
            Duration::from_millis(50),
            Duration::from_secs(1)
        ));
    }
}

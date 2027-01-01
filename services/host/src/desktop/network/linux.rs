use std::fs;
use std::mem::{size_of, zeroed};
use std::path::Path;
use std::time::Duration;

use super::netlink::{dump_request, Tracker, RTM_GETADDR, RTM_GETLINK, RTM_GETROUTE};
use super::NetworkState;
use super::Notifier;
use crate::on_demand::Kind;

const ARPHRD_ETHER: &str = "1";
const ARPHRD_PPP: &str = "512";
const ARPHRD_NONE: &str = "65534";
const GROUPS: u32 = (libc::RTMGRP_LINK
    | libc::RTMGRP_IPV4_IFADDR
    | libc::RTMGRP_IPV6_IFADDR
    | libc::RTMGRP_IPV4_ROUTE
    | libc::RTMGRP_IPV6_ROUTE) as u32;

/// The interface the main table routes through by default. A Wi-Fi interface
/// there is Wi-Fi; a PPP, TUN or WireGuard one is a VPN. The Core's own TUN
/// routes from a table of its own and stays out of both.
pub fn state() -> Option<NetworkState> {
    let mut tracker = Tracker::default();
    Socket::open().ok()?.dump(&mut tracker).ok()?;
    Some(tracker.state(transport))
}

fn transport(interface: &str) -> (Kind, bool) {
    let device = Path::new("/sys/class/net").join(interface);
    let read = |name: &str| fs::read_to_string(device.join(name)).unwrap_or_default();
    let link = read("type");
    let is_tun = device.join("tun_flags").exists();
    let kind = if device.join("wireless").exists() || device.join("phy80211").exists() {
        Kind::Wifi
    } else if read("uevent").lines().any(|line| line == "DEVTYPE=wwan") {
        Kind::Cellular
    } else if link.trim() == ARPHRD_ETHER && !is_tun {
        Kind::Ethernet
    } else {
        Kind::Other
    };
    let vpn = matches!(link.trim(), ARPHRD_PPP | ARPHRD_NONE) || is_tun;
    (kind, vpn)
}

pub fn slept() -> Duration {
    let read = |clock| {
        // SAFETY: an all-zero timespec is valid and writable for the call.
        let time = unsafe {
            let mut time: libc::timespec = zeroed();
            libc::clock_gettime(clock, &mut time);
            time
        };
        Duration::new(time.tv_sec as u64, time.tv_nsec as u32)
    };
    read(libc::CLOCK_BOOTTIME).saturating_sub(read(libc::CLOCK_MONOTONIC))
}

pub fn watch(notifier: Notifier) {
    let mut socket = match Socket::open() {
        Ok(socket) => socket,
        Err(error) => return notifier.stopped(&error),
    };
    let _ = std::thread::Builder::new()
        .name("network-netlink".to_owned())
        .spawn(move || {
            while socket.follow(&notifier) {
                socket = match Socket::open() {
                    Ok(next) => next,
                    Err(error) => return notifier.stopped(&error),
                };
                notifier.changed();
            }
        });
}

struct Socket(libc::c_int);

impl Socket {
    fn open() -> std::io::Result<Self> {
        // SAFETY: plain socket calls on a zeroed sockaddr_nl.
        unsafe {
            let fd = libc::socket(
                libc::AF_NETLINK,
                libc::SOCK_RAW | libc::SOCK_CLOEXEC,
                libc::NETLINK_ROUTE,
            );
            if fd < 0 {
                return Err(std::io::Error::last_os_error());
            }
            let socket = Self(fd);
            let mut address: libc::sockaddr_nl = zeroed();
            address.nl_family = libc::AF_NETLINK as libc::sa_family_t;
            address.nl_groups = GROUPS;
            let bound = libc::bind(
                fd,
                (&address as *const libc::sockaddr_nl).cast(),
                size_of::<libc::sockaddr_nl>() as libc::socklen_t,
            );
            if bound < 0 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(socket)
        }
    }

    fn send(&self, message: &[u8]) -> bool {
        // SAFETY: `message` is a live buffer of its length.
        unsafe { libc::send(self.0, message.as_ptr().cast(), message.len(), 0) >= 0 }
    }

    fn receive<'a>(&self, buffer: &'a mut [u8]) -> Result<(&'a [u8], bool), i32> {
        // SAFETY: `buffer` is writable for its length, `source` for `length`.
        let (read, source) = unsafe {
            let mut source: libc::sockaddr_nl = zeroed();
            let mut length = size_of::<libc::sockaddr_nl>() as libc::socklen_t;
            let read = libc::recvfrom(
                self.0,
                buffer.as_mut_ptr().cast(),
                buffer.len(),
                0,
                (&mut source as *mut libc::sockaddr_nl).cast(),
                &mut length,
            );
            (read, source)
        };
        if read < 0 {
            return Err(last_error());
        }
        Ok((&buffer[..read as usize], source.nl_groups != 0))
    }

    fn dump(&self, tracker: &mut Tracker) -> Result<bool, i32> {
        let mut buffer = vec![0u8; 64 * 1024];
        let mut changed = false;
        for (sequence, kind) in [RTM_GETLINK, RTM_GETADDR, RTM_GETROUTE]
            .into_iter()
            .enumerate()
        {
            if !self.send(&dump_request(kind, sequence as u32 + 1)) {
                return Err(last_error());
            }
            loop {
                let (batch, multicast) = self.receive(&mut buffer)?;
                let applied = tracker.apply(batch);
                changed |= multicast && applied.changed;
                if applied.done {
                    break;
                }
            }
        }
        Ok(changed)
    }

    /// True once the kernel dropped messages, which leaves the tracker behind.
    fn follow(&self, notifier: &Notifier) -> bool {
        let mut tracker = Tracker::default();
        match self.dump(&mut tracker) {
            Ok(false) => {}
            Err(libc::ENOBUFS) => return true,
            Ok(true) | Err(_) => notifier.changed(),
        }
        let mut buffer = vec![0u8; 64 * 1024];
        loop {
            match self.receive(&mut buffer) {
                Ok((batch, _)) => {
                    if tracker.apply(batch).changed {
                        notifier.changed();
                    }
                }
                Err(libc::EINTR) => {}
                Err(error) => return error == libc::ENOBUFS,
            }
        }
    }
}

fn last_error() -> i32 {
    std::io::Error::last_os_error().raw_os_error().unwrap_or(0)
}

impl Drop for Socket {
    fn drop(&mut self) {
        // SAFETY: the descriptor is owned by this value.
        unsafe {
            libc::close(self.0);
        }
    }
}

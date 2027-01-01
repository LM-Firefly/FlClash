use std::collections::HashSet;
use std::net::{Ipv4Addr, Ipv6Addr};

use super::{parse_port, PROXY_HOST};

/// WinINet rejects the whole list over one bare IPv6 literal or one entry
/// with a path, so the system proxy is not set at all. Loopback needs no
/// entry: WinINet never proxies it.
pub fn bypass_list(bypass_domain: &[String]) -> (Vec<String>, Vec<String>) {
    let mut seen = HashSet::new();
    let (mut entries, mut skipped) = (Vec::new(), Vec::new());
    let separates = |c: char| c == ';' || c.is_whitespace();
    for entry in bypass_domain.iter().flat_map(|text| text.split(separates)) {
        let entry = entry.trim_end_matches('/');
        if entry.is_empty() {
            continue;
        }
        match understood(entry) {
            Ok(made) => entries.extend(made.into_iter().filter(|made| seen.insert(made.clone()))),
            Err(reason) => skipped.push(format!("{entry}: {reason}")),
        }
    }
    (entries, skipped)
}

fn understood(entry: &str) -> Result<Vec<String>, &'static str> {
    let host = entry.split_once("://").map_or(entry, |(_, host)| host);
    let range = entry.split_once('/').filter(|_| host.contains('/'));
    let Some((address, prefix)) = range else {
        return match entry {
            _ if is_bare_ipv6(entry) => Ok(vec![format!("[{entry}]")]),
            _ if entry.ends_with(':') => Err("no host"),
            _ => Ok(vec![entry.to_owned()]),
        };
    };
    if is_bare_ipv6(address.trim_matches(['[', ']'])) {
        return Err("Windows takes no IPv6 range");
    }
    match (address.parse::<Ipv4Addr>(), prefix.parse::<u32>()) {
        (Ok(_), Ok(0)) => Err("a range of every address"),
        (Ok(address), Ok(prefix @ 1..=32)) => Ok(wildcards(address, prefix)),
        _ => Err("neither a host nor an address range"),
    }
}

/// WinINet matches text, so a range becomes patterns, 128 at most.
fn wildcards(address: Ipv4Addr, prefix: u32) -> Vec<String> {
    let octets = prefix.div_ceil(8);
    let first = address.to_bits() & (u32::MAX << (32 - prefix));
    let pattern = |index: u32| {
        let address = Ipv4Addr::from_bits(first + (index << (32 - octets * 8)));
        let kept: Vec<String> = address.octets()[..octets as usize]
            .iter()
            .map(u8::to_string)
            .collect();
        let rest = if octets < 4 { ".*" } else { "" };
        kept.join(".") + rest
    };
    (0..1 << (octets * 8 - prefix)).map(pattern).collect()
}

fn is_bare_ipv6(entry: &str) -> bool {
    let address = entry.split_once('%').map_or(entry, |(address, _)| address);
    address.parse::<Ipv6Addr>().is_ok()
}

pub fn local_proxy_port(server: &str) -> Option<u16> {
    parse_port(server.strip_prefix(PROXY_HOST)?.strip_prefix(':')?)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn judged(values: &[&str]) -> (Vec<String>, Vec<String>) {
        let values: Vec<String> = values.iter().map(|v| v.to_string()).collect();
        bypass_list(&values)
    }

    fn list(values: &[&str]) -> String {
        judged(values).0.join(";")
    }

    fn matched(pattern: &str) -> (u64, u64) {
        let octets: Vec<u64> = pattern
            .trim_end_matches(".*")
            .split('.')
            .map(|octet| octet.parse().unwrap())
            .collect();
        let size = 1 << (32 - 8 * octets.len());
        let first = octets.iter().fold(0, |sum, octet| sum * 256 + octet) * size;
        (first, first + size)
    }

    #[test]
    fn a_range_becomes_patterns_for_its_addresses_and_no_other() {
        for address in ["100.100.100.100", "0.0.0.0", "255.255.255.255"] {
            let bits = u64::from(address.parse::<Ipv4Addr>().unwrap().to_bits());
            for prefix in 1..=32 {
                let (entries, skipped) = judged(&[&format!("{address}/{prefix}")]);
                assert!(skipped.is_empty() && entries.len() <= 128, "{prefix}");
                let size = 1 << (32 - prefix);
                let first = bits / size * size;
                let end = entries.iter().fold(first, |end, pattern| {
                    let (from, to) = matched(pattern);
                    assert_eq!(from, end, "{address}/{prefix} at {pattern}");
                    to
                });
                assert_eq!(end, first + size, "{address}/{prefix}");
            }
        }
        assert_eq!(list(&["100.64.0.0/15"]), "100.64.*;100.65.*");
    }

    #[test]
    fn leaves_out_only_the_entry_windows_cannot_take() {
        for entry in [
            "0.0.0.0/0",
            "fd00::/8",
            "[fd00::]/8",
            "fe80::%12/64",
            "10.0.0.0/33",
            "10.0.0.0/x",
            "10/8",
            "a.test/b",
            "http://a.test/b",
            "http://",
        ] {
            let (entries, skipped) = judged(&["first.test", entry, "last.test"]);
            assert_eq!(entries, ["first.test", "last.test"], "{entry}");
            assert_eq!(skipped.len(), 1, "{entry}");
            assert!(skipped[0].starts_with(entry.trim_end_matches('/')));
        }
    }

    #[test]
    fn judges_each_host_of_an_entry_that_names_several() {
        let (entries, skipped) = judged(&["a.test;100.64.0.0/16  fd00::/8\tb.test; ::1"]);
        assert_eq!(entries, ["a.test", "100.64.*", "b.test", "[::1]"]);
        assert_eq!(skipped.len(), 1);
    }

    #[test]
    fn keeps_the_intranet_token_only_where_listed() {
        assert_eq!(
            list(&["localhost", "<local>", "127.*", "<local>"]),
            "localhost;<local>;127.*"
        );
        assert_eq!(list(&["localhost"]), "localhost");
    }

    #[test]
    fn brackets_bare_ipv6_literals_and_drops_blank_entries() {
        assert_eq!(
            list(&[" ::1 ", "fe80::", "", "[fd00::1]", "*.lan", "fe80::1%eth0"]),
            "[::1];[fe80::];[fd00::1];*.lan;[fe80::1%eth0]"
        );
    }

    #[test]
    fn drops_trailing_slashes_that_fail_the_whole_list() {
        assert_eq!(
            list(&[
                "example.test/",
                "example.test",
                "nas//",
                "/",
                "http://a.test/"
            ]),
            "example.test;nas;http://a.test"
        );
    }

    #[test]
    fn reads_only_the_proxy_servers_this_app_writes() {
        assert_eq!(local_proxy_port("127.0.0.1:7890"), Some(7890));
        assert_eq!(local_proxy_port("127.0.0.1:65535"), Some(65535));
        assert_eq!(local_proxy_port("127.0.0.1:0"), None);
        assert_eq!(local_proxy_port("127.0.0.1:65536"), None);
        assert_eq!(local_proxy_port("127.0.0.1:"), None);
        assert_eq!(local_proxy_port("127.0.0.1:+80"), None);
        assert_eq!(local_proxy_port("http=127.0.0.1:7890"), None);
        assert_eq!(local_proxy_port("10.0.0.1:7890"), None);
    }
}

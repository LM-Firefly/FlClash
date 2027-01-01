use std::net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV6};

use serde::{Deserialize, Serialize};

use crate::rules::Kind;

const DNS_PORT: u16 = 53;

#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub(crate) struct Physical {
    pub id: Option<i64>,
    pub kind: Option<Kind>,
    #[serde(default)]
    pub interface: Option<String>,
    /// Its resolvers: socket addresses from iOS, bare ones from HarmonyOS.
    #[serde(default)]
    pub dns: Vec<String>,
    #[serde(default)]
    pub gateways: Vec<String>,
}

/// What only HarmonyOS tells the Core, empty where there is none.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Link {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub default_interface: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub gateway: Option<String>,
}

impl Link {
    pub fn of(network: Option<&Physical>) -> Self {
        let interface = network.and_then(|network| network.interface.clone());
        let gateways = network.map_or(&[][..], |network| &network.gateways);
        let gateway = gateways
            .iter()
            .filter_map(|text| text.parse::<Ipv4Addr>().ok())
            .find(|address| !address.is_unspecified());
        Self {
            default_interface: Some(interface.unwrap_or_default()),
            gateway: Some(gateway.map_or_else(String::new, |address| address.to_string())),
        }
    }

    fn since(self, last: &Self) -> Self {
        Self {
            default_interface: self
                .default_interface
                .filter(|name| last.default_interface.as_ref() != Some(name)),
            gateway: self
                .gateway
                .filter(|address| last.gateway.as_ref() != Some(address)),
        }
    }
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Update {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dns_servers: Option<Vec<String>>,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub interface_changed: bool,
    #[serde(flatten)]
    pub link: Link,
}

pub(crate) struct Reported {
    dns: Vec<String>,
    id: Option<i64>,
    is_lost: bool,
    link: Link,
}

impl Reported {
    pub fn new(dns: Vec<String>, id: Option<i64>, link: Link) -> Self {
        Self {
            dns,
            id,
            is_lost: false,
            link,
        }
    }

    /// Without `dns` the last told stay. Without `id` there is no network, and
    /// open connections do not outlive that, whichever network comes next.
    pub fn next(
        &mut self,
        dns: Option<Vec<String>>,
        id: Option<i64>,
        link: Link,
    ) -> Option<Update> {
        let dns_servers = dns.filter(|dns| *dns != self.dns);
        if let Some(dns) = &dns_servers {
            self.dns.clone_from(dns);
        }
        let another = |(last, id)| self.is_lost || last != id;
        let interface_changed = self.id.zip(id).is_some_and(another);
        self.is_lost = id.is_none();
        self.id = id.or(self.id);
        let last = std::mem::replace(&mut self.link, link.clone());
        let link = link.since(&last);
        let is_news = dns_servers.is_some() || interface_changed || link != Link::default();
        is_news.then_some(Update {
            dns_servers,
            interface_changed,
            link,
        })
    }
}

pub(crate) fn resolvers(
    physical: &Physical,
    tunnel: &[String],
    index_of: impl Fn(&str) -> Option<u32>,
) -> Vec<String> {
    let parse = |text: &str| text.parse::<IpAddr>().ok().map(|ip| ip.to_canonical());
    let tunnel: Vec<_> = tunnel.iter().filter_map(|own| parse(own)).collect();
    let mut servers = vec![];
    for text in &physical.dns {
        let (address, zone) = match text.split_once('%') {
            Some((address, zone)) => (address, Some(zone)),
            None => (text.as_str(), physical.interface.as_deref()),
        };
        let Some(address) = parse(address) else {
            continue;
        };
        if address.is_loopback()
            || address.is_unspecified()
            || address.is_multicast()
            || tunnel.contains(&address)
        {
            continue;
        }
        let server = match address {
            // Without the interface no socket connects to it.
            IpAddr::V6(address) if address.is_unicast_link_local() => zone
                .and_then(|zone| zone.parse().ok().or_else(|| index_of(zone)))
                .filter(|index| *index != 0)
                .map(|index| SocketAddrV6::new(address, DNS_PORT, 0, index).to_string()),
            address => Some(SocketAddr::new(address, DNS_PORT).to_string()),
        };
        servers.extend(server.filter(|server| !servers.contains(server)));
    }
    servers
}

pub(crate) fn outside(mut resolvers: Vec<String>, tunnel: &[String]) -> Option<Vec<String>> {
    let tunnel: Vec<_> = tunnel.iter().map(|address| resolver(address)).collect();
    resolvers.retain(|resolver| !tunnel.contains(resolver));
    (!resolvers.is_empty()).then_some(resolvers)
}

fn resolver(address: &str) -> String {
    if address.contains(':') {
        format!("[{address}]:53")
    } else {
        format!("{address}:53")
    }
}

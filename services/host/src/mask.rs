//! A profile without its secrets and its comments, with all else of its text as it is. In a node or
//! a listener only the fields known to hold no secret are shown, so one that is new is hidden.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt::Display;
use std::ops::Range;
use std::rc::Rc;

use concord_config::keys::{GROUP_T0, TOP};
use concord_config::read_document;
use granit_parser::{Event, Parser, ScalarStyle};
use query::short;
use serde_json::json;

/// Not bare, as YAML would read an alias.
const HIDDEN: &str = "\"***\"";

/// Beside `GROUP_T0`: what may be shown of a node, a listener, a provider of nodes, and the
/// sections that hold a secret.
pub(crate) const SHOWN: &str = "\
    accept-routes additional-prefix additional-suffix allowed-ips alpn alterid \
    authenticated-length bbr-profile brutal-opts cipher client-fingerprint \
    congestion-controller cwnd dialer-proxy disable-sni dns down ech-opts enable enabled \
    ephemeral exit-node exit-node-allow-lan-access fast-open fingerprint flow global-padding \
    grpc-opts h2-opts headers health-check heartbeat-interval hop-interval host hostname \
    http-opts inbound interface-name ip ip-version ipv6 listen max-connections max-streams \
    method min-streams mode mptcp mtu multiplexing network obfs-opts only-tcp override \
    packet-addr packet-encoding padding payload peers persistent-keepalive plugin \
    plugin-opts port port-range ports protocol proxy reality-opts reduce-rtt \
    remote-dns-resolve routing-mark rule server servername size-limit skip-cert-verify smux \
    sni ss-opts statistic tailscale tcp tfo tls transport udp udp-over-stream udp-over-tcp \
    udp-over-tcp-version udp-relay-mode up version ws-opts xhttp-opts xudp";

/// Of the sections the Core reads, those that are treated as a node is. So is one it does not
/// know, which may hold what nodes are made of.
const GUARDED: [&str; 10] = [
    "authentication",
    "listeners",
    "mesh",
    "mitm",
    "proxies",
    "secret",
    "ss-config",
    "tls",
    "tuic-server",
    "vmess-config",
];

/// In the name of a field that is hidden wherever it is.
const TELLTALE: [&str; 14] = [
    "api-key",
    "auth-key",
    "auth-str",
    "authentication",
    "authorization",
    "cookie",
    "credential",
    "passphrase",
    "passwd",
    "password",
    "private-key",
    "secret",
    "token",
    "uuid",
];

enum Node {
    Scalar(Range<usize>, String),
    List(Vec<Rc<Node>>),
    Map(Entries),
    Alias(Rc<Node>),
}

impl Node {
    fn meant(&self) -> &Node {
        match self {
            Node::Alias(node) => node.meant(),
            _ => self,
        }
    }

    fn text(&self) -> &str {
        match self.meant() {
            Node::Scalar(_, text) => text,
            _ => "",
        }
    }

    /// As the Core reads a key, which is without its case.
    fn key(&self) -> String {
        self.text().to_ascii_lowercase().replace('_', "-")
    }
}

type Entries = Vec<(Rc<Node>, Rc<Node>)>;

fn unreadable(why: impl Display) -> String {
    format!(
        "FlClash cannot read this profile, so it does not know what to hide in it ({why}). The \
         user can show all of it by turning on \"Trusted source\" in FlClash's MCP settings."
    )
}

enum Open {
    List(usize, Vec<Rc<Node>>),
    Map(usize, Entries, Option<Rc<Node>>),
}

fn tree(text: &str) -> Result<Entries, String> {
    // It refuses what is nested too deep or stands within itself.
    read_document(text.as_bytes()).map_err(unreadable)?;
    let mut open: Vec<Open> = vec![];
    let mut anchors = HashMap::<usize, Rc<Node>>::new();
    let mut root = None;
    let mut documents = 0;
    for event in Parser::new_from_str(text) {
        let (event, span) = event.map_err(|error| unreadable(error.info()))?;
        let (anchor, node) = match event {
            Event::DocumentStart(..) => {
                documents += 1;
                continue;
            }
            Event::Scalar(value, style, anchor, _) => {
                let mut range = span.byte_range().ok_or_else(|| unreadable("no position"))?;
                // At the end of the file that of an empty block has its first line, with a comment.
                let is_block = matches!(style, ScalarStyle::Literal | ScalarStyle::Folded);
                if is_block && value.trim().is_empty() {
                    range.start = range.end;
                }
                (anchor, Node::Scalar(range, value.into_owned()))
            }
            Event::Alias(anchor) => {
                let node = anchors.get(&anchor);
                let node = node.ok_or_else(|| unreadable("an alias stands for nothing"))?;
                (0, Node::Alias(node.clone()))
            }
            Event::SequenceStart(_, anchor, _) => {
                open.push(Open::List(anchor, vec![]));
                continue;
            }
            Event::MappingStart(_, anchor, _) => {
                open.push(Open::Map(anchor, vec![], None));
                continue;
            }
            Event::SequenceEnd | Event::MappingEnd => match open.pop() {
                Some(Open::List(anchor, items)) => (anchor, Node::List(items)),
                Some(Open::Map(anchor, entries, _)) => (anchor, Node::Map(entries)),
                None => return Err(unreadable("it ends too early")),
            },
            _ => continue,
        };
        let node = Rc::new(node);
        if anchor != 0 {
            anchors.insert(anchor, node.clone());
        }
        match open.last_mut() {
            None => root = Some(node),
            Some(Open::List(_, items)) => items.push(node),
            Some(Open::Map(_, entries, key)) => match key.take() {
                Some(key) => entries.push((key, node)),
                None => *key = Some(node),
            },
        }
    }
    match root.map(Rc::try_unwrap) {
        Some(Ok(Node::Map(root))) if documents == 1 => Ok(root),
        _ => Err(unreadable("it is not one YAML mapping")),
    }
}

type Shown = Option<String>;

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum How {
    Open,
    Hide(bool),
    Unknown,
    Known,
    /// As `<<`, for a node of maybe another type than what it brings.
    Merge,
}

struct Mask {
    /// By where each scalar starts: where it ends and what is shown of it.
    scalars: BTreeMap<usize, (usize, Shown)>,
    known: HashSet<&'static str>,
    followed: HashSet<(*const Node, How)>,
}

fn link(text: &str) -> String {
    let Some((scheme, rest)) = text.split_once("://") else {
        return text.to_owned();
    };
    let place = rest.strip_suffix("/dns-query");
    if place.is_some_and(|place| !place.contains(['/', '?', '@', '#'])) {
        return text.to_owned();
    }
    let is_part = |c: char| c.is_ascii_alphanumeric() || "+-.".contains(c);
    match scheme.trim_start().chars().all(is_part) {
        true => {
            let ends = |c: char| c.is_whitespace() || "\"<>`".contains(c);
            let rest = rest.trim_end().replace(ends, "_");
            short(&format!("{scheme}://{rest}"))
        }
        false => short(text),
    }
}

impl Mask {
    fn is_new(&mut self, node: &Rc<Node>, how: How) -> bool {
        self.followed.insert((Rc::as_ptr(node), how))
    }

    fn hide(&mut self, node: &Node, with_keys: bool) {
        match node {
            Node::Scalar(range, text) if !range.is_empty() && !text.is_empty() => {
                let hidden = (range.end, Some(HIDDEN.to_owned()));
                self.scalars.insert(range.start, hidden);
            }
            Node::Scalar(..) => {}
            Node::List(items) => items.iter().for_each(|item| self.hide(item, with_keys)),
            Node::Map(entries) => {
                for (key, value) in entries {
                    match with_keys {
                        true => self.hide(key, true),
                        false => self.show(key),
                    }
                    self.hide_field(key, value, with_keys);
                }
            }
            Node::Alias(node) if self.is_new(node, How::Hide(with_keys)) => {
                self.hide(node, with_keys);
            }
            Node::Alias(_) => {}
        }
    }

    fn hide_field(&mut self, key: &Node, value: &Node, with_keys: bool) {
        let is_users = key.key() == "users" && !matches!(value.meant(), Node::List(_));
        self.hide(value, with_keys || is_users);
    }

    fn show(&mut self, node: &Node) {
        if let Node::Scalar(range, text) = node.meant() {
            if range.is_empty() {
                return;
            }
            let shown = link(text);
            let shown = (shown != *text).then(|| json!(shown).to_string());
            let entry = self.scalars.entry(range.start);
            entry.or_insert((range.end, shown));
        }
    }

    fn open(&mut self, node: &Node) {
        match node {
            Node::Scalar(..) => self.show(node),
            Node::Alias(node) if self.is_new(node, How::Open) => self.open(node),
            Node::Alias(_) => {}
            Node::List(items) => items.iter().for_each(|item| self.open(item)),
            Node::Map(entries) => {
                for (key, value) in entries {
                    self.show(key);
                    let name = key.key();
                    if ["header", "headers"].contains(&name.as_str()) {
                        self.headers(value);
                    } else if TELLTALE.iter().any(|word| name.contains(word)) {
                        self.hide(value, true);
                    } else {
                        self.open(value);
                    }
                }
            }
        }
    }

    fn guarded(&mut self, node: &Node, how: How) {
        match node {
            Node::Scalar(..) if how != How::Known => self.hide(node, true),
            Node::Scalar(..) => self.show(node),
            Node::Alias(node) if self.is_new(node, how) => self.guarded(node, how),
            Node::Alias(_) => {}
            Node::List(items) => items.iter().for_each(|item| self.guarded(item, how)),
            Node::Map(entries) => {
                let kind = entries.iter().find(|(key, _)| key.text() == "type");
                let kind = kind.map_or("", |(_, value)| value.text());
                let is_sure = how != How::Merge && ["ssr", "hysteria2"].contains(&kind);
                for (key, value) in entries {
                    self.show(key);
                    let name = key.key();
                    match name.as_str() {
                        "header" | "headers" => self.headers(value),
                        // The one of Hysteria is a password.
                        "obfs" if is_sure => self.show(value),
                        "<<" => self.guarded(value, How::Merge),
                        name if self.known.contains(name) => {
                            self.guarded(value, How::Known);
                        }
                        _ => self.hide_field(key, value, false),
                    }
                }
            }
        }
    }

    fn headers(&mut self, node: &Node) {
        let Node::Map(entries) = node.meant() else {
            return self.hide(node, true);
        };
        for (key, value) in entries {
            self.show(key);
            match key.key() == "host" {
                true => self.guarded(value, How::Known),
                false => self.hide(value, true),
            }
        }
    }

    fn section(&mut self, key: &Node, value: &Node) {
        self.show(key);
        let name = key.key();
        if name == "proxies" {
            self.guarded(value, How::Known);
        } else if name == "proxy-providers" {
            let Node::Map(providers) = value.meant() else {
                return self.guarded(value, How::Unknown);
            };
            for (name, provider) in providers {
                self.show(name);
                self.guarded(provider, How::Unknown);
            }
        } else if GUARDED.contains(&name.as_str()) || TOP.of(&name).is_none() {
            self.guarded(value, How::Unknown);
        } else {
            self.open(value);
        }
    }
}

/// The text between two scalars without its comments, any of which may hold a secret.
fn between(gap: &str, shown: &mut String) {
    for line in gap.split_inclusive('\n') {
        let Some((before, comment)) = line.split_once('#') else {
            shown.push_str(line);
            continue;
        };
        shown.push_str(before);
        shown.push('#');
        shown.push_str(&comment[comment.trim_end_matches(['\r', '\n']).len()..]);
    }
}

pub(crate) fn masked(text: &str) -> Result<String, String> {
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    let root = tree(text)?;
    let mut mask = Mask {
        scalars: BTreeMap::new(),
        known: SHOWN.split(' ').chain(GROUP_T0.iter().copied()).collect(),
        followed: HashSet::new(),
    };
    for (key, value) in &root {
        mask.section(key, value);
    }
    let mut shown = String::with_capacity(text.len());
    let mut at = 0;
    for (start, (end, instead)) in &mask.scalars {
        between(&text[at..*start], &mut shown);
        let own = &text[*start..*end];
        match instead {
            Some(instead) => {
                shown.push_str(instead);
                // A block of text ends with its last line.
                shown.push_str(&own[own.trim_end().len()..]);
            }
            None => shown.push_str(own),
        }
        at = *end;
    }
    between(&text[at..], &mut shown);
    Ok(shown)
}

/// Each top-level key, with where it starts and where the next does.
#[cfg_attr(all(queried, not(test)), expect(dead_code, reason = "it reads one"))]
pub(crate) fn sections(text: &str) -> Result<Vec<(String, usize, usize)>, String> {
    let root = tree(text)?;
    let keys = root.iter().filter_map(|(key, _)| match &**key {
        Node::Scalar(range, text) => Some((text.clone(), range.start)),
        _ => None,
    });
    let keys: Vec<_> = keys.collect();
    let ends = keys.iter().skip(1).map(|(_, start)| *start);
    let ends: Vec<_> = ends.chain([text.len()]).collect();
    let sections = keys.into_iter().zip(ends);
    Ok(sections
        .map(|((name, start), end)| (name, start, end))
        .collect())
}

pub(crate) fn section<'a>(text: &'a str, name: &str) -> Result<&'a str, String> {
    let body = text.strip_prefix('\u{feff}').unwrap_or(text);
    let root = tree(body)?;
    let mut keys = root.iter().filter_map(|(key, _)| match &**key {
        Node::Scalar(range, text) => Some((range.start, text.as_str())),
        _ => None,
    });
    let Some((start, _)) = keys.find(|(_, key)| *key == name) else {
        let all = root.iter().map(|(key, _)| key.text());
        let all = all.collect::<Vec<_>>().join(", ");
        return Err(format!("There is no {name} in it. It has: {all}"));
    };
    let end = keys.next().map_or(body.len(), |(next, _)| next);
    Ok(&body[start..end])
}

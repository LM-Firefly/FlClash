use percent_encoding::percent_decode_str;
use quick_xml::escape::resolve_predefined_entity;
use quick_xml::events::Event;
use quick_xml::name::{Namespace, ResolveResult};
use quick_xml::NsReader;
use url::Url;

use super::names::http_date;

#[derive(Default)]
pub(super) struct Entry {
    pub path: Vec<String>,
    pub is_directory: bool,
    pub size: Option<u64>,
    pub modified: Option<i64>,
}

/// None for what is not an answer to one. `base` is what its links go by.
pub(super) fn entries(text: &[u8], base: &Url) -> Option<Vec<Entry>> {
    let mut reader = NsReader::from_reader(text);
    let mut entries: Vec<Entry> = vec![];
    let mut is_answer = false;
    let mut said = String::new();
    loop {
        let (namespace, event) = reader.read_resolved_event().ok()?;
        let is_dav = matches!(namespace, ResolveResult::Bound(Namespace(b"DAV:")));
        match event {
            Event::Start(tag) | Event::Empty(tag) if is_dav => {
                said.clear();
                match tag.local_name().as_ref() {
                    b"multistatus" => is_answer = true,
                    b"response" => entries.push(Entry::default()),
                    b"collection" => entries.last_mut()?.is_directory = true,
                    _ => {}
                }
            }
            Event::Text(text) => said.push_str(&text.decode().ok()?),
            Event::CData(text) => said.push_str(&text.decode().ok()?),
            Event::GeneralRef(name) => match name.resolve_char_ref().ok()? {
                Some(char) => said.push(char),
                None => said.push_str(resolve_predefined_entity(&name.decode().ok()?)?),
            },
            Event::End(tag) if is_dav => {
                let (Some(entry), said) = (entries.last_mut(), said.trim()) else {
                    continue;
                };
                match tag.local_name().as_ref() {
                    // Some properties hold a link of their own, all after it.
                    b"href" if entry.path.is_empty() => entry.path = parts(&base.join(said).ok()?),
                    b"getcontentlength" => entry.size = said.parse().ok(),
                    b"getlastmodified" => entry.modified = http_date(said),
                    _ => {}
                }
            }
            Event::Eof => return is_answer.then_some(entries),
            _ => {}
        }
    }
}

pub(super) fn parts(url: &Url) -> Vec<String> {
    let parts = url.path().split('/').filter(|part| !part.is_empty());
    parts
        .map(|part| percent_decode_str(part).decode_utf8_lossy().into_owned())
        .collect()
}

/// What is right in the directory that was asked for, by name. Behind a proxy
/// its own path may be another than the one `asked`.
pub(super) fn children(entries: Vec<Entry>, asked: Vec<String>) -> Vec<(String, Entry)> {
    let directories = entries.iter().filter(|entry| entry.is_directory);
    let own = directories.min_by_key(|entry| entry.path.len());
    let own = own.map_or(asked, |entry| entry.path.clone());
    let children = entries.into_iter().filter_map(|entry| {
        let (name, parent) = entry.path.split_last()?;
        let name = (*parent == *own).then(|| name.clone())?;
        Some((name, entry))
    });
    children.collect()
}

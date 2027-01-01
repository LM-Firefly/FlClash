//! What the app left.

use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

use mcp::handed::{Given, Written, GIVEN, PROFILE};
use mcp::tools::{head, page, PAGE};
use serde_json::json;

const CHANGED: &str = "The profile has just changed. Read it again from its start.";

pub(super) fn read(directory: &Path) -> Option<Given> {
    let text = fs::read(directory.join(GIVEN)).ok()?;
    serde_json::from_slice(&text).ok()
}

/// A page of the file, which is never all in memory.
pub(super) fn read_profile(
    directory: &Path,
    section: Option<&str>,
    offset: u64,
) -> Result<Vec<String>, String> {
    let given = read(directory).ok_or("MCP is off")?;
    let unreadable = given.unreadable.unwrap_or_default();
    let Written {
        size,
        sections,
        version,
    } = given.file.ok_or(unreadable)?;
    let (start, end) = match section {
        None => (0, size),
        Some(name) => {
            let found = sections.iter().find(|(known, ..)| known == name);
            let (_, start, end) = found.ok_or_else(|| {
                let all: Vec<_> = sections.iter().map(|(name, ..)| name.as_str()).collect();
                format!("There is no {name} in it. It has: {}", all.join(", "))
            })?;
            (*start, *end)
        }
    };
    let rest = piece(directory, size, start.saturating_add(offset), end)?;
    let (page, next) = page(&rest, 0)?;
    let next = next.map(|next| offset + next as u64);
    let mut head = head(
        json!(given.profile.map(|profile| profile.name)),
        given.trusted,
        end - start,
        next,
    );
    if let Some(version) = version {
        head["version"] = version.into();
    }
    Ok(vec![head.to_string(), page.to_owned()])
}

/// From `at` to `end`, or to a little over a page.
fn piece(directory: &Path, size: u64, at: u64, end: u64) -> Result<String, String> {
    if at > end {
        return Err("offset is not one a next_offset gave".into());
    }
    let changed = |_| CHANGED.to_owned();
    let mut file = File::open(directory.join(PROFILE)).map_err(changed)?;
    if file.metadata().map_err(changed)?.len() != size {
        return Err(CHANGED.into());
    }
    file.seek(SeekFrom::Start(at)).map_err(changed)?;
    let wanted = (end - at).min(PAGE as u64 + 4);
    let mut bytes = Vec::with_capacity(wanted as usize);
    file.take(wanted).read_to_end(&mut bytes).map_err(changed)?;
    let is_last = at + wanted == end;
    let whole = match std::str::from_utf8(&bytes) {
        Err(error) if error.error_len().is_none() && !is_last => error.valid_up_to(),
        Err(_) => return Err(CHANGED.into()),
        Ok(text) => text.len(),
    };
    bytes.truncate(whole);
    String::from_utf8(bytes).map_err(|_| CHANGED.to_owned())
}

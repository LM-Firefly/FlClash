use std::collections::HashSet;

/// `TextInputLimits.name` in `lib/common/input_limits.dart`, in UTF-16 units.
const LONGEST: usize = 64;

/// `label`, or `fallback` for a blank one, numbered when it is taken.
pub(crate) fn unique(label: &str, fallback: &str, taken: &HashSet<String>) -> String {
    let given = [label, fallback].map(trim);
    let label = given.into_iter().find(|label| !label.is_empty());
    let label = trim(cut(label.unwrap_or_default(), LONGEST));
    if !taken.contains(label) {
        return label.to_owned();
    }
    let (stem, last) = numbered(label).unwrap_or((label, 0));
    (last + 1..)
        .map(|number| {
            let suffix = format!("({number})");
            format!("{}{suffix}", cut(stem, LONGEST - suffix.len()))
        })
        .find(|label| !taken.contains(label))
        .expect("a free number")
}

fn numbered(label: &str) -> Option<(&str, u64)> {
    let (stem, digits) = label.strip_suffix(')')?.rsplit_once('(')?;
    let counts = digits.bytes().all(|digit| digit.is_ascii_digit());
    let number = digits.parse().ok()?;
    (counts && digits.len() <= 9).then_some((stem, number))
}

fn cut(text: &str, units: usize) -> &str {
    let mut length = 0;
    let end = text.char_indices().find(|(_, char)| {
        length += char.len_utf16();
        length > units
    });
    end.map_or(text, |(index, _)| &text[..index])
}

/// Dart's `trim` also takes a byte order mark.
pub(crate) fn trim(text: &str) -> &str {
    text.trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}')
}

/// The host of a web address, as `String.webUri` finds it.
pub(crate) fn web_host(url: &str) -> Option<String> {
    let (scheme, rest) = url.split_once("://")?;
    if !["http", "https", "ftp"].contains(&scheme.to_ascii_lowercase().as_str()) {
        return None;
    }
    let authority = rest.split(['/', '?', '#']).next()?;
    let place = authority.rsplit('@').next()?;
    let host = match place.strip_prefix('[') {
        Some(address) => address.split(']').next()?.to_ascii_lowercase(),
        None => host_name(place.split(':').next()?)?,
    };
    (!host.is_empty()).then_some(host)
}

/// A name as Dart's `Uri` has it, in lower case and escaped where it must be.
fn host_name(text: &str) -> Option<String> {
    let mut name = String::new();
    let mut rest = text.as_bytes();
    while let [first, after @ ..] = rest {
        rest = after;
        let escaped = after.first_chunk().filter(|_| *first == b'%');
        let escaped = escaped.and_then(|digits: &[u8; 2]| {
            let digit = |at: usize| char::from(digits[at]).to_digit(16);
            u8::try_from(digit(0)? * 16 + digit(1)?).ok()
        });
        let byte = escaped.unwrap_or(*first);
        rest = &rest[if escaped.is_some() { 2 } else { 0 }..];
        let plain = byte.is_ascii_alphanumeric() || b"-._~".contains(&byte);
        if plain || escaped.is_none() && b"!$&'()*+,;=".contains(&byte) {
            name.push(byte.to_ascii_lowercase().into());
        } else if escaped.is_none() && b"[]".contains(&byte) {
            return None;
        } else {
            name += &format!("%{byte:02X}");
        }
    }
    Some(name)
}

#[cfg(test)]
mod tests {
    use super::{unique, web_host};

    #[test]
    fn a_taken_label_is_numbered_within_the_limit() {
        let taken = ["Home", "Home(1)", "Home(8)", &"长".repeat(64)];
        let taken = taken.map(str::to_owned).into();
        for (label, expected) in [
            (" Work ", "Work"),
            ("Home", "Home(2)"),
            ("Home(8)", "Home(9)"),
            ("Home(x)", "Home(x)"),
            ("", "example.org"),
        ] {
            assert_eq!(unique(label, "example.org", &taken), expected);
        }
        let long = unique(&"长".repeat(70), "", &taken);
        assert_eq!(long, format!("{}(1)", "长".repeat(61)));
        assert_eq!(unique(&"😀".repeat(40), "", &taken), "😀".repeat(32));
    }

    #[test]
    fn the_host_of_an_address() {
        for (url, host) in [
            (
                "https://Sub.Example.org:8443/a?b#c",
                Some("sub.example.org"),
            ),
            ("http://user:p@ss@example.org/x", Some("example.org")),
            ("ftp://[2001:DB8::1]:21/", Some("2001:db8::1")),
            (
                "https://Ä.%41%c3%a4%zz.Example",
                Some("%C3%84.a%C3%A4%25zz.example"),
            ),
            ("https://a[b", None),
            ("ss://example.org", None),
            ("https:///path", None),
            ("example.org", None),
        ] {
            assert_eq!(web_host(url).as_deref(), host, "{url}");
        }
    }
}

use std::iter::successors;

const DIGITS: &[u8; 62] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

/// The keys `Indexing.generateNKeys` in `test/drift/indexing.dart` hands out.
pub(crate) fn first_keys(count: usize) -> impl Iterator<Item = String> {
    successors(Some("a0".into()), |key: &String| step(key, true)).take(count)
}

const SMALLEST: &str = "A00000000000000000000000000";

/// The keys `Indexing.generateNKeysBetween` there hands out, or None when the
/// two given are not keys in order.
pub(crate) fn keys_between(
    low: Option<&str>,
    high: Option<&str>,
    count: usize,
) -> Option<Vec<String>> {
    let mut keys: Vec<String> = Vec::with_capacity(count);
    if high.is_none() {
        for _ in 0..count {
            let last = keys.last().map(String::as_str);
            let key = key_between(last.or(low), None)?;
            keys.push(key);
        }
    } else if low.is_none() {
        for _ in 0..count {
            let last = keys.last().map(String::as_str);
            let key = key_between(None, last.or(high))?;
            keys.push(key);
        }
        keys.reverse();
    } else if count > 0 {
        let middle = key_between(low, high)?;
        keys = keys_between(low, Some(&middle), count / 2)?;
        let rest = keys_between(Some(&middle), high, count - keys.len() - 1)?;
        keys.push(middle);
        keys.extend(rest);
    }
    Some(keys)
}

fn key_between(low: Option<&str>, high: Option<&str>) -> Option<String> {
    let (low, high) = match (low, high) {
        (None, None) => return Some("a0".into()),
        (None, Some(high)) => {
            let (integer, fraction) = split(high)?;
            return match fraction {
                _ if integer == SMALLEST => Some(joined(integer, &midpoint("", Some(fraction)))),
                "" => step(integer, false),
                _ => Some(integer.into()),
            };
        }
        (Some(low), None) => {
            let (integer, fraction) = split(low)?;
            let next = step(integer, true);
            return next.or_else(|| Some(joined(integer, &midpoint(fraction, None))));
        }
        (Some(low), Some(high)) => (split(low)?, split(high)?),
    };
    if low >= high {
        return None;
    }
    if low.0 == high.0 {
        return Some(joined(low.0, &midpoint(low.1, Some(high.1))));
    }
    let next = step(low.0, true)?;
    if (next.as_str(), "") < high {
        return Some(next);
    }
    Some(joined(low.0, &midpoint(low.1, None)))
}

fn joined(integer: &str, fraction: &str) -> String {
    format!("{integer}{fraction}")
}

/// A key's integer part, as long as its first letter says, and its fraction.
fn split(key: &str) -> Option<(&str, &str)> {
    let head = *key.as_bytes().first()?;
    let length = match head {
        b'a'..=b'z' => head - b'a' + 2,
        b'A'..=b'Z' => b'Z' - head + 2,
        _ => return None,
    };
    let valid = key.bytes().all(|byte| byte.is_ascii_alphanumeric());
    let (integer, fraction) = key.split_at_checked(length.into())?;
    let ends = key != SMALLEST && !fraction.ends_with('0');
    (valid && ends).then_some((integer, fraction))
}

fn step(integer: &str, up: bool) -> Option<String> {
    let (wrapped, turn) = if up { (b'0', b'z') } else { (b'z', b'0') };
    let mut key = integer.as_bytes().to_vec();
    for digit in key[1..].iter_mut().rev() {
        if *digit != turn {
            let index = place(*digit);
            *digit = DIGITS[if up { index + 1 } else { index - 1 }];
            return String::from_utf8(key).ok();
        }
        *digit = wrapped;
    }
    match (key[0], up) {
        (b'z', true) | (b'A', false) => return None,
        (b'Z', true) => key[0] = b'a',
        (b'a', false) => key[0] = b'Z',
        (head, _) => {
            key[0] = if up { head + 1 } else { head - 1 };
            if (head >= b'a') == up {
                key.push(wrapped);
            } else {
                key.pop();
            }
        }
    }
    String::from_utf8(key).ok()
}

fn place(digit: u8) -> usize {
    DIGITS.partition_point(|other| *other < digit)
}

/// The shortest fraction between two, of which `high` is absent for the end.
fn midpoint(low: &str, high: Option<&str>) -> String {
    if let Some(high) = high {
        let padded = low.bytes().chain(std::iter::repeat(b'0'));
        let same = padded.zip(high.bytes()).take_while(|(a, b)| a == b).count();
        if same > 0 {
            let rest = low.get(same..).unwrap_or_default();
            return joined(&high[..same], &midpoint(rest, Some(&high[same..])));
        }
    }
    let first = low.bytes().next().map_or(0, place);
    let end = high.and_then(|high| high.bytes().next());
    let end = end.map_or(DIGITS.len(), place);
    if end - first > 1 {
        return char::from(DIGITS[(first + end).div_ceil(2)]).into();
    }
    match high {
        Some(high) if high.len() > 1 => high[..1].into(),
        _ => {
            let rest = low.get(1..).unwrap_or_default();
            let digit = char::from(DIGITS[first]);
            joined(digit.encode_utf8(&mut [0; 4]), &midpoint(rest, None))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{first_keys, keys_between, DIGITS};

    #[test]
    fn keys_sort_in_the_order_they_are_handed_out() {
        let keys: Vec<_> = first_keys(4000).collect();
        assert_eq!(keys[..3], ["a0", "a1", "a2"]);
        assert_eq!(keys[61..64], ["az", "b00", "b01"]);
        assert_eq!(keys[62 + 62 * 62], "c000");
        assert!(keys.is_sorted());
    }

    fn counted(index: usize) -> String {
        let (mut rest, mut width, mut span) = (index, 1, DIGITS.len());
        while rest >= span {
            rest -= span;
            span *= DIGITS.len();
            width += 1;
        }
        let mut key = vec![b'0'; width + 1];
        key[0] = b'a' + (width - 1) as u8;
        for digit in key[1..].iter_mut().rev() {
            *digit = DIGITS[rest % DIGITS.len()];
            rest /= DIGITS.len();
        }
        String::from_utf8(key).unwrap()
    }

    #[test]
    fn the_first_keys_are_the_ones_earlier_versions_counted() {
        assert!(first_keys(5000).eq((0..5000).map(counted)));
    }

    /// `generateNKeysBetween` in Dart gave these.
    #[test]
    fn keys_between_two_are_the_ones_dart_hands_out() {
        let cases: serde_json::Value =
            serde_json::from_str(include_str!("../tests/order.json")).unwrap();
        for case in cases.as_array().unwrap() {
            let count = case["count"].as_u64().unwrap() as usize;
            let keys = keys_between(case["low"].as_str(), case["high"].as_str(), count);
            assert_eq!(serde_json::json!(keys), case["keys"], "{case}");
        }
    }
}

use crate::usage::day::date;

/// What every backup was called before there was more than one.
pub(super) const ONLY: &str = "backup.zip";
const START: &str = "FlClash_backup_";
const MONTHS: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];

pub(super) fn made_at(os: &str, seconds: i64) -> String {
    let (days, rest) = (seconds.div_euclid(86_400), seconds.rem_euclid(86_400));
    let (hour, minute, second) = (rest / 3600, rest / 60 % 60, rest % 60);
    let day = date(days);
    format!("{START}{os}_{day}T{hour:02}{minute:02}{second:02}Z.zip")
}

pub(super) fn parsed(name: &str) -> Option<(&str, i64)> {
    let (os, at) = name
        .strip_prefix(START)?
        .strip_suffix("Z.zip")?
        .rsplit_once('_')?;
    let (day, time) = at.split_once('T')?;
    if (day.len(), time.len()) != (8, 6) {
        return None;
    }
    let (day, time) = (day.parse::<u32>().ok()?, time.parse::<u32>().ok()?);
    let of = |number: u32| [number / 10_000, number / 100 % 100, number % 100].map(i64::from);
    let seconds = seconds(of(day), of(time));
    let is_known = os.bytes().all(|byte| byte.is_ascii_lowercase()) && !os.is_empty();
    (is_known && made_at(os, seconds) == name).then_some((os, seconds))
}

/// Of `Sun, 06 Nov 1994 08:49:37 GMT`, as HTTP writes a time.
pub(super) fn http_date(text: &str) -> Option<i64> {
    let number = |text: &str| text.parse::<u16>().ok().map(i64::from);
    let parts: Vec<_> = text.split_whitespace().collect();
    let [_, day, month, year, time, "GMT"] = parts[..] else {
        return None;
    };
    let month = MONTHS.iter().position(|name| *name == month)? as i64 + 1;
    let time: Vec<_> = time.split(':').map(number).collect::<Option<_>>()?;
    let day = [number(year)?, month, number(day)?];
    Some(seconds(day, time.try_into().ok()?))
}

fn seconds([year, month, day]: [i64; 3], [hour, minute, second]: [i64; 3]) -> i64 {
    let year = year - i64::from(month <= 2);
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let leaps = year.div_euclid(4) - year.div_euclid(100) + year.div_euclid(400);
    let days = year * 365 + leaps + of_year - 719_468;
    days * 86_400 + hour * 3600 + minute * 60 + second
}

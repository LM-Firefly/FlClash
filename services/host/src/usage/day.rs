/// The day, as `yyyymmdd`, and the hour in which a slot starts. The pages count
/// their days with Dart, so each system is asked the way the Dart VM asks it
/// (`runtime/vm/os_*.cc`), also after its time zone was changed.
pub(crate) fn local(millis: i64) -> (i64, i64) {
    let seconds = millis.div_euclid(1000);
    let local = seconds + offset(seconds).unwrap_or(0);
    let (days, rest) = (local.div_euclid(86_400), local.rem_euclid(86_400));
    (date(days), rest / 3600)
}

/// Of the days since 1970, in years that start in March.
pub(crate) fn date(days: i64) -> i64 {
    let days = days + 719_468;
    let era = days.div_euclid(146_097);
    let of_era = days.rem_euclid(146_097);
    let years = (of_era - of_era / 1460 + of_era / 36_524 - of_era / 146_096) / 365;
    let of_year = of_era - (365 * years + years / 4 - years / 100);
    let shifted = (5 * of_year + 2) / 153;
    let day = of_year - (153 * shifted + 2) / 5 + 1;
    let month = if shifted < 10 {
        shifted + 3
    } else {
        shifted - 9
    };
    let year = era * 400 + years + i64::from(month <= 2);
    year * 10_000 + month * 100 + day
}

#[cfg(unix)]
#[allow(clippy::unnecessary_cast, reason = "it is 32 bits wide on some")]
fn offset(seconds: i64) -> Option<i64> {
    let seconds = libc::time_t::try_from(seconds).ok()?;
    // SAFETY: a `tm` may be all zeros, and both pointers are to live values.
    let local = unsafe {
        let mut local = std::mem::zeroed();
        #[cfg(target_os = "linux")]
        libc::tzset();
        (!libc::localtime_r(&seconds, &mut local).is_null()).then_some(local)
    };
    local.map(|local| local.tm_gmtoff as i64)
}

#[cfg(windows)]
fn offset(seconds: i64) -> Option<i64> {
    use std::ffi::{c_int, c_long};

    use windows_sys::Win32::System::Time::{
        GetTimeZoneInformation, TIME_ZONE_ID_INVALID, TIME_ZONE_INFORMATION,
    };

    extern "C" {
        fn _tzset();
        fn _get_timezone(seconds: *mut c_long) -> c_int;
    }

    let summer = is_summer(seconds)?;
    let mut west: c_long = 0;
    let mut zone = TIME_ZONE_INFORMATION::default();
    // SAFETY: both are given a live value to write to.
    let known = unsafe {
        _tzset();
        _get_timezone(&mut west);
        GetTimeZoneInformation(&mut zone) != TIME_ZONE_ID_INVALID
    };
    let bias = if known { zone.DaylightBias } else { -60 };
    let bias = if summer { i64::from(bias) * 60 } else { 0 };
    Some(-i64::from(west) - bias)
}

#[cfg(windows)]
fn is_summer(seconds: i64) -> Option<bool> {
    use std::ptr::null;

    use windows_sys::Win32::Foundation::{FILETIME, SYSTEMTIME};
    use windows_sys::Win32::System::Time::{
        FileTimeToSystemTime, GetTimeZoneInformationForYear, SystemTimeToTzSpecificLocalTime,
        TIME_ZONE_INFORMATION,
    };

    const TICKS: i64 = 10_000_000;
    const FROM_1601: i64 = 11_644_473_600;

    let ticks = seconds.checked_add(FROM_1601)?.checked_mul(TICKS)? as u64;
    let file = FILETIME {
        dwLowDateTime: ticks as u32,
        dwHighDateTime: (ticks >> 32) as u32,
    };
    let (mut time, mut zone) = (SYSTEMTIME::default(), TIME_ZONE_INFORMATION::default());
    // SAFETY: both are given live values to read and to write to.
    unsafe {
        if FileTimeToSystemTime(&file, &mut time) == 0
            || GetTimeZoneInformationForYear(time.wYear, null(), &mut zone) == 0
        {
            return None;
        }
    }
    let hour = |zone: &TIME_ZONE_INFORMATION| {
        let mut local = SYSTEMTIME::default();
        // SAFETY: as above.
        let told = unsafe { SystemTimeToTzSpecificLocalTime(zone, &time, &mut local) };
        (told != 0).then_some(local.wHour)
    };
    let with = hour(&zone)?;
    zone.DaylightBias = 0;
    Some(with != hour(&zone)?)
}

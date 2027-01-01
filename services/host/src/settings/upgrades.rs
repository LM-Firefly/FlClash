//! One-off changes to stored settings, apart from the version number, which a
//! backup carries and an older app refuses when it is newer than its own.

use serde_json::{json, Value as Json};

use super::app::PRIMARY_COLORS;

pub(crate) const LATEST: i64 = STEPS.len() as i64;

const STEPS: [fn(&mut Json); 9] = [
    reset_colors,
    keep_glass_look,
    follow_system_colors,
    turn_off_sidebar_blur,
    fix_default_hosts,
    follow_default_color,
    adopt_bloom_card,
    follow_icon_color,
    drop_system_red,
];

pub(crate) fn run(settings: &mut Json, from: i64) {
    let done = usize::try_from(from).unwrap_or(0);
    for step in STEPS.iter().skip(done) {
        step(settings);
    }
}

const RED: i64 = 0xFFF4_4847;

fn theme(settings: &mut Json) -> &mut Json {
    &mut settings["themeProps"]
}

fn colors(theme: &Json) -> Vec<i64> {
    let colors = theme["primaryColors"].as_array().into_iter().flatten();
    colors.filter_map(Json::as_i64).collect()
}

fn distinct(colors: impl IntoIterator<Item = i64>) -> Vec<i64> {
    let mut found = vec![];
    for color in colors {
        if !found.contains(&color) {
            found.push(color);
        }
    }
    found
}

fn reset_colors(settings: &mut Json) {
    let theme = theme(settings);
    theme["primaryColor"] = RED.into();
    theme["primaryColors"] = serde_json::from_str(PRIMARY_COLORS).expect("a default is JSON");
    theme["colorStyle"] = "vivid".into();
}

/// The standard glass became the ultra tier when a lighter one joined it.
fn keep_glass_look(settings: &mut Json) {
    let glass = &mut theme(settings)["liquidGlass"];
    if *glass == "standard" {
        *glass = "ultra".into();
    }
}

fn recolor(settings: &mut Json, now: impl Fn(i64) -> i64) {
    let theme = theme(settings);
    if let Some(color) = theme["primaryColor"].as_i64() {
        theme["primaryColor"] = now(color).into();
    }
    theme["primaryColors"] = distinct(colors(theme).into_iter().map(now)).into();
}

fn follow_system_colors(settings: &mut Json) {
    recolor(settings, |color| match color {
        0xFFAF_52DE => 0xFFCB_30E0,
        0xFFFF_3B30 => 0xFFFF_383C,
        0xFFFF_9500 => 0xFFFF_8D28,
        color => color,
    });
}

/// Releases stored it on while its switch stayed hidden.
fn turn_off_sidebar_blur(settings: &mut Json) {
    theme(settings)["sidebarBlur"] = false.into();
}

/// Wrong former defaults, which stored lists keep as the user's own entries.
fn fix_default_hosts(settings: &mut Json) {
    let tens: Vec<_> = (0..10).map(|n| format!("172.2{n}.*")).collect();
    let tens: Vec<_> = tens.iter().map(String::as_str).collect();
    replace(
        &mut settings["networkProps"]["bypassDomain"],
        &[("172.2*", &tens)],
    );
    replace(
        &mut settings["patchClashConfig"]["dns"]["fake-ip-filter"],
        &[
            ("dns.msftnsci.com", &["dns.msftncsi.com"]),
            ("www.msftnsci.com", &["www.msftncsi.com"]),
        ],
    );
}

fn replace(hosts: &mut Json, former: &[(&str, &[&str])]) {
    let given = hosts.as_array().cloned().unwrap_or_default();
    let mut found: Vec<Json> = vec![];
    for host in &given {
        match former.iter().find(|(name, _)| host == name) {
            None => found.push(host.clone()),
            Some((_, now)) => {
                let missing = now.iter().map(|host| Json::from(*host));
                let missing = missing.filter(|host| !given.contains(host));
                for host in missing {
                    if !found.contains(&host) {
                        found.push(host);
                    }
                }
            }
        }
    }
    *hosts = found.into();
}

fn follow_default_color(settings: &mut Json) {
    const BLUE: i64 = 0xFF00_7AFF;
    const FORMER: [i64; 8] = [
        BLUE,
        0xFFCB_30E0,
        0xFFFF_2D55,
        SYSTEM_RED,
        0xFFFF_8D28,
        0xFFFF_CC00,
        0xFF34_C759,
        0xFF8E_8E93,
    ];
    let theme = theme(settings);
    let mut colors = colors(theme);
    if theme["primaryColor"] == BLUE && colors == FORMER {
        theme["primaryColor"] = RED.into();
    }
    if !colors.contains(&RED) {
        colors.insert(0, RED);
    }
    theme["primaryColors"] = colors.into();
}

/// The 0.9.6 pre-releases stored their default, classic, picked or not.
fn adopt_bloom_card(settings: &mut Json) {
    settings["appSettingProps"]["statusCardStyle"] = "bloom".into();
}

fn follow_icon_color(settings: &mut Json) {
    recolor(settings, |color| match color {
        0xFFF0_4D13 => RED,
        color => color,
    });
}

const SYSTEM_RED: i64 = 0xFFFF_383C;

fn drop_system_red(settings: &mut Json) {
    let theme = theme(settings);
    let picked = theme["primaryColor"] == SYSTEM_RED;
    let mut colors = distinct(colors(theme));
    colors.retain(|color| *color != SYSTEM_RED);
    if picked {
        theme["primaryColor"] = RED.into();
        if !colors.contains(&RED) {
            colors.insert(0, RED);
        }
    }
    theme["primaryColors"] = json!(colors);
}

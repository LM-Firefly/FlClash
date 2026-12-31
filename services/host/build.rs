use std::path::Path;
use std::{env, fs};

use serde_json::Value as Json;

const ARB: &str = "../../arb";

const HELPER_NAMES: &str = "../helper/names.txt";

const RUNNER: &str = "../../windows/runner";

/// The field in `engine/texts.rs`, and the key it has in the app's texts.
const TEXTS: [(&str, &str); 41] = [
    ("show", "show"),
    ("start", "start"),
    ("stop", "stop"),
    ("paused_on", "pausedOn"),
    ("keep_running", "keepRunning"),
    ("cellular", "cellularNetwork"),
    ("wired", "wiredNetwork"),
    ("other_wifi", "otherWifi"),
    ("suspended", "suspended"),
    ("speed_statistics", "speedStatistics"),
    ("monochrome_icon", "monochromeIcon"),
    ("rule", "rule"),
    ("global", "global"),
    ("direct", "direct"),
    ("tun", "tun"),
    ("system_proxy", "systemProxy"),
    ("auto_launch", "autoLaunch"),
    ("copy_env", "copyEnvVar"),
    ("exit", "exit"),
    ("view_all", "viewAllInApp"),
    ("delay_test", "actionDelayTest"),
    ("timed_out", "timeout"),
    ("delay_failed", "delayFailed"),
    ("developer_note", "developerNoSystemChanges"),
    ("start_failed", "initFailed"),
    ("core_stopped", "coreStopped"),
    ("pick_failed", "changeProxyFailedTip"),
    ("port_reset", "mixedPortReset"),
    ("proxy_failed", "systemProxyFailed"),
    ("settings_not_saved", "settingsNotSaved"),
    ("tun_failed", "tunStartFailed"),
    ("update_failed", "updateFailed"),
    ("config_not_applied", "configNotApplied"),
    ("download_failed", "mitmFetchOther"),
    ("stop_failed", "stopFailed"),
    ("action_failed", "actionFailed"),
    ("start_vpn", "startVpn"),
    ("stop_vpn", "stopVpn"),
    ("resumes_on_leave", "resumesOnLeave"),
    ("running", "running"),
    ("not_running", "notRunning"),
];

/// Windows shows them with a notification, and the tray as sharp as the app's.
fn name_program() {
    let icon = format!("{RUNNER}/resources/app_icon.ico");
    let manifest = format!("{RUNNER}/runner.exe.manifest");
    println!("cargo::rerun-if-changed={icon}");
    println!("cargo::rerun-if-changed={manifest}");
    let mut resource = winresource::WindowsResource::new();
    resource.set("FileDescription", "FlClash");
    resource.set("ProductName", "FlClash");
    resource.set_icon(&icon).set_manifest_file(&manifest);
    let named = resource.compile_for("FlClashHost");
    named.expect("the resource compiler of the Windows SDK");
}

/// Known as `desktop`: HarmonyOS is a Linux to Cargo, and is none. A `queried` host may have
/// clients without the app's pages, and one with an `extension` has the Core run in that.
fn name_desktop() {
    println!("cargo::rustc-check-cfg=cfg(desktop, extension, queried)");
    let target = |name| env::var(name).expect("cargo gives one");
    let is_ohos = target("CARGO_CFG_TARGET_ENV") == "ohos";
    let (desktop, extension) = match target("CARGO_CFG_TARGET_OS").as_str() {
        "windows" | "macos" => (true, false),
        "linux" => (!is_ohos, is_ohos),
        "ios" => (false, true),
        _ => (false, false),
    };
    if extension {
        println!("cargo::rustc-cfg=extension");
    }
    if desktop {
        println!("cargo::rustc-cfg=desktop");
    }
    if desktop || target("CARGO_CFG_TARGET_OS") == "android" {
        println!("cargo::rustc-cfg=queried");
    }
}

fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    name_desktop();
    println!("cargo::rerun-if-changed={ARB}");
    let environment = env::var("CARGO_CFG_TARGET_ENV");
    if cfg!(windows) && environment.as_deref() == Ok("msvc") {
        name_program();
    }
    println!("cargo::rerun-if-changed={HELPER_NAMES}");
    for name in fs::read_to_string(HELPER_NAMES)
        .expect("the Helper's names")
        .lines()
    {
        println!("cargo::rustc-env={name}");
    }
    let mut languages = vec![];
    for file in fs::read_dir(ARB).expect("the app's texts are there") {
        let path = file.expect("a readable directory").path();
        let name = path.file_stem().and_then(|name| name.to_str());
        let Some(language) = name.and_then(|name| name.strip_prefix("intl_")) else {
            continue;
        };
        println!("cargo::rerun-if-changed={}", path.display());
        let texts = fs::read_to_string(&path).expect("a readable file");
        let texts: Json = serde_json::from_str(&texts).expect("an arb file is JSON");
        let fields = TEXTS.map(|(field, key)| {
            let text = texts[key].as_str();
            let text = text.unwrap_or_else(|| panic!("{language} has no text {key}"));
            format!("{field}: {text:?}")
        });
        languages.push(format!("({language:?}, Texts {{ {} }})", fields.join(", ")));
    }
    languages.sort();
    let table = format!(
        "static LANGUAGES: &[(&str, Texts)] = &[{}];",
        languages.join(", ")
    );
    let out = env::var("OUT_DIR").expect("cargo gives one");
    fs::write(Path::new(&out).join("texts.rs"), table).expect("a writable directory");
}

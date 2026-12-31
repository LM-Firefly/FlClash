use std::env;

/// `desktop`, as `services/host/build.rs` has it.
fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rustc-check-cfg=cfg(desktop)");
    let target = |name| env::var(name).expect("cargo gives one");
    let desktop = match target("CARGO_CFG_TARGET_OS").as_str() {
        "windows" | "macos" => true,
        "linux" => target("CARGO_CFG_TARGET_ENV") != "ohos",
        _ => false,
    };
    if desktop {
        println!("cargo::rustc-cfg=desktop");
    }
}

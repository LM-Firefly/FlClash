use std::fs;

const PUBSPEC: &str = "../../pubspec.yaml";

/// The version of the app this is a part of.
fn main() {
    println!("cargo::rerun-if-changed={PUBSPEC}");
    let pubspec = fs::read_to_string(PUBSPEC).expect(PUBSPEC);
    let mut lines = pubspec.lines();
    let version = lines.find_map(|line| line.strip_prefix("version:"));
    let version = version.expect("a version").trim();
    let version = version.split_once('+').map_or(version, |(name, _)| name);
    println!("cargo::rustc-env=FLC_VERSION={version}");
}

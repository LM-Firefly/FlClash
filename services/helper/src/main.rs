#![cfg_attr(
    not(any(
        all(feature = "windows-service", target_os = "windows"),
        target_os = "linux"
    )),
    allow(dead_code)
)]

mod service;

#[cfg(all(feature = "windows-service", target_os = "windows"))]
pub fn main() -> anyhow::Result<()> {
    service::windows::main()
}

#[cfg(target_os = "linux")]
pub fn main() -> anyhow::Result<()> {
    service::linux::main()
}

#[cfg(not(any(
    all(feature = "windows-service", target_os = "windows"),
    target_os = "linux"
)))]
fn main() -> anyhow::Result<()> {
    anyhow::bail!("this build has no service to run")
}

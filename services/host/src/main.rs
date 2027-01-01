//! `FlClashHost`, which runs the host without the app.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(desktop)]
fn main() -> std::io::Result<()> {
    use std::io::Write;

    use host::resident;

    // Before any thread, as glibc may back the heap of each with a huge page.
    #[cfg(target_os = "linux")]
    concord_platform::disable_thp();
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    if std::env::args_os().any(|argument| argument == "--quit") {
        return runtime.block_on(resident::quit_own());
    }
    #[cfg(windows)]
    if std::env::args_os().any(|argument| argument == "--clear-stale-proxy") {
        std::process::exit(i32::from(!host::desktop::proxy::clear_stale()));
    }
    let serve = move || {
        let code = match runtime.block_on(resident::run()) {
            Ok(()) => 0,
            Err(refusal) => {
                let _ = write!(std::io::stdout(), "{}", refusal.reason);
                refusal.fault.map_or(1, |fault| fault as i32)
            }
        };
        std::process::exit(code)
    };
    #[cfg(target_os = "macos")]
    {
        std::thread::Builder::new()
            .name("host".into())
            .spawn(serve)?;
        host::desktop::main_loop::run();
        Ok(())
    }
    #[cfg(not(target_os = "macos"))]
    serve()
}

#[cfg(not(desktop))]
fn main() {}

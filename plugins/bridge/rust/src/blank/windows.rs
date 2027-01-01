//! The window opens in the page color: a child window over the Flutter view has
//! it until the view has a frame.

use std::cell::Cell;
use std::ptr::{null, null_mut};
use std::sync::atomic::Ordering;

use windows_sys::core::{w, PCWSTR};
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, WPARAM};
use windows_sys::Win32::Graphics::Gdi::{
    CreateSolidBrush, RedrawWindow, RDW_ERASE, RDW_INVALIDATE, RDW_UPDATENOW,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, GetParent, LoadCursorW, RegisterClassW,
    SetTimer, SetWindowPos, ShowWindow, HWND_TOP, IDC_ARROW, SWP_NOACTIVATE, SW_SHOWMAXIMIZED,
    SW_SHOWNORMAL, WM_CLOSE, WM_SHOWWINDOW, WM_SIZE, WM_TIMER, WNDCLASSW, WS_CHILD,
    WS_CLIPSIBLINGS, WS_VISIBLE,
};

use super::place_windows::{client_size, cloak, place, system_is_dark};
use super::{is_on, opening, IS_ON};
use crate::window::{hide_title_bar, prevents_close};

const CLASS: PCWSTR = w!("FLCLASH_BLANK");
const LATE_TIMER: usize = 1;
const SHOWS_WITHIN_MILLISECONDS: u32 = 3000;

thread_local! {
    static COVER: Cell<HWND> = const { Cell::new(null_mut()) };
}

#[no_mangle]
pub unsafe extern "C" fn flclash_blank_open(window: HWND) -> bool {
    let opening = opening::read(system_is_dark());
    let page = opening.page;
    let instance = GetModuleHandleW(null());
    let class = WNDCLASSW {
        lpfnWndProc: Some(on_message),
        hInstance: instance,
        hCursor: LoadCursorW(null_mut(), IDC_ARROW),
        hbrBackground: CreateSolidBrush(page >> 16 | page & 0xff00 | (page & 255) << 16),
        lpszClassName: CLASS,
        ..std::mem::zeroed()
    };
    RegisterClassW(&class);
    let style = WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS;
    let (name, menu, data) = (null(), null_mut(), null());
    let cover = CreateWindowExW(
        0, CLASS, name, style, 0, 0, 0, 0, window, menu, instance, data,
    );
    if cover.is_null() {
        return false;
    }
    hide_title_bar(window, opening.is_dark);
    place(window, &opening);
    COVER.set(cover);
    IS_ON.store(true, Ordering::Relaxed);
    SetTimer(cover, LATE_TIMER, SHOWS_WITHIN_MILLISECONDS, None);

    // Else its first composition may come before the first paint.
    cloak(window, true);
    ShowWindow(
        window,
        match opening.is_maximized {
            true => SW_SHOWMAXIMIZED,
            false => SW_SHOWNORMAL,
        },
    );
    flclash_blank_raise();
    let now = RDW_INVALIDATE | RDW_ERASE | RDW_UPDATENOW;
    RedrawWindow(cover, null(), null_mut(), now);
    cloak(window, false);
    true
}

#[no_mangle]
pub extern "C" fn flclash_blank_raise() {
    let cover = COVER.get();
    if !cover.is_null() {
        let (width, height) = client_size(unsafe { GetParent(cover) });
        unsafe { SetWindowPos(cover, HWND_TOP, 0, 0, width, height, SWP_NOACTIVATE) };
    }
}

#[no_mangle]
pub extern "C" fn flclash_blank_end() {
    let cover = COVER.replace(null_mut());
    if !cover.is_null() {
        unsafe { DestroyWindow(cover) };
    }
}

pub fn see(message: u32, wparam: WPARAM) {
    match message {
        WM_SIZE => flclash_blank_raise(),
        WM_SHOWWINDOW if wparam == 0 => flclash_blank_end(),
        // Until Dart answers there is nobody to ask, and the host goes on alone.
        WM_CLOSE if is_on() && !prevents_close() => std::process::exit(0),
        _ => (),
    }
}

unsafe extern "system" fn on_message(
    cover: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    if message == WM_TIMER {
        flclash_blank_end();
        return 0;
    }
    DefWindowProcW(cover, message, wparam, lparam)
}

#[cfg(test)]
mod tests {
    use std::time::{Duration, Instant};

    use windows_sys::Win32::UI::WindowsAndMessaging::{
        DispatchMessageW, PeekMessageW, PostMessageW, MSG, PM_REMOVE, WS_OVERLAPPEDWINDOW,
    };

    use super::*;
    use crate::window::{flclash_window_message, set_prevent_close};

    unsafe extern "system" fn on_runner_message(
        window: HWND,
        message: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        let mut result = 0;
        match flclash_window_message(window, message, wparam, lparam, &mut result) {
            true => result,
            false => DefWindowProcW(window, message, wparam, lparam),
        }
    }

    fn open() -> HWND {
        let name = w!("FLCLASH_BLANK_TEST");
        let (style, none, data) = (WS_OVERLAPPEDWINDOW, null_mut(), null());
        unsafe {
            RegisterClassW(&WNDCLASSW {
                lpfnWndProc: Some(on_runner_message),
                lpszClassName: name,
                ..std::mem::zeroed()
            });
            let window = CreateWindowExW(
                0,
                name,
                null(),
                style,
                0,
                0,
                900,
                700,
                none,
                none,
                none,
                data,
            );
            assert!(flclash_blank_open(window));
            window
        }
    }

    #[test]
    fn the_view_shows_without_a_frame() {
        open();
        assert!(!COVER.get().is_null());
        let (since, mut message) = (Instant::now(), MSG::default());
        while !COVER.get().is_null() {
            assert!(since.elapsed() < Duration::from_secs(10), "still covered");
            while unsafe { PeekMessageW(&mut message, null_mut(), 0, 0, PM_REMOVE) } != 0 {
                unsafe { DispatchMessageW(&message) };
            }
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    #[test]
    fn closing_it_ends_the_app_until_dart_answers() {
        const ANSWERS: &str = "BLANK_TEST_DART_ANSWERS";
        const WENT_ON: i32 = 7;
        if let Some(answers) = std::env::var_os(ANSWERS) {
            let window = open();
            set_prevent_close(answers == "yes").unwrap();
            unsafe { PostMessageW(window, WM_CLOSE, 0, 0) };
            let (since, mut message) = (Instant::now(), MSG::default());
            while since.elapsed() < Duration::from_secs(1) {
                while unsafe { PeekMessageW(&mut message, null_mut(), 0, 0, PM_REMOVE) } != 0 {
                    unsafe { DispatchMessageW(&message) };
                }
                std::thread::sleep(Duration::from_millis(1));
            }
            std::process::exit(WENT_ON);
        }
        for (answers, code) in [("no", 0), ("yes", WENT_ON)] {
            let name = "blank::windows::tests::closing_it_ends_the_app_until_dart_answers";
            let ended = std::process::Command::new(std::env::current_exe().unwrap())
                .args(["--exact", name])
                .env(ANSWERS, answers)
                .status()
                .unwrap();
            assert_eq!(ended.code(), Some(code), "Dart answers: {answers}");
        }
    }
}

use std::ptr::null_mut;

use windows_sys::core::{w, BOOL};
use windows_sys::Win32::Foundation::{HWND, POINT, RECT};
use windows_sys::Win32::Graphics::Dwm::{DwmSetWindowAttribute, DWMWA_CLOAK};
use windows_sys::Win32::System::Registry::{RegGetValueW, HKEY_CURRENT_USER, RRF_RT_REG_DWORD};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    GetClientRect, GetCursorPos, SWP_NOACTIVATE, SWP_NOZORDER,
};

use super::opening::{default_size, Opening};
use crate::api::window::WindowDisplay;
use crate::window::{display, dpi_scale, put, to_physical};

pub(super) fn client_size(window: HWND) -> (i32, i32) {
    let mut client = RECT::default();
    unsafe { GetClientRect(window, &mut client) };
    (client.right, client.bottom)
}

pub(super) fn cloak(window: HWND, value: bool) {
    let value = BOOL::from(value);
    unsafe { DwmSetWindowAttribute(window, DWMWA_CLOAK as u32, (&raw const value).cast(), 4) };
}

pub(super) fn system_is_dark() -> Option<bool> {
    let (mut light, mut size) = (0u32, 4);
    let path = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
    let (name, user) = (w!("AppsUseLightTheme"), HKEY_CURRENT_USER);
    let (kind, none, to) = (RRF_RT_REG_DWORD, null_mut(), (&raw mut light).cast());
    let failed = unsafe { RegGetValueW(user, path, name, kind, none, to, &mut size) };
    (failed == 0).then_some(light == 0)
}

/// `Window.init` in `lib/common/window.dart` alone tells if a kept place still does.
pub(super) fn place(window: HWND, opening: &Opening) {
    let mut cursor = POINT::default();
    unsafe { GetCursorPos(&mut cursor) };
    let displays = display::all(1.0);
    let has_cursor = |display: &&WindowDisplay| {
        let area = display.bounds;
        let (x, y) = (f64::from(cursor.x) - area.x, f64::from(cursor.y) - area.y);
        (0.0..area.width).contains(&x) && (0.0..area.height).contains(&y)
    };
    let Some(display) = displays.iter().find(has_cursor).or(displays.first()) else {
        return;
    };
    let (room, scale, own) = (display.work_area, display.scale_factor, dpi_scale(window));
    let fitted = || default_size((room.width / scale, room.height / scale));
    let (width, height) = opening.size.unwrap_or_else(fitted);
    let was = opening.scale.unwrap_or(own);
    let kept = opening.place.map(|(left, top)| (left * was, top * was));
    let (left, top) = kept.unwrap_or((
        room.x + (room.width - width * scale) / 2.0,
        room.y + (room.height - height * scale) / 2.0,
    ));
    put(
        window,
        (left.round() as i32, top.round() as i32),
        (to_physical(width, own), to_physical(height, own)),
        SWP_NOZORDER | SWP_NOACTIVATE,
    );
}

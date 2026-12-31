//! The window opens in the page color before the Flutter view is made. The view
//! shows once it has a frame: until then GTK's thread would wait for one.

use std::cell::Cell;
use std::ffi::{c_int, c_uint};
use std::ptr::null_mut;
use std::sync::atomic::Ordering;

use cairo_sys::cairo_t;
use gdk_sys::{GdkRGBA, GdkRectangle};
use glib_sys::{gboolean, gpointer, GFALSE, GTRUE};
use gtk_sys::{GtkWidget, GtkWindow};

use super::place_linux::{place, system_is_dark};
use super::{is_on, opening, IS_ON};
use crate::window::{connect, header_bar};

const DRAWN_WITHIN_MILLISECONDS: c_uint = 500;
const SHOWS_WITHIN_MILLISECONDS: c_uint = 3000;

thread_local! {
    static PAGE: Cell<GdkRGBA> = const {
        Cell::new(GdkRGBA { red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0 })
    };
    static IS_DRAWN: Cell<bool> = const { Cell::new(false) };
    static AREA: Cell<*mut GtkWidget> = const { Cell::new(null_mut()) };
    static VIEW: Cell<*mut GtkWidget> = const { Cell::new(null_mut()) };
}

#[no_mangle]
pub unsafe extern "C" fn flclash_blank_open(
    window: *mut GtkWindow,
    page: *mut GdkRGBA,
) -> *mut GtkWidget {
    let opening = opening::read(system_is_dark());
    let part = |by: u32| f64::from(opening.page >> by & 255) / 255.0;
    *page = GdkRGBA {
        red: part(16),
        green: part(8),
        blue: part(0),
        alpha: 1.0,
    };
    PAGE.set(*page);
    let bar = header_bar(window);
    match bar.is_null() {
        true => gtk_sys::gtk_window_set_decorated(window, GFALSE),
        false => gtk_sys::gtk_widget_hide(bar),
    }
    place(window, &opening);
    let area = gtk_sys::gtk_drawing_area_new();
    let overlay = gtk_sys::gtk_overlay_new();
    AREA.set(area);
    IS_ON.store(true, Ordering::Relaxed);
    gtk_sys::gtk_container_add(overlay.cast(), area);
    gtk_sys::gtk_container_add(window.cast(), overlay);
    connect(area.cast(), c"draw", on_draw as *const (), false);
    let close = c"delete-event";
    connect(window.cast(), close, on_delete as *const (), false);
    gtk_sys::gtk_widget_show_all(overlay);
    gtk_sys::gtk_widget_show(window.cast());
    wait_until_drawn();
    overlay
}

/// The view gets its size before a surface: the engine starts with that size.
#[no_mangle]
pub unsafe extern "C" fn flclash_blank_add(overlay: *mut GtkWidget, view: *mut GtkWidget) {
    let mut place = GdkRectangle {
        x: 0,
        y: 0,
        width: gtk_sys::gtk_widget_get_allocated_width(overlay),
        height: gtk_sys::gtk_widget_get_allocated_height(overlay),
    };
    gtk_sys::gtk_widget_show(view);
    gtk_sys::gtk_widget_size_allocate(view, &mut place);
    gtk_sys::gtk_widget_hide(view);
    gtk_sys::gtk_overlay_add_overlay(overlay.cast(), view);
    VIEW.set(view);
    let first = c"first-frame";
    connect(view.cast(), first, on_first_frame as *const (), false);
    glib_sys::g_timeout_add(SHOWS_WITHIN_MILLISECONDS, Some(on_late), null_mut());
}

unsafe fn reveal() {
    let (view, area) = (VIEW.replace(null_mut()), AREA.replace(null_mut()));
    if !view.is_null() {
        gtk_sys::gtk_widget_show(view);
        gtk_sys::gtk_widget_grab_focus(view);
        gtk_sys::gtk_widget_destroy(area);
    }
}

unsafe extern "C" fn on_first_frame(_: *mut GtkWidget, _: gpointer) {
    reveal();
}

unsafe extern "C" fn on_late(_: gpointer) -> gboolean {
    reveal();
    GFALSE
}

unsafe fn wait_until_drawn() {
    unsafe extern "C" fn on_late(_: gpointer) -> gboolean {
        IS_DRAWN.set(true);
        GTRUE
    }
    let late = glib_sys::g_timeout_add(DRAWN_WITHIN_MILLISECONDS, Some(on_late), null_mut());
    while !IS_DRAWN.get() {
        gtk_sys::gtk_main_iteration_do(GTRUE);
    }
    glib_sys::g_source_remove(late);
}

unsafe extern "C" fn on_draw(_: *mut GtkWidget, cairo: *mut cairo_t, _: gpointer) -> gboolean {
    let page = PAGE.get();
    cairo_sys::cairo_set_source_rgb(cairo, page.red, page.green, page.blue);
    cairo_sys::cairo_paint(cairo);
    IS_DRAWN.set(true);
    GFALSE
}

/// Until Dart answers there is nobody to ask, and the host goes on alone.
unsafe extern "C" fn on_delete(_: *mut GtkWidget, _: gpointer, _: gpointer) -> c_int {
    if is_on() && !crate::window::prevents_close() {
        std::process::exit(0);
    }
    GFALSE
}

/// Where there is no display this says nothing.
#[cfg(test)]
mod tests {
    use std::time::{Duration, Instant};

    use super::*;

    unsafe fn open() -> Option<*mut GtkWindow> {
        if gtk_sys::gtk_init_check(null_mut(), null_mut()) == GFALSE {
            return None;
        }
        glib_sys::g_main_context_acquire(glib_sys::g_main_context_default());
        let window = gtk_sys::gtk_window_new(gtk_sys::GTK_WINDOW_TOPLEVEL).cast();
        flclash_blank_open(window, &mut std::mem::zeroed());
        Some(window)
    }

    #[test]
    fn the_view_shows_without_a_frame() {
        const ALONE: &str = "BLANK_TEST_VIEW";
        if std::env::var_os(ALONE).is_none() {
            let name = "blank::linux::tests::the_view_shows_without_a_frame";
            let ended = std::process::Command::new(std::env::current_exe().unwrap())
                .args(["--exact", name])
                .env(ALONE, "1")
                .status()
                .unwrap();
            assert!(ended.success());
            return;
        }
        let Some(window) = (unsafe { open() }) else {
            return;
        };
        unsafe {
            let (overlay, view) = (
                gtk_sys::gtk_bin_get_child(window.cast()),
                gtk_sys::gtk_drawing_area_new(),
            );
            flclash_blank_add(overlay, view);
            assert_eq!(gtk_sys::gtk_widget_get_visible(view), GFALSE);
            let since = Instant::now();
            while gtk_sys::gtk_widget_get_visible(view) == GFALSE {
                assert!(since.elapsed() < Duration::from_secs(10), "still hidden");
                gtk_sys::gtk_main_iteration_do(GFALSE);
                std::thread::sleep(Duration::from_millis(1));
            }
        }
    }

    #[test]
    fn closing_it_ends_the_app_until_dart_answers() {
        const ANSWERS: &str = "BLANK_TEST_DART_ANSWERS";
        const NO_DISPLAY: i32 = 8;
        const WENT_ON: i32 = 7;
        if let Some(answers) = std::env::var_os(ANSWERS) {
            let Some(window) = (unsafe { open() }) else {
                std::process::exit(NO_DISPLAY);
            };
            crate::window::set_prevent_close(answers == "yes").unwrap();
            unsafe { gtk_sys::gtk_window_close(window) };
            let since = Instant::now();
            while since.elapsed() < Duration::from_secs(1) {
                unsafe { gtk_sys::gtk_main_iteration_do(GFALSE) };
                std::thread::sleep(Duration::from_millis(1));
            }
            std::process::exit(WENT_ON);
        }
        for (answers, code) in [("no", 0), ("yes", WENT_ON)] {
            let name = "blank::linux::tests::closing_it_ends_the_app_until_dart_answers";
            let ended = std::process::Command::new(std::env::current_exe().unwrap())
                .args(["--exact", name])
                .env(ANSWERS, answers)
                .status()
                .unwrap();
            if ended.code() != Some(NO_DISPLAY) {
                assert_eq!(ended.code(), Some(code), "Dart answers: {answers}");
            }
        }
    }
}

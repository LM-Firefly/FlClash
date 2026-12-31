use std::ffi::{c_int, c_void};
use std::ptr::{null, null_mut};

use gdk_sys::GdkRectangle;
use glib_sys::{gboolean, GFALSE, GTRUE};
use gtk_sys::GtkWindow;

use super::opening::{default_size, Opening};

/// By the setting the engine reads. On X11 GTK may not hear of it.
pub(super) unsafe fn system_is_dark() -> Option<bool> {
    match color_scheme() {
        Some(1) => Some(true),
        Some(2) => Some(false),
        _ => prefers_dark_theme().then_some(true),
    }
}

unsafe fn color_scheme() -> Option<c_int> {
    let source = gio_sys::g_settings_schema_source_get_default();
    if source.is_null() {
        return None;
    }
    let (name, key) = (c"org.gnome.desktop.interface", c"color-scheme".as_ptr());
    let schema = gio_sys::g_settings_schema_source_lookup(source, name.as_ptr(), GTRUE);
    if schema.is_null() {
        return None;
    }
    let has_key = gio_sys::g_settings_schema_has_key(schema, key) != GFALSE;
    let value = has_key.then(|| {
        let settings = gio_sys::g_settings_new_full(schema, null_mut(), null());
        let value = gio_sys::g_settings_get_enum(settings, key);
        gobject_sys::g_object_unref(settings.cast());
        value
    });
    gio_sys::g_settings_schema_unref(schema);
    value
}

unsafe fn prefers_dark_theme() -> bool {
    let settings = gtk_sys::gtk_settings_get_default();
    let mut value: gboolean = GFALSE;
    if !settings.is_null() {
        let (name, end) = (c"gtk-application-prefer-dark-theme", null_mut::<c_void>());
        gobject_sys::g_object_get(settings.cast(), name.as_ptr(), &raw mut value, end);
    }
    value != GFALSE
}

/// Where it was, for `Window` in `lib/common/window.dart` to judge.
pub(super) unsafe fn place(window: *mut GtkWindow, opening: &Opening) {
    let display = gtk_sys::gtk_widget_get_display(window.cast());
    let count = gdk_sys::gdk_display_get_n_monitors(display);
    let area_of = |index| {
        let mut area: GdkRectangle = std::mem::zeroed();
        let monitor = gdk_sys::gdk_display_get_monitor(display, index);
        if !monitor.is_null() {
            gdk_sys::gdk_monitor_get_workarea(monitor, &mut area);
        }
        area
    };
    let is_primary = |index: &c_int| {
        let monitor = gdk_sys::gdk_display_get_monitor(display, *index);
        !monitor.is_null() && gdk_sys::gdk_monitor_is_primary(monitor) != GFALSE
    };
    let whole = |(across, down): (f64, f64)| (across as i32, down as i32);
    let (width, height) = whole(opening.size.unwrap_or_else(|| {
        let room = area_of((0..count).find(is_primary).unwrap_or(0));
        default_size((room.width.into(), room.height.into()))
    }));
    gtk_sys::gtk_window_set_default_size(window, width, height);
    match opening.place.map(whole) {
        Some((x, y)) => gtk_sys::gtk_window_move(window, x, y),
        None => gtk_sys::gtk_window_set_position(window, gtk_sys::GTK_WIN_POS_CENTER),
    }
    if opening.is_maximized {
        gtk_sys::gtk_window_maximize(window);
    }
}

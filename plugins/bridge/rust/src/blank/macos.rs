use std::ptr::NonNull;
use std::sync::atomic::Ordering;

use block2::RcBlock;
use objc2::{class, msg_send, MainThreadMarker};
use objc2_app_kit::{
    NSAppearanceNameAqua, NSAppearanceNameDarkAqua, NSApplication, NSColor, NSScreen, NSWindow,
    NSWindowStyleMask, NSWindowTitleVisibility, NSWindowWillCloseNotification,
};
use objc2_foundation::{NSArray, NSNotification, NSNotificationCenter, NSPoint, NSRect, NSSize};

use super::opening::{self, Opening};
use super::{is_on, IS_ON};
use crate::window::{bottom_left, open_at, primary_screen_height};

/// # Safety
/// On the main thread, with a window that was not shown yet.
#[no_mangle]
pub unsafe extern "C" fn flclash_blank_open(window: &NSWindow) {
    let Some(mtm) = MainThreadMarker::new() else {
        return;
    };
    let app = NSApplication::sharedApplication(mtm);
    let opening = opening::read(system_is_dark(&app));

    let part = |by: u32| f64::from(opening.page >> by & 255) / 255.0;
    let color = NSColor::colorWithSRGBRed_green_blue_alpha(part(16), part(8), part(0), 1.0);
    window.setBackgroundColor(Some(&color));
    window.setTitleVisibility(NSWindowTitleVisibility::Hidden);
    window.setTitlebarAppearsTransparent(true);
    window.setStyleMask(window.styleMask() | NSWindowStyleMask::FullSizeContentView);
    place(window, &opening, mtm);

    let on_close = RcBlock::new(|_: NonNull<NSNotification>| {
        if is_on() {
            std::process::exit(0);
        }
    });
    NSNotificationCenter::defaultCenter().addObserverForName_object_queue_usingBlock(
        Some(NSWindowWillCloseNotification),
        Some(window),
        None,
        &on_close,
    );
    IS_ON.store(true, Ordering::Relaxed);
    window.makeKeyAndOrderFront(None);
    #[allow(deprecated)]
    app.activateIgnoringOtherApps(true);
    // Else it waits for the engine, which starts on this thread.
    let _: () = msg_send![class!(CATransaction), flush];
}

unsafe fn system_is_dark(app: &NSApplication) -> Option<bool> {
    let names = NSArray::from_slice(&[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]);
    let name = app
        .effectiveAppearance()
        .bestMatchFromAppearancesWithNames(&names)?;
    Some(&*name == NSAppearanceNameDarkAqua)
}

fn place(window: &NSWindow, opening: &Opening, mtm: MainThreadMarker) {
    let screen = NSScreen::screens(mtm).firstObject();
    let room = screen.map_or(NSRect::ZERO, |screen| screen.visibleFrame());
    let (width, height) = opening
        .size
        .unwrap_or_else(|| opening::default_size((room.size.width, room.size.height)));
    let place = match opening.place {
        Some(place) => bottom_left(place, height, primary_screen_height(mtm)),
        None => NSPoint::new(
            room.origin.x + (room.size.width - width) / 2.0,
            room.origin.y + (room.size.height - height) / 2.0,
        ),
    };
    let frame = NSRect::new(place, NSSize::new(width, height));
    open_at(window, frame, opening.is_maximized);
}

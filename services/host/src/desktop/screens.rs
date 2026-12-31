use std::mem::forget;
use std::ptr::NonNull;
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::{Mutex, Once};

use block2::RcBlock;
use concord_common::sync::lock;
use objc2::rc::Retained;
use objc2_app_kit::{
    NSWorkspace, NSWorkspaceScreensDidSleepNotification, NSWorkspaceScreensDidWakeNotification,
    NSWorkspaceSessionDidBecomeActiveNotification, NSWorkspaceSessionDidResignActiveNotification,
};
use objc2_foundation::{
    NSDistributedNotificationCenter, NSNotification, NSNotificationCenter, NSNotificationName,
    NSString,
};

const ASLEEP: u8 = 1;
const SESSION_AWAY: u8 = 1 << 1;
const LOCKED: u8 = 1 << 2;

type Listener = Box<dyn Fn(bool) + Send>;

static UNSEEN: AtomicU8 = AtomicU8::new(0);
static LISTENERS: Mutex<Vec<Listener>> = Mutex::new(vec![]);
static OBSERVED: Once = Once::new();

/// On the main thread. `heard` is told whether anyone sees the screens, at each change.
pub fn listen(heard: impl Fn(bool) + Send + 'static) {
    lock(&LISTENERS).push(Box::new(heard));
    OBSERVED.call_once(observe);
}

fn observe() {
    let workspace = NSWorkspace::sharedWorkspace().notificationCenter();
    let distributed = NSDistributedNotificationCenter::defaultCenter();
    // Posted by loginwindow; AppKit declares no constant for them.
    let locked = NSString::from_str("com.apple.screenIsLocked");
    let unlocked = NSString::from_str("com.apple.screenIsUnlocked");
    unsafe {
        let slept = NSWorkspaceScreensDidSleepNotification;
        note(&workspace, slept, ASLEEP, true);
        note(
            &workspace,
            NSWorkspaceScreensDidWakeNotification,
            ASLEEP,
            false,
        );
        let resigned = NSWorkspaceSessionDidResignActiveNotification;
        note(&workspace, resigned, SESSION_AWAY, true);
        let back = NSWorkspaceSessionDidBecomeActiveNotification;
        note(&workspace, back, SESSION_AWAY, false);
    }
    note(&distributed, &locked, LOCKED, true);
    note(&distributed, &unlocked, LOCKED, false);
}

fn note(center: &NSNotificationCenter, name: &NSNotificationName, reason: u8, unseen: bool) {
    let noted = RcBlock::new(move |_: NonNull<NSNotification>| set(reason, unseen));
    let observer: Retained<_> = unsafe {
        center.addObserverForName_object_queue_usingBlock(Some(name), None, None, &noted)
    };
    forget(observer);
}

fn set(reason: u8, unseen: bool) {
    let before = match unseen {
        true => UNSEEN.fetch_or(reason, Ordering::Relaxed),
        false => UNSEEN.fetch_and(!reason, Ordering::Relaxed),
    };
    let after = if unseen {
        before | reason
    } else {
        before & !reason
    };
    if (before == 0) != (after == 0) {
        for heard in lock(&LISTENERS).iter() {
            heard(after == 0);
        }
    }
}

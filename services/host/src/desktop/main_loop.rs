use objc2::rc::Retained;
use objc2::runtime::ProtocolObject;
use objc2::{define_class, msg_send, MainThreadMarker, MainThreadOnly};
use objc2_app_kit::{
    NSApplication, NSApplicationActivationPolicy, NSApplicationDelegate,
    NSApplicationTerminateReply,
};
use objc2_foundation::{NSObject, NSObjectProtocol};
use tokio::sync::Notify;

static ASKED_TO_QUIT: Notify = Notify::const_new();

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "FlClashHostDelegate"]
    struct Delegate;

    unsafe impl NSObjectProtocol for Delegate {}

    unsafe impl NSApplicationDelegate for Delegate {
        /// A logout waits for the process to end, which it does once the proxy is cleared.
        #[unsafe(method(applicationShouldTerminate:))]
        fn should_terminate(&self, _: &NSApplication) -> NSApplicationTerminateReply {
            ASKED_TO_QUIT.notify_one();
            NSApplicationTerminateReply::TerminateLater
        }
    }
);

pub async fn asked_to_quit() {
    ASKED_TO_QUIT.notified().await;
}

pub fn run() {
    let main = MainThreadMarker::new().expect("the main thread runs it");
    // SAFETY: `NSObject` is initialized by `init`.
    let delegate: Retained<Delegate> = unsafe { msg_send![Delegate::alloc(main), init] };
    let app = NSApplication::sharedApplication(main);
    app.setActivationPolicy(NSApplicationActivationPolicy::Accessory);
    app.setDelegate(Some(ProtocolObject::from_ref(&*delegate)));
    super::notification::listen();
    app.run();
}

use std::cell::Cell;
use std::time::Duration;

use block2::{DynBlock, RcBlock};
use objc2::rc::Retained;
use objc2::runtime::{Bool, ProtocolObject};
use objc2::{define_class, msg_send, AnyThread};
use objc2_foundation::{NSBundle, NSError, NSObject, NSObjectProtocol, NSString, NSUUID};
use objc2_user_notifications::{
    UNAuthorizationOptions, UNMutableNotificationContent, UNNotificationRequest,
    UNNotificationResponse, UNUserNotificationCenter, UNUserNotificationCenterDelegate,
};
use tokio::sync::oneshot;
use tokio::time::timeout;

use super::tray::{emit, TraySignalKind};

/// The first notification waits for the user to allow them, who may not be there.
const ALLOWED_WITHIN: Duration = Duration::from_secs(60);

type Answer = Result<(), String>;

define_class!(
    #[unsafe(super(NSObject))]
    #[name = "FlClashNotificationDelegate"]
    struct Clicks;

    unsafe impl NSObjectProtocol for Clicks {}

    unsafe impl UNUserNotificationCenterDelegate for Clicks {
        #[unsafe(method(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:))]
        fn clicked(
            &self,
            _: &UNUserNotificationCenter,
            _: &UNNotificationResponse,
            done: &DynBlock<dyn Fn()>,
        ) {
            emit(TraySignalKind::IconActivated, 0);
            done.call(());
        }
    }
);

/// Also to those an earlier process of this program left. There is no center
/// outside an app.
pub fn listen() {
    if NSBundle::mainBundle().bundleIdentifier().is_none() {
        return;
    }
    // SAFETY: `NSObject` is initialized by `init`.
    let clicks: Retained<Clicks> = unsafe { msg_send![Clicks::alloc(), init] };
    let center = UNUserNotificationCenter::currentNotificationCenter();
    center.setDelegate(Some(ProtocolObject::from_ref(&*clicks)));
    // The center holds it weakly.
    std::mem::forget(clicks);
}

pub async fn show(app: &str, text: &str) -> Answer {
    let allowed = answered(|answer| {
        let answer = RcBlock::new(move |is_allowed: Bool, error: *mut NSError| {
            answer(match is_allowed.as_bool() {
                true => Ok(()),
                false => failure(error).and(Err("the user does not allow it".into())),
            });
        });
        UNUserNotificationCenter::currentNotificationCenter()
            .requestAuthorizationWithOptions_completionHandler(
                UNAuthorizationOptions::Alert,
                &answer,
            );
    });
    let unanswered = |_| "the user has not allowed it yet".to_owned();
    timeout(ALLOWED_WITHIN, allowed)
        .await
        .map_err(unanswered)??;
    answered(|answer| {
        let content = UNMutableNotificationContent::new();
        content.setTitle(&NSString::from_str(app));
        content.setBody(&NSString::from_str(text));
        let id = NSUUID::UUID().UUIDString();
        let request =
            UNNotificationRequest::requestWithIdentifier_content_trigger(&id, &content, None);
        let answer = RcBlock::new(move |error: *mut NSError| answer(failure(error)));
        UNUserNotificationCenter::currentNotificationCenter()
            .addNotificationRequest_withCompletionHandler(&request, Some(&answer));
    })
    .await
}

async fn answered(ask: impl FnOnce(Box<dyn Fn(Answer)>)) -> Answer {
    let (sender, answer) = oneshot::channel();
    let sender = Cell::new(Some(sender));
    ask(Box::new(move |answer| {
        if let Some(sender) = sender.take() {
            let _ = sender.send(answer);
        }
    }));
    let gone = |_| "the system did not answer".to_owned();
    answer.await.map_err(gone)?
}

fn failure(error: *mut NSError) -> Answer {
    // SAFETY: the system gives none or one that lives as long as the call.
    match unsafe { error.as_ref() } {
        Some(error) => Err(error.localizedDescription().to_string()),
        None => Ok(()),
    }
}

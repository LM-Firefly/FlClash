use std::collections::HashMap;

use futures_util::StreamExt;
use zbus::message::Type;
use zbus::zvariant::Value;
use zbus::{Connection, MatchRule, MessageStream, Result};

use super::tray::{emit, TraySignalKind};

const SERVICE: &str = "org.freedesktop.Notifications";
const PATH: &str = "/org/freedesktop/Notifications";
const SERVICE_DECIDES: i32 = -1;

pub async fn show(app: &str, text: &str) -> Result<()> {
    let connection = Connection::session().await?;
    let signals = MatchRule::builder()
        .msg_type(Type::Signal)
        .interface(SERVICE)?
        .path(PATH)?
        .build();
    let mut signals = MessageStream::for_match_rule(signals, &connection, None).await?;
    let escaped = text.replace('&', "&amp;").replace('<', "&lt;");
    let hints = HashMap::<&str, Value>::new();
    let actions = ["default", ""];
    let notification = (
        app,
        0u32,
        "",
        app,
        escaped,
        &actions[..],
        hints,
        SERVICE_DECIDES,
    );
    let shown = connection.call_method(Some(SERVICE), PATH, Some(SERVICE), "Notify", &notification);
    let shown: u32 = shown.await?.body().deserialize()?;
    // Some services take it away with the connection.
    tokio::spawn(async move {
        while let Some(Ok(signal)) = signals.next().await {
            let header = signal.header();
            let member = header.member().map(|member| member.as_str());
            let of = match member {
                Some("ActionInvoked") => {
                    signal.body().deserialize::<(u32, String)>().map(|it| it.0)
                }
                Some("NotificationClosed") => {
                    signal.body().deserialize::<(u32, u32)>().map(|it| it.0)
                }
                _ => continue,
            };
            if of.ok() != Some(shown) {
                continue;
            }
            if member == Some("ActionInvoked") {
                emit(TraySignalKind::IconActivated, 0);
            }
            return;
        }
        drop(connection);
    });
    Ok(())
}

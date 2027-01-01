//! Builds before `tun.dns-mode` changed the list of a service, and kept its own here.

use serde::Deserialize;
use serde_json::{Map, Value as Json};

use crate::desktop::proxy::NETWORKSETUP;
use crate::desktop::Platform;
use crate::Own;

const KEY: &str = "system_dns_record";

#[derive(Deserialize)]
struct Record {
    service: String,
    servers: Vec<String>,
}

pub(super) async fn restore(settings: &Own, platform: &impl Platform) -> Result<(), String> {
    let kept = settings.read().map_err(|error| error.to_string())?;
    let record = kept.get(KEY).and_then(Json::as_str);
    let record = record.and_then(|record| serde_json::from_str::<Record>(record).ok());
    let Some(Record { service, servers }) = record else {
        return Ok(());
    };
    let mut arguments = vec!["-setdnsservers", &service];
    match servers.is_empty() {
        true => arguments.push("Empty"),
        false => arguments.extend(servers.iter().map(String::as_str)),
    }
    let ended = platform.run(NETWORKSETUP, &arguments, None).await;
    let ended = ended.map_err(|error| error.to_string())?;
    if ended.code != Some(0) {
        return Err(format!(
            "networksetup: {:?} {}",
            ended.code,
            ended.stdout.trim()
        ));
    }
    let restored = Map::from_iter([(KEY.to_owned(), Json::Null)]);
    settings.write(&restored).map_err(|error| error.to_string())
}

#[cfg(test)]
mod tests {
    use concord_common::sync::lock;
    use serde_json::json;

    use super::*;
    use crate::desktop::tests::Fake;

    #[tokio::test]
    async fn the_dns_an_older_build_kept_is_put_back_once() {
        let home = tempfile::tempdir().unwrap();
        let settings = Own::File(home.path().join("settings.json"));
        let servers = [
            (json!(["1.1.1.1", "8.8.8.8"]), "1.1.1.1 8.8.8.8"),
            (json!([]), "Empty"),
        ];
        for (servers, given) in servers {
            let record = json!({"service": "Wi-Fi", "servers": servers}).to_string();
            let kept = Map::from_iter([(KEY.to_owned(), record.into())]);
            settings.write(&kept).unwrap();
            let refusing = Fake::default().ends(NETWORKSETUP, Some(14), None);
            restore(&settings, &refusing).await.unwrap_err();
            assert_eq!(settings.read().unwrap(), kept, "it is tried again");

            let mac = Fake::default().ends(NETWORKSETUP, Some(0), None);
            restore(&settings, &mac).await.unwrap();
            restore(&settings, &mac).await.unwrap();
            let asked = format!("{NETWORKSETUP} -setdnsservers Wi-Fi {given}");
            assert_eq!(*lock(&mac.ran), [asked]);
            assert_eq!(settings.read().unwrap(), Map::new());
        }
    }
}

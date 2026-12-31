use serde_json::Value as Json;

use crate::run::status::NoticeKind;

/// Those of the app, which `build.rs` takes from its `arb` files.
#[cfg_attr(not(desktop), expect(dead_code, reason = "only a desktop has a tray"))]
pub(super) struct Texts {
    pub show: &'static str,
    pub start: &'static str,
    pub stop: &'static str,
    pub paused_on: &'static str,
    pub keep_running: &'static str,
    pub cellular: &'static str,
    pub wired: &'static str,
    pub other_wifi: &'static str,
    pub suspended: &'static str,
    pub speed_statistics: &'static str,
    pub monochrome_icon: &'static str,
    pub rule: &'static str,
    pub global: &'static str,
    pub direct: &'static str,
    pub tun: &'static str,
    pub system_proxy: &'static str,
    pub auto_launch: &'static str,
    pub copy_env: &'static str,
    pub exit: &'static str,
    pub view_all: &'static str,
    pub delay_test: &'static str,
    pub timed_out: &'static str,
    pub delay_failed: &'static str,
    pub developer_note: &'static str,
    pub start_failed: &'static str,
    pub core_stopped: &'static str,
    pub pick_failed: &'static str,
    pub port_reset: &'static str,
    pub proxy_failed: &'static str,
    pub settings_not_saved: &'static str,
    pub tun_failed: &'static str,
    pub update_failed: &'static str,
    pub config_not_applied: &'static str,
    pub download_failed: &'static str,
    pub stop_failed: &'static str,
    pub action_failed: &'static str,
    pub start_vpn: &'static str,
    pub stop_vpn: &'static str,
    pub resumes_on_leave: &'static str,
    pub running: &'static str,
    pub not_running: &'static str,
}

include!(concat!(env!("OUT_DIR"), "/texts.rs"));

impl Texts {
    pub fn of(locale: &str) -> &'static Texts {
        let language = locale.split(['-', '_']).next().unwrap_or_default();
        let find = |wanted: &str| {
            let mut texts = LANGUAGES.iter();
            texts.find(|(language, _)| language.eq_ignore_ascii_case(wanted))
        };
        let found = find(language).or_else(|| find("en"));
        &found.expect("the app has English").1
    }

    /// `port` is the one that is set.
    pub fn notice(&self, kind: NoticeKind, detail: &Json, port: &Json) -> String {
        let why = detail["message"].as_str();
        let why = why.or(detail["fault"]["message"].as_str());
        let why = why.unwrap_or_default();
        let text = match kind {
            NoticeKind::ActionFailed => self.action_failed,
            NoticeKind::ApplyFailed | NoticeKind::SettingsFailed => self.config_not_applied,
            NoticeKind::CoreFailed | NoticeKind::StartFailed => self.start_failed,
            NoticeKind::CoreLost => self.core_stopped,
            NoticeKind::DownloadFailed => self.download_failed,
            NoticeKind::PickFailed => return self.pick_failed.into(),
            NoticeKind::PortRefused => {
                let text = self.port_reset.replace("{value}", &detail.to_string());
                return text.replace("{port}", &port.to_string());
            }
            NoticeKind::ProxyFailed => return self.proxy_failed.replace("{reason}", why),
            NoticeKind::SaveFailed => self.settings_not_saved,
            NoticeKind::StopFailed => self.stop_failed,
            NoticeKind::TunFailed => self.tun_failed,
            NoticeKind::UpdateFailed => self.update_failed,
        };
        match why {
            "" => text.into(),
            why => format!("{text}\n{why}"),
        }
    }
}

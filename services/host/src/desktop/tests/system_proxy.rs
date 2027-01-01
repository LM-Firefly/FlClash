use concord_common::sync::lock;

use super::Fake;
use crate::desktop::network::{location, NetworkService};
use crate::desktop::proxy::{clear, set, ProxySettings, NETWORKSETUP};

#[tokio::test]
async fn a_service_that_came_after_is_set_alone_and_cleared_with_the_others() {
    let mut fake = Fake::default();
    for listed in ["Wi-Fi\n", "Wi-Fi\nUSB\n", "Wi-Fi\nUSB\n"] {
        let list = "/usr/sbin/networksetup -listallnetworkservices";
        fake = fake.answers(list, 0, listed);
    }
    for _ in 0..40 {
        fake = fake.answers(NETWORKSETUP, 0, "");
    }
    let proxy = ProxySettings {
        port: 7890,
        bypass_domain: vec![],
        pac_script: None,
    };
    let service = |name: &str| NetworkService {
        location: location().unwrap_or_default(),
        name: name.into(),
    };
    let ran = || std::mem::take(&mut *lock(&fake.ran)).split_off(1);
    let served = set(&fake, proxy.clone(), None).await.unwrap();
    assert_eq!(served, [service("Wi-Fi")]);
    ran();

    let served = set(&fake, proxy, Some(service("USB"))).await.unwrap();
    assert_eq!(served, [service("USB")]);
    let changes = ran();
    assert!(!changes.is_empty());
    assert!(
        changes.iter().all(|line| line.contains(" USB")),
        "{changes:?}"
    );

    clear(&fake).await.unwrap();
    let changes = ran();
    for state in ["-setwebproxystate", "-setautoproxystate"] {
        for name in ["Wi-Fi", "USB"] {
            let off = format!("{NETWORKSETUP} {state} {name} off");
            assert!(changes.contains(&off), "{off}");
        }
    }
}

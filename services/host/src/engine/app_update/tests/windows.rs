use std::fs;
use std::sync::Arc;

use concord_common::sync::lock;

use crate::desktop::tests::Fake;
use crate::engine::app_update::windows::Setup;
use crate::engine::app_update::{Replaces, Update};

#[tokio::test]
async fn only_an_installed_app_is_replaced_by_the_installer() {
    let home = tempfile::tempdir().unwrap();
    let setup = |elevates| {
        let mut platform = Fake::default();
        platform.elevates = elevates;
        Setup {
            platform: Arc::new(platform),
            app: home.path().join("FlClash.exe"),
        }
    };
    let own = home.path().join("host");
    fs::create_dir(&own).unwrap();
    fs::write(own.join("unins000.exe"), "").unwrap();
    assert!(!setup(true).can_replace());
    fs::write(home.path().join("unins000.exe"), "").unwrap();
    assert!(setup(true).can_replace());

    for elevates in [true, false] {
        let setup = setup(elevates);
        let file = home.path().join("setup.exe");
        let file = setup.unpack(file.clone()).await.unwrap();
        let update = Update {
            file,
            tag: "v1.2.3".into(),
            pid: 42,
            failure: home.path().join("install-failed"),
        };
        assert_eq!(setup.install(update).await.is_ok(), elevates);
        let arguments = "/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=42";
        assert_eq!(
            *lock(&setup.platform.ran),
            [format!("setup.exe {arguments}")]
        );
    }
}

use super::SCHEMES;

#[test]
fn the_schemes_are_those_the_app_reads() {
    let known: Vec<String> =
        serde_json::from_str(include_str!("../../../tests/schemes.json")).unwrap();
    assert_eq!(known, SCHEMES);
}

#[cfg(unix)]
mod on_linux {
    use std::fs;

    use concord_common::sync::lock;

    use super::super::linux::claim_in;
    use crate::desktop::tests::Fake;

    #[tokio::test]
    async fn an_entry_of_the_users_opens_every_scheme() {
        let home = tempfile::tempdir().unwrap();
        let directory = home.path().join("share/applications");
        let platform = Fake::default().answers("xdg-mime", 0, "");
        let app = r#"/opt/my "apps"/$HOME/100%/Fl`Clash\bin"#;
        let claimed = claim_in(&platform, directory.clone(), "FlClash", app).await;
        claimed.unwrap();
        let written = fs::read_to_string(directory.join("flclash-url-handler.desktop"));
        let expected = r#"[Desktop Entry]
Type=Application
Name=FlClash
NoDisplay=true
Exec="/opt/my \\"apps\\"/\\$HOME/100%%/Fl\\`Clash\\\\bin" %u
MimeType=x-scheme-handler/clash;x-scheme-handler/clashmeta;x-scheme-handler/flclash;
"#;
        assert_eq!(written.unwrap(), expected);
        assert_eq!(
            *lock(&platform.ran),
            [
                "xdg-mime default flclash-url-handler.desktop x-scheme-handler/clash \
              x-scheme-handler/clashmeta x-scheme-handler/flclash"
            ],
        );
    }

    #[tokio::test]
    async fn a_path_that_would_add_a_line_is_not_written() {
        let home = tempfile::tempdir().unwrap();
        let directory = home.path().join("applications");
        let platform = Fake::default();
        let app = "/opt/FlClash\nExec=other";
        let claimed = claim_in(&platform, directory.clone(), "FlClash", app).await;
        assert!(claimed.is_err() && !directory.exists());
        assert!(lock(&platform.ran).is_empty());
    }
}

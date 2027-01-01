use super::path::{lists, with, without};

#[test]
fn a_directory_comes_and_goes_and_the_others_stay_as_they_are() {
    const OWN: &str = r"D:\FlClash\bin";
    for (before, after) in [
        ("", r"D:\FlClash\bin"),
        (
            r"%USERPROFILE%\bin;C:\Go",
            r"%USERPROFILE%\bin;C:\Go;D:\FlClash\bin",
        ),
        (r#""C:\a b";;C:\Go"#, r#""C:\a b";;C:\Go;D:\FlClash\bin"#),
        (r"C:\a;C:\Go;", r"C:\a;C:\Go;;D:\FlClash\bin"),
    ] {
        assert!(!lists(before, OWN));
        assert_eq!(with(before, OWN), after);
        assert!(lists(after, OWN));
        assert_eq!(without(after, OWN), before);
    }
    for same in [r"d:\flclash\BIN\", r#" "D:\FlClash\bin" "#] {
        assert!(lists(&format!(r"C:\Go;{same}"), OWN), "{same}");
        assert_eq!(without(&format!(r"{same};C:\Go"), OWN), r"C:\Go");
    }
    assert!(!lists(r"D:\FlClash\bin\more;D:\FlClash", OWN));
}

#[cfg(unix)]
mod link {
    use std::fs;
    use std::os::unix::fs::symlink;
    use std::path::Path;

    use tempfile::TempDir;

    use crate::desktop::cli::link::Link;
    use crate::desktop::cli::{CliState, CliStep};
    use crate::desktop::tests::Fake;

    fn write(path: &Path) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, "").unwrap();
    }

    fn desk() -> (TempDir, Link) {
        let home = tempfile::tempdir().unwrap();
        let program = home.path().join("app/bin/flc");
        write(&program);
        let link = Link {
            target: program.clone(),
            program,
            path: home.path().join("local/bin/flc"),
            packaged: Some(home.path().join("usr/bin/flc")),
            unlisted: true,
        };
        (home, link)
    }

    async fn after(link: &Link, step: CliStep) -> CliState {
        link.take(&Fake::default(), step).await.unwrap().state
    }

    #[tokio::test]
    async fn the_user_puts_it_there_and_takes_it_away() {
        let (_home, link) = desk();
        assert_eq!(after(&link, CliStep::Check).await, CliState::Absent);
        assert_eq!(after(&link, CliStep::Remove).await, CliState::Absent);
        assert_eq!(after(&link, CliStep::Install).await, CliState::Installed);
        assert_eq!(fs::read_link(&link.path).unwrap(), link.target);
        let found = link.find().unwrap();
        assert!(found.unlisted);
        assert_eq!(found.path, link.path.to_string_lossy());
        assert_eq!(after(&link, CliStep::Remove).await, CliState::Absent);
        assert!(fs::symlink_metadata(&link.path).is_err());
        assert!(link.program.is_file());
    }

    #[tokio::test]
    async fn an_image_is_named_and_not_what_is_mounted() {
        let (home, mut link) = desk();
        link.target = home.path().join("FlClash-2.AppImage");
        assert_eq!(after(&link, CliStep::Install).await, CliState::Installed);
        assert_eq!(fs::read_link(&link.path).unwrap(), link.target);
    }

    #[tokio::test]
    async fn a_link_of_an_app_that_moved_is_made_anew() {
        for (old, is_there) in [
            ("FlClash-1.AppImage", true),
            ("FlClash.app/Contents/Helpers/flc", true),
            ("FlClash-1.AppImage", false),
            ("FlClash.app/Contents/Helpers/flc", false),
        ] {
            let (home, link) = desk();
            let old = home.path().join(old);
            if is_there {
                write(&old);
            }
            fs::create_dir_all(link.path.parent().unwrap()).unwrap();
            symlink(&old, &link.path).unwrap();
            assert_eq!(after(&link, CliStep::Check).await, CliState::Absent);
            assert_eq!(after(&link, CliStep::Install).await, CliState::Installed);
            assert_eq!(fs::read_link(&link.path).unwrap(), link.target);
            assert_eq!(old.exists(), is_there);
        }
    }

    #[tokio::test]
    async fn another_program_keeps_the_name() {
        for (other, is_there) in [
            ("other/flc", true),
            ("other/flc", false),
            ("OtherFlClash.app/Contents/Helpers/flc", true),
        ] {
            let (home, link) = desk();
            let other = home.path().join(other);
            if is_there {
                write(&other);
            }
            fs::create_dir_all(link.path.parent().unwrap()).unwrap();
            symlink(&other, &link.path).unwrap();
            for step in [CliStep::Check, CliStep::Install, CliStep::Remove] {
                assert_eq!(after(&link, step).await, CliState::Taken);
            }
            assert_eq!(fs::read_link(&link.path).unwrap(), other);
        }
        let (_home, link) = desk();
        write(&link.path);
        for step in [CliStep::Check, CliStep::Install, CliStep::Remove] {
            assert_eq!(after(&link, step).await, CliState::Taken);
        }
        assert!(link.path.is_file());
    }

    #[tokio::test]
    async fn what_the_package_put_there_is_left_to_it() {
        let (_home, link) = desk();
        let packaged = link.packaged.clone().unwrap();
        fs::create_dir_all(packaged.parent().unwrap()).unwrap();
        symlink(&link.program, &packaged).unwrap();
        for step in [CliStep::Check, CliStep::Install, CliStep::Remove] {
            assert_eq!(after(&link, step).await, CliState::Packaged);
        }
        assert!(packaged.exists() && !link.path.exists());
    }

    #[tokio::test]
    async fn a_build_without_the_program_installs_nothing() {
        let (_home, link) = desk();
        fs::remove_file(&link.program).unwrap();
        let failed = link.take(&Fake::default(), CliStep::Install).await;
        assert!(failed.unwrap_err().message.ends_with("is missing"));
        assert!(fs::symlink_metadata(&link.path).is_err());
    }

    #[cfg(target_os = "macos")]
    #[tokio::test]
    async fn a_directory_of_the_system_takes_an_administrator() {
        use std::os::unix::fs::PermissionsExt;

        use concord_common::sync::lock;

        let (_home, link) = desk();
        let directory = link.path.parent().unwrap();
        fs::create_dir_all(directory).unwrap();
        fs::set_permissions(directory, fs::Permissions::from_mode(0o555)).unwrap();
        for (why, is_told) in [
            ("execution error: User canceled. (-128)", false),
            ("execution error: ln: denied (1)", true),
        ] {
            let platform = Fake::default().fails("osascript", 1, why);
            let taken = link.take(&platform, CliStep::Install).await;
            match is_told {
                true => assert_eq!(taken.unwrap_err().message, why),
                false => assert_eq!(taken.unwrap().state, CliState::Absent),
            }
            let ran = lock(&platform.ran).join("\n");
            let (target, path) = (link.target.display(), link.path.display());
            assert!(
                ran.contains(&format!("ln -sfh '{target}' '{path}'")),
                "{ran}"
            );
            assert!(ran.ends_with("with administrator privileges"), "{ran}");
        }
    }
}

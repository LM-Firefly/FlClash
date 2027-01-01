use concord_common::sync::lock;

use super::{places, shared, Fake};
use crate::desktop::helper::Helper;
use crate::desktop::platform::{Means, Output, Unix};
use crate::desktop::privilege::{authorize, Authorized};

const MACOS: &str = "root:admin -rwsr-x---";

async fn asked(platform: Fake) -> (Authorized, Vec<String>) {
    let home = tempfile::tempdir().unwrap();
    let (platform, places) = (shared(platform), places(home.path()));
    let helper = Helper::new(platform.clone(), places.clone());
    let authorized = authorize(&*platform, &places, &helper).await.unwrap();
    let home = home.path().to_str().unwrap().to_owned();
    let ran = lock(&platform.ran)
        .iter()
        .map(|line| line.replace(&home, "~"))
        .collect();
    (authorized, ran)
}

fn on(means: Means) -> Fake {
    Fake {
        means: Some(means),
        ..Fake::default()
    }
}

#[tokio::test]
async fn a_core_that_may_already_is_not_asked_about() {
    for (found, expected) in [
        (MACOS, Authorized::Already),
        ("root:admin -rwsr-sr-x", Authorized::Refused),
        ("me:admin -rwsr-x---", Authorized::Refused),
        ("root:admin -rwxr-x---", Authorized::Refused),
        ("", Authorized::Refused),
    ] {
        let platform = on(Means::Setuid(Unix::MacOs)).answers("stat", 0, found);
        let (authorized, ran) = asked(platform.answers("id", 0, "staff")).await;
        assert_eq!(authorized, expected, "{found}");
        assert_eq!(ran[0], "stat -f %Su:%Sg %Sp ~/It's a Core");
    }
}

#[tokio::test]
async fn macos_asks_an_administrator_for_the_file_alone() {
    let platform = on(Means::Setuid(Unix::MacOs)).answers("stat", 0, "me:staff -rwxr-xr-x");
    let platform = platform
        .answers("stat", 0, MACOS)
        .answers("id", 0, "staff admin")
        .answers("osascript", 0, "");
    let (authorized, ran) = asked(platform).await;
    assert_eq!(authorized, Authorized::Now);
    let core = r"'~/It'\\''s a Core'";
    let shell = format!(
        "[ -f {core} ] && [ ! -L {core} ] && chown -h root:admin {core} && chmod 4750 {core}"
    );
    assert_eq!(
        ran[2],
        format!("osascript -e do shell script \"{shell}\" with administrator privileges")
    );
}

#[tokio::test]
async fn linux_falls_back_to_sudo_only_where_nobody_can_be_asked() {
    let refused = "me:me -rwxr-xr-x";
    let found = |then| {
        let linux = on(Means::Setuid(Unix::Linux)).answers("stat", 0, refused);
        linux.answers("stat", 0, then)
    };
    let linux = || found("root:me -rwsr-x---");
    let (authorized, ran) = asked(linux().answers("pkexec", 0, "")).await;
    assert_eq!((authorized, ran.len()), (Authorized::Now, 3));
    let (authorized, ran) = asked(linux().answers("pkexec", 126, "")).await;
    assert_eq!((authorized, ran.len()), (Authorized::Refused, 2));

    let sudo = || {
        let linux = linux()
            .answers("pkexec", 127, "")
            .answers("sudo -n --", 1, "");
        linux
            .answers("sudo -n true", 1, "")
            .answers("sudo -S", 0, "")
    };
    let (authorized, _) = asked(sudo()).await;
    assert_eq!(authorized, Authorized::Refused, "no password was given");
    let (authorized, ran) = asked(Fake {
        password: Some("secret"),
        ..sudo()
    })
    .await;
    assert_eq!(authorized, Authorized::Now);
    assert!(
        ran[4].starts_with("sudo -S -p  -- /bin/sh -c group="),
        "{}",
        ran[4]
    );
    assert!(ran[4].ends_with(" < secret"));
}

#[tokio::test]
async fn an_unknown_answer_is_read_from_the_file() {
    for (then, expected) in [
        ("root:me -rwsr-x---", Authorized::Now),
        ("me:me -rwxr-xr-x", Authorized::Refused),
    ] {
        let linux = on(Means::Setuid(Unix::Linux)).answers("stat", 0, "me:me -rwxr-xr-x");
        let linux = linux.answers("stat", 0, then);
        lock(&linux.programs).push(("pkexec", Output::default()));
        assert_eq!(asked(linux).await.0, expected);
    }
    let macos = on(Means::Setuid(Unix::MacOs)).answers("stat", 0, "me:staff -rwxr-xr-x");
    let macos = macos
        .answers("stat", 0, MACOS)
        .answers("id", 0, "staff admin");
    lock(&macos.programs).push(("osascript", Output::default()));
    assert_eq!(asked(macos).await.0, Authorized::Now);
}

#[tokio::test]
async fn an_appimage_is_refused_without_asking() {
    assert_eq!(
        asked(on(Means::Unavailable)).await,
        (Authorized::Refused, vec![])
    );
}

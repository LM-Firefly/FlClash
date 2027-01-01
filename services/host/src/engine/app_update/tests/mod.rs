#[cfg(target_os = "macos")]
mod macos;
#[cfg(desktop)]
mod windows;

use std::cmp::Ordering;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_proto::ApiError;
use serde::Deserialize;

use super::release::{asset_name, sums_name, Release, Source, Version};
use crate::net::BROWSER;
use crate::tests::net::{net_by, serve, Web};

#[derive(Deserialize)]
struct Shared {
    files: Vec<Files>,
    unnamed: Vec<String>,
    ascending: Vec<String>,
    published: Vec<String>,
    unpublished: Vec<String>,
    unparsed: Vec<String>,
}

#[derive(Deserialize)]
struct Files {
    tag: String,
    sums: String,
    assets: Vec<(String, String, String)>,
}

/// Which `test/common/release_shared_test.dart` holds the packaging and the interface to.
fn shared() -> Shared {
    serde_json::from_str(include_str!("../../../../tests/release_assets.json")).unwrap()
}

#[test]
fn the_files_are_called_as_they_were_packaged() {
    let shared = shared();
    for Files { tag, sums, assets } in shared.files {
        assert_eq!(sums_name(&tag), Some(sums));
        for (os, arch, name) in assets {
            assert_eq!(asset_name(&tag, &os, &arch), Some(name));
        }
        for (os, arch) in [("linux", "x86_64"), ("macos", "arm"), ("windows", "x86")] {
            assert_eq!(asset_name(&tag, os, arch), None, "{os} {arch}");
        }
    }
    for tag in shared.unnamed {
        assert_eq!(sums_name(&tag), None, "{tag}");
    }
}

#[test]
fn versions_are_ordered_as_the_interface_orders_them() {
    let shared = shared();
    let parsed = |tag: &String| Version::parse(tag).unwrap_or_else(|| panic!("{tag}"));
    let versions: Vec<_> = shared.ascending.iter().map(parsed).collect();
    for (at, version) in versions.iter().enumerate() {
        for (other, than) in versions.iter().enumerate() {
            let tags = [&shared.ascending[at], &shared.ascending[other]];
            assert_eq!(version.compare(than), at.cmp(&other), "{tags:?}");
        }
    }
    let bare = parsed(&"0.9.0-pre.01".to_owned());
    assert_eq!(bare.compare(&versions[1]), Ordering::Equal);
    let is_published = |tag: &String| parsed(tag).is_published();
    assert!(shared.published.iter().all(is_published));
    assert!(!shared.unpublished.iter().any(is_published));
    for tag in shared.unparsed {
        assert!(Version::parse(&tag).is_none(), "{tag}");
    }
}

/// The status and the body, or where a redirect goes.
type Said = (u16, String);

pub(crate) fn said((status, text): &Said) -> Vec<u8> {
    let (location, body) = match status {
        302 => (format!("Location: {text}\r\n"), ""),
        _ => (String::new(), text.as_str()),
    };
    let length = body.len();
    format!("HTTP/1.1 {status} S\r\n{location}Content-Length: {length}\r\n\r\n{body}").into_bytes()
}

struct GitHub {
    source: Source,
    asked: Arc<Mutex<Vec<String>>>,
}

impl GitHub {
    /// Answers each path with its query, and any other with 404.
    fn with(answers: Vec<(String, Said)>) -> Self {
        let asked = Arc::<Mutex<Vec<String>>>::default();
        let seen = asked.clone();
        let port = serve(move |url, _| {
            let path = url.splitn(4, '/').nth(3).unwrap().to_owned();
            let answer = answers.iter().find(|(of, _)| *of == path);
            let answer = answer.map_or_else(|| said(&(404, String::new())), |(_, it)| said(it));
            lock(&seen).push(path);
            Some(answer)
        });
        let at = |part: &str| format!("http://127.0.0.1:{port}/{part}");
        let source = Source {
            api: at("api"),
            web: at("web"),
        };
        GitHub { source, asked }
    }

    async fn newest(&self, prereleases: bool) -> Result<Release, ApiError> {
        let net = net_by(Ok(None));
        self.source.newest(&net, prereleases, &|_: &str| ()).await
    }

    async fn tag(&self, prereleases: bool) -> String {
        self.newest(prereleases).await.unwrap().tag
    }
}

fn at(path: &str, status: u16, text: impl Into<String>) -> (String, Said) {
    (path.to_owned(), (status, text.into()))
}

const LATEST: &str = "api/releases/latest";
const PAGE: &str = "web/releases/latest";
const LIST: &str = "api/releases?per_page=100&page=1";
const FEED: &str = "web/releases.atom";

#[tokio::test]
async fn the_page_of_the_latest_release_stands_in_for_the_api() {
    let told = r#"{"tag_name":"v1.2.3","body":"notes"}"#;
    let github = GitHub::with(vec![at(LATEST, 200, told), at(LIST, 200, "[]")]);
    let release = github.newest(false).await.unwrap();
    assert_eq!(
        (&*release.tag, release.notes.as_deref()),
        ("v1.2.3", Some("notes"))
    );
    assert_eq!(*lock(&github.asked), [LATEST]);

    let tag = |tag: &str| format!("https://github.com/owner/repo/releases/tag/{tag}");
    let twice = format!("{}\r\nLocation: {}", tag("v1.2.4%2B2"), tag("v1.2.5"));
    for to in [tag("v1.2.4%2B2"), twice] {
        let github = GitHub::with(vec![at(LATEST, 403, "{}"), at(PAGE, 302, to)]);
        let release = github.newest(false).await.unwrap();
        assert_eq!((&*release.tag, release.notes), ("v1.2.4+2", None));
    }
    let nowhere = "https://github.com/owner/repo/releases";
    for page in [at(PAGE, 503, ""), at(PAGE, 302, nowhere)] {
        let github = GitHub::with(vec![at(LATEST, 403, "{}"), page]);
        assert!(github.newest(false).await.is_err());
    }
}

#[tokio::test]
async fn the_releases_are_asked_for_as_a_browser_would() {
    let web = Web::serving(|_| "HTTP/1.1 404 S\r\nContent-Length: 0\r\n\r\n".into()).await;
    let source = Source {
        api: format!("http://127.0.0.1:{}", web.port),
        web: format!("http://127.0.0.1:{}", web.port),
    };
    let net = net_by(Ok(None));
    assert!(source.newest(&net, false, &|_: &str| ()).await.is_err());
    let seen = web.seen();
    assert_eq!(seen.len(), 2);
    for asked in seen {
        assert!(asked.contains(BROWSER), "{asked}");
        assert!(!asked.contains("FlClash/"), "{asked}");
    }
}

fn listed(tag: &str, is_draft: bool, is_uploaded: bool) -> serde_json::Value {
    let sums = sums_name(tag).filter(|_| is_uploaded);
    let assets = ["other.apk".to_owned()].into_iter().chain(sums);
    let assets: Vec<_> = assets
        .map(|name| serde_json::json!({"name": name}))
        .collect();
    serde_json::json!({"tag_name": tag, "body": tag, "draft": is_draft, "assets": assets})
}

#[tokio::test]
async fn the_newest_of_all_is_a_published_one_with_its_files() {
    let whole =
        |tags: &[&str]| -> Vec<_> { tags.iter().map(|tag| listed(tag, false, true)).collect() };
    let mut drafted = whole(&["v1.3.0-pre.2", "v1.3.0-pre.10", "v1.2.0"]);
    drafted.push(listed("v1.3.0-pre.11", true, true));
    drafted.push(listed("v1.3.0-pre.12", false, false));
    drafted.push(serde_json::json!({"tag_name": "v1.4.0"}));
    for (list, newest) in [
        (drafted, "v1.3.0-pre.10"),
        (
            whole(&["v0.9.5-rs.3", "v0.9.6-pre.1", "v0.9.5"]),
            "v0.9.6-pre.1",
        ),
        (whole(&["v1.3.0-pre.2", "v1.3.0"]), "v1.3.0"),
        (
            whole(&["nightly", "v1.3.0-beta-1", "v1.2.0+1", "v1.2.0-pre.2"]),
            "v1.2.0-pre.2",
        ),
    ] {
        let list = serde_json::json!(list).to_string();
        let github = GitHub::with(vec![at(LIST, 200, list)]);
        let release = github.newest(true).await.unwrap();
        assert_eq!(release.tag, newest);
        assert_eq!(release.notes.as_deref(), Some(newest));
    }

    let previews: Vec<_> = (1..=100)
        .map(|n| listed(&format!("v1.3.0-rs.{n}"), false, true))
        .collect();
    let github = GitHub::with(vec![
        at(LIST, 200, serde_json::json!(previews).to_string()),
        at(
            "api/releases?per_page=100&page=2",
            200,
            serde_json::json!(whole(&["v1.3.0-pre.2"])).to_string(),
        ),
    ]);
    assert_eq!(github.tag(true).await, "v1.3.0-pre.2");
    let github = GitHub::with(vec![at(LIST, 200, "[]")]);
    assert!(github.newest(true).await.is_err());
    assert_eq!(lock(&github.asked).len(), 1);
}

fn feed(tags: &[&str]) -> String {
    let entry = |tag: &&str| {
        let tag = tag.replace('+', "%2B");
        let link = format!("https://github.com/owner/repo/releases/tag/{tag}");
        format!(r#"<entry><link rel="alternate" type="text/html" href="{link}"/></entry>"#)
    };
    let own = r#"<link rel="self" href="https://github.com/owner/repo/releases.atom"/>"#;
    let entries: String = tags.iter().map(entry).collect();
    format!("<feed>{own}{entries}</feed>")
}

#[tokio::test]
async fn the_feed_stands_in_for_the_list() {
    let sums = |tag: &str| {
        let name = sums_name(tag).unwrap();
        at(
            &format!("web/releases/download/{tag}/{name}"),
            302,
            "https://elsewhere",
        )
    };
    let tags = [
        "v0.9.3",
        "v0.9.4-rs.2",
        "nightly",
        "v0.9.4-pre.2+2",
        "v0.9.4-pre.1",
    ];
    for (published, newest) in [
        (&["v0.9.4-pre.2+2", "v0.9.4-pre.1"][..], "v0.9.4-pre.2+2"),
        (&["v0.9.4-pre.1"], "v0.9.4-pre.1"),
        (&["v0.9.3"], "v0.9.3"),
    ] {
        let mut answers = vec![at(LIST, 403, "{}"), at(FEED, 200, feed(&tags))];
        answers.extend(published.iter().map(|tag| sums(tag)));
        assert_eq!(GitHub::with(answers).tag(true).await, newest);
    }
    for (status, text) in [(503, String::new()), (200, feed(&tags))] {
        let github = GitHub::with(vec![at(LIST, 403, "{}"), at(FEED, status, text)]);
        assert!(github.newest(true).await.is_err(), "{status}");
    }
}

#[tokio::test]
async fn a_sum_is_only_that_of_the_file() {
    const PATH: &str = "web/releases/download/v1.2.3/FlClash-1.2.3-SHA256SUMS";
    let (a, b) = ("a".repeat(64), "B".repeat(64));
    let sums = format!("{a}  other.apk\r\n{b} *one.apk\r\nshort  two.apk\n{a}  x one.apk\n");
    let github = GitHub::with(vec![at(PATH, 200, sums)]);
    let net = net_by(Ok(None));
    for (tag, name, sum) in [
        ("v1.2.3", "one.apk", Some("b".repeat(64))),
        ("v1.2.3", "two.apk", None),
        ("v1.2.3", "three.apk", None),
        ("v1.2.4", "one.apk", None),
        ("nightly", "one.apk", None),
    ] {
        let found = github.source.sum(&net, tag, name).await.unwrap();
        assert_eq!(found, sum, "{tag} {name}");
    }
    let github = GitHub::with(vec![at(PATH, 503, "")]);
    assert!(github.source.sum(&net, "v1.2.3", "one.apk").await.is_err());
}

use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

use concord_proto::ApiError;
use futures_util::future::join_all;
use serde_json::{json, Value as Json};

use super::at;
use super::net::Web;
use crate::icon_cache::{directory, IconCache, Icons};
use crate::net::{Net, Site, Terms};
use crate::worker::{Owned, Worker};

const DAY: Duration = Duration::from_secs(24 * 60 * 60);

struct Direct;

impl Site for Direct {
    fn terms(&self) -> Result<Terms, ApiError> {
        Ok(Terms {
            proxy: Ok(None),
            user_agent: "FlClash/v0".into(),
            checks_certificates: true,
        })
    }

    fn log(&self, _: &str) {}
}

fn cache(home: &Path) -> Arc<IconCache> {
    let icons = Icons::new(&at(home));
    let icons = Worker::start("icons", || Ok(icons)).unwrap();
    IconCache::new(Arc::new(icons), Net::new(Arc::new(Direct), Arc::default()))
}

fn names(directory: &Path) -> Vec<String> {
    let entries = fs::read_dir(directory).unwrap();
    let names = entries.map(|entry| entry.unwrap().file_name().into_string().unwrap());
    let mut names: Vec<_> = names.collect();
    names.sort();
    names
}

async fn shown(cache: &Arc<IconCache>, url: &str) -> (String, Json) {
    let icon = cache.clone().get(url.into()).await.unwrap();
    let icon = serde_json::to_value(icon).unwrap();
    let file = PathBuf::from(icon["file"].as_str().unwrap());
    (fs::read_to_string(file).unwrap(), icon["stale"].clone())
}

#[tokio::test]
async fn only_a_whole_answer_takes_the_place_of_an_icon() {
    let home = tempfile::tempdir().unwrap();
    let cache = cache(home.path());
    let answers = [
        "HTTP/1.1 200 OK\r\nCache-Control: no-cache\r\nContent-Length: 3\r\n\r\nold",
        "HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\n\r\nne",
        "HTTP/1.1 204 No Content\r\n\r\n",
        "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nnew",
    ];
    let mut answers = answers.into_iter();
    let web = Web::serving(move |_| answers.next().unwrap().into()).await;
    let url = format!("http://127.0.0.1:{}/icon", web.port);
    assert_eq!(shown(&cache, &url).await, ("old".into(), json!(false)));
    let kept = names(&directory(&at(home.path())));
    for status in ["206", "204"] {
        let error = cache.clone().refresh(url.clone()).await.unwrap_err();
        assert_eq!(error.message, status);
        assert_eq!(shown(&cache, &url).await, ("old".into(), json!(true)));
        assert_eq!(names(&directory(&at(home.path()))), kept);
    }
    assert!(cache.clone().refresh(url.clone()).await.unwrap().is_some());
    assert_eq!(shown(&cache, &url).await, ("new".into(), json!(false)));
}

#[tokio::test]
async fn an_icon_its_server_wants_asked_about_is_stale_at_once() {
    for control in ["max-age=0", "no-cache, max-age=60"] {
        let home = tempfile::tempdir().unwrap();
        let cache = cache(home.path());
        let web = Web::serving(move |_| {
            format!("HTTP/1.1 200 OK\r\nCache-Control: {control}\r\nContent-Length: 4\r\n\r\nicon")
        })
        .await;
        let url = format!("http://127.0.0.1:{}/icon", web.port);
        shown(&cache, &url).await;
        assert_eq!(shown(&cache, &url).await.1, json!(true), "{control}");
    }
}

/// Android's releases before 0.9.5 kept the icons of the installed apps there.
#[test]
fn a_file_without_an_entry_goes_after_a_day() {
    let home = tempfile::tempdir().unwrap();
    let mut icons = Icons::new(&at(home.path()));
    let directory = directory(&at(home.path()));
    fs::create_dir_all(&directory).unwrap();
    for (name, age) in [("com.example_1.webp", 2), ("now.part", 0)] {
        let file = File::create(directory.join(name)).unwrap();
        file.set_modified(SystemTime::now() - DAY * age).unwrap();
    }
    icons.wake();
    assert_eq!(names(&directory), ["now.part"]);
}

#[tokio::test]
async fn an_icon_is_downloaded_once_and_then_only_asked_about() {
    let home = tempfile::tempdir().unwrap();
    let cache = cache(home.path());
    let web = Web::serving(|asked| {
        let (status, body) = match asked.to_lowercase().contains("if-none-match: \"one\"") {
            true => ("304 Not Modified\r\nCache-Control: max-age=60", ""),
            false => ("200 OK\r\nCache-Control: no-cache", "icon"),
        };
        let length = body.len();
        format!("HTTP/1.1 {status}\r\nETag: \"one\"\r\nContent-Length: {length}\r\n\r\n{body}")
    })
    .await;
    let url = format!("http://127.0.0.1:{}/icon?token=secret", web.port);
    let asked = join_all((0..10).map(|_| shown(&cache, &url))).await;
    assert!(asked.iter().all(|(icon, _)| icon == "icon"), "{asked:?}");
    assert_eq!(web.seen().len(), 1);
    assert_eq!(shown(&cache, &url).await, ("icon".into(), json!(true)));
    assert_eq!(cache.clone().refresh(url.clone()).await.unwrap(), None);
    assert_eq!(shown(&cache, &url).await, ("icon".into(), json!(false)));
    assert_eq!(web.seen().len(), 2);

    let directory = directory(&at(home.path()));
    for name in names(&directory) {
        let text = fs::read_to_string(directory.join(&name)).unwrap();
        assert!(
            !format!("{name} {text}").contains("secret"),
            "{name} {text}"
        );
    }
}

#[test]
fn the_icons_longest_unused_make_room() {
    let home = tempfile::tempdir().unwrap();
    let mut icons = Icons::new(&at(home.path()));
    let directory = directory(&at(home.path()));
    fs::create_dir_all(&directory).unwrap();
    let size = 8 << 20;
    for days in 0..9 {
        let file = directory.join(days.to_string());
        File::create(&file).unwrap().set_len(size).unwrap();
        let about = file.with_added_extension("json");
        fs::write(&about, json!({"expires": 0, "size": size}).to_string()).unwrap();
        let about = File::options().append(true).open(about).unwrap();
        about.set_modified(SystemTime::now() - DAY * days).unwrap();
    }
    icons.wake();
    let kept: Vec<_> = (0..6)
        .flat_map(|n| [n.to_string(), format!("{n}.json")])
        .collect();
    assert_eq!(names(&directory), kept);
}

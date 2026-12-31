use std::collections::BTreeMap;
use std::fs;
use std::sync::{Arc, Mutex};

use concord_common::sync::lock;
use concord_proto::ApiError;
use md5::{Digest, Md5};
use serde_json::{json, Value as Json};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};

use super::net::{bench, Bench};
use crate::backup::web_dav::{Listing, Sending, WebDav};
use crate::backup::Halt;

pub(crate) const DIRECTORY: &str = "/base/FlClash/";
const FILE: &str = "/base/FlClash/my%20backup.zip";
const PART: &str = "/base/FlClash/part-0a";

pub(crate) struct Asked {
    pub method: String,
    pub path: String,
    /// Lower case, but for what is said in it.
    headers: BTreeMap<String, String>,
}

impl Asked {
    pub fn header(&self, name: &str) -> &str {
        self.headers.get(name).map_or("", String::as_str)
    }
}

pub(crate) enum Act {
    Serve,
    /// The connection ends in the middle of what is sent, which is kept.
    Break,
    /// It is done, and the connection ends without an answer.
    Lose,
    /// What is sent is kept, and there is no answer while the client waits.
    Hang,
    /// The lines after `HTTP/1.1`, and nothing is done.
    Answer(String),
}

pub(crate) fn status(line: &str) -> Act {
    Act::Answer(format!("{line}\r\nContent-Length: 0\r\n\r\n"))
}

type Rule = Box<dyn FnMut(&Asked) -> Act + Send>;

/// A WebDAV server on this device that keeps its files in memory.
pub(crate) struct Dav {
    pub port: u16,
    pub files: Arc<Mutex<BTreeMap<String, Vec<u8>>>>,
    pub seen: Arc<Mutex<Vec<Asked>>>,
}

impl Dav {
    pub async fn serving(mut rule: impl FnMut(&Asked) -> Act + Send + 'static) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let dav = Dav {
            port: listener.local_addr().unwrap().port(),
            files: Arc::default(),
            seen: Arc::default(),
        };
        let (files, seen) = (dav.files.clone(), dav.seen.clone());
        tokio::spawn(async move {
            let mut rule: Rule = Box::new(move |asked| rule(asked));
            loop {
                let (stream, _) = listener.accept().await.unwrap();
                if let Some(asked) = one(stream, &mut rule, &files).await {
                    lock(&seen).push(asked);
                }
            }
        });
        dav
    }

    pub fn account(&self) -> Json {
        json!({
            "uri": format!("http://127.0.0.1:{}/base/", self.port),
            "user": "me",
            "password": "secret",
            "fileName": "my backup.zip",
        })
    }

    pub fn put(&self, path: &str, text: &str) {
        lock(&self.files).insert(path.into(), text.into());
    }

    /// The name of the last one there.
    pub fn backup(&self) -> String {
        let last = self.names().pop().unwrap();
        last.rsplit('/').next().unwrap().to_owned()
    }

    pub fn names(&self) -> Vec<String> {
        lock(&self.files).keys().cloned().collect()
    }

    pub fn calls(&self) -> Vec<String> {
        let seen = lock(&self.seen);
        seen.iter().map(|asked| asked.method.clone()).collect()
    }
}

async fn one(
    mut stream: TcpStream,
    rule: &mut Rule,
    files: &Mutex<BTreeMap<String, Vec<u8>>>,
) -> Option<Asked> {
    let mut head = vec![];
    while !head.ends_with(b"\r\n\r\n") {
        head.push(stream.read_u8().await.ok()?);
    }
    let head = String::from_utf8(head).unwrap();
    let (first, rest) = head.split_once("\r\n").unwrap();
    let mut first = first.split(' ').map(str::to_owned);
    let headers = rest.lines().filter_map(|line| line.split_once(": "));
    let asked = Asked {
        method: first.next().unwrap(),
        path: first.next().unwrap(),
        headers: headers
            .map(|(name, value)| (name.to_lowercase(), value.to_owned()))
            .collect(),
    };
    let act = rule(&asked);
    let size: usize = asked.header("content-length").parse().unwrap_or(0);
    let is_broken = matches!(act, Act::Break);
    let mut body = vec![0; if is_broken { size / 2 } else { size }];
    stream.read_exact(&mut body).await.ok()?;
    if matches!(act, Act::Break | Act::Hang) && asked.method == "PUT" {
        lock(files).insert(asked.path.clone(), body.clone());
    }
    let answer = match act {
        Act::Answer(answer) => format!("HTTP/1.1 {answer}").into_bytes(),
        Act::Serve => served(&asked, body, &mut lock(files)),
        Act::Lose => {
            served(&asked, body, &mut lock(files));
            vec![]
        }
        Act::Hang => {
            let _ = stream.read_to_end(&mut vec![]).await;
            return Some(asked);
        }
        Act::Break if size > 0 => vec![],
        Act::Break => b"HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nhalf".to_vec(),
    };
    let _ = stream.write_all(&answer).await;
    let _ = stream.shutdown().await;
    Some(asked)
}

fn served(asked: &Asked, body: Vec<u8>, files: &mut BTreeMap<String, Vec<u8>>) -> Vec<u8> {
    let path = asked.path.clone();
    let mut found = vec![];
    let status = match &*asked.method {
        "PROPFIND" => {
            found = multistatus(&path, asked.header("depth") == "1", files);
            match found.is_empty() {
                true => "404 Not Found",
                false => "207 Multi-Status",
            }
        }
        "MKCOL" => {
            files.entry(path).or_default();
            "201 Created"
        }
        "PUT" if files.contains_key(&path) && asked.header("if-none-match") == "*" => {
            "412 Precondition Failed"
        }
        "PUT" => {
            files.insert(path, body);
            "201 Created"
        }
        "MOVE" => {
            let to = url::Url::parse(asked.header("destination")).unwrap();
            match files.contains_key(to.path()) && asked.header("overwrite") == "F" {
                true => "412 Precondition Failed",
                false => {
                    let moved = files.remove(&path).unwrap();
                    files.insert(to.path().into(), moved);
                    "201 Created"
                }
            }
        }
        "DELETE" => {
            files.remove(&path);
            "204 No Content"
        }
        "GET" => match files.get(&path) {
            Some(file) => {
                found.clone_from(file);
                "200 OK"
            }
            None => "404 Not Found",
        },
        method => panic!("{method}"),
    };
    let head = format!(
        "HTTP/1.1 {status}\r\nContent-Length: {}\r\n\r\n",
        found.len()
    );
    [head.into_bytes(), found].concat()
}

/// A path that ends in `/` is a directory. Empty where there is nothing.
fn multistatus(path: &str, with_children: bool, files: &BTreeMap<String, Vec<u8>>) -> Vec<u8> {
    let is_root = path == "/base/";
    if !is_root && !files.contains_key(path) {
        return vec![];
    }
    let children = files.keys().filter(|file| {
        let name = file.strip_prefix(path).unwrap_or_default();
        with_children && !name.is_empty() && !name.trim_end_matches('/').contains('/')
    });
    let mut answer = "<?xml version=\"1.0\"?><d:multistatus xmlns:d=\"DAV:\">".to_owned();
    for path in [path].into_iter().chain(children.map(|path| &**path)) {
        let kind = match path.ends_with('/') {
            true => "<d:resourcetype><d:collection/></d:resourcetype>".to_owned(),
            false => format!(
                "<d:resourcetype/><d:getcontentlength>{}</d:getcontentlength>\
                 <d:getlastmodified>Sun, 06 Nov 1994 08:49:37 GMT</d:getlastmodified>",
                files[path].len()
            ),
        };
        answer += &format!(
            "<d:response><d:href>{path}</d:href><d:propstat><d:prop>{kind}</d:prop>\
             <d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>"
        );
    }
    (answer + "</d:multistatus>").into_bytes()
}

struct Case {
    bench: Bench,
    web_dav: WebDav,
    /// Of several pieces.
    backup: String,
}

impl Case {
    fn of(dav: &Dav) -> Self {
        let bench = bench(Ok(None));
        let backup = "new ".repeat(100_000);
        fs::write(bench.home.path().join("made"), &backup).unwrap();
        Case {
            web_dav: WebDav::new(&bench.net, bench.home.path(), &dav.account()).unwrap(),
            bench,
            backup,
        }
    }

    async fn list(&self) -> Result<Listing, ApiError> {
        told(self.web_dav.list().await)
    }

    async fn names(&self) -> Vec<String> {
        let files = self.list().await.unwrap().files;
        files.into_iter().map(|file| file.name).collect()
    }

    /// Answers the name it was given.
    async fn upload(&self) -> Result<String, ApiError> {
        let made = self.bench.home.path().join("made");
        let (_halts, halt) = Halt::new();
        let sending = Sending {
            file: &made,
            os: "linux",
            sender: "0a",
            moved: Default::default(),
            halt: &halt,
        };
        let done = self.web_dav.upload(&self.list().await?, &sending).await;
        told(done).map(|file| file.name)
    }

    async fn download(&self, name: &str) -> Result<String, ApiError> {
        let got = self.bench.home.path().join("got");
        let done = self.web_dav.download(name, &got);
        told(done.await).map(|()| fs::read_to_string(got).unwrap())
    }
}

fn told<T>(done: Result<T, ApiError>) -> Result<T, ApiError> {
    if let Err(error) = &done {
        let error = format!("{error:?}");
        assert!(
            !error.contains("secret") && !error.contains("127.0.0.1"),
            "{error}"
        );
    }
    done
}

#[tokio::test]
async fn an_upload_that_breaks_leaves_the_last_backup_and_no_other() {
    let mut puts = 0;
    let dav = Dav::serving(move |asked| {
        puts += usize::from(asked.method == "PUT");
        match (&*asked.method, puts) {
            ("PUT", 1) => Act::Break,
            _ => Act::Serve,
        }
    })
    .await;
    dav.put(DIRECTORY, "");
    dav.put(FILE, "last");
    let case = Case::of(&dav);
    case.upload().await.unwrap_err();
    assert_eq!(case.names().await, ["my backup.zip"]);
    assert_eq!(dav.names(), [DIRECTORY, FILE]);
    let name = case.upload().await.unwrap();
    assert_eq!(case.names().await, [&*name, "my backup.zip"]);
    assert_eq!(case.download(&name).await.unwrap(), case.backup);
    assert_eq!(case.download("my backup.zip").await.unwrap(), "last");
    assert_eq!(dav.names().len(), 3);
}

fn hash(text: &str) -> String {
    let digest = Md5::digest(text);
    digest.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn knows_the_password(asked: &Asked) -> bool {
    let Some(login) = asked.header("authorization").strip_prefix("Digest ") else {
        return false;
    };
    let said = login.split(", ").filter_map(|said| said.split_once('='));
    let said: BTreeMap<_, _> = said.map(|(key, it)| (key, it.trim_matches('"'))).collect();
    let of = |key: &str| said.get(key).copied().unwrap_or_default();
    let who = hash("me:the server:secret");
    let what = hash(&format!("{}:{}", asked.method, asked.path));
    let (nonce, count, own, qop) = (of("nonce"), of("nc"), of("cnonce"), of("qop"));
    let answer = hash(&format!("{who}:{nonce}:{count}:{own}:{qop}:{what}"));
    of("uri") == asked.path && of("response") == answer
}

#[tokio::test]
async fn a_server_that_asks_for_a_digest_gets_one() {
    let dav = Dav::serving(|asked| match knows_the_password(asked) {
        true => Act::Serve,
        false => Act::Answer(
            "401 Unauthorized\r\n\
             WWW-Authenticate: Digest realm=\"the server\", qop=\"auth\", nonce=\"once\", \
             algorithm=md5\r\n\
             Content-Length: 0\r\n\r\n"
                .into(),
        ),
    })
    .await;
    let case = Case::of(&dav);
    dav.put(DIRECTORY, "");
    let name = case.upload().await.unwrap();
    assert_eq!(case.download(&name).await.unwrap(), case.backup);
    // Only the first is refused.
    let calls = ["PROPFIND", "PROPFIND", "PUT", "MOVE", "GET"];
    assert_eq!(dav.calls(), calls);

    let mut account = dav.account();
    account["password"] = "wrong".into();
    let wrong = WebDav::new(&case.bench.net, case.bench.home.path(), &account).unwrap();
    let error = wrong.list().await.err().unwrap();
    assert!(error.message.starts_with("401 "), "{error:?}");
}

#[tokio::test]
async fn a_redirected_upload_arrives_without_the_login() {
    let other = Dav::serving(|_| Act::Serve).await;
    let to = format!("http://127.0.0.1:{}", other.port);
    let dav = Dav::serving(move |asked| match &*asked.method {
        "PUT" => status(&format!(
            "307 Temporary Redirect\r\nLocation: {to}{}",
            asked.path
        )),
        "MOVE" => status("204 No Content"),
        _ => Act::Serve,
    })
    .await;
    dav.put(DIRECTORY, "");
    let case = Case::of(&dav);
    case.upload().await.unwrap();
    assert_eq!(lock(&other.files)[PART], case.backup.as_bytes());
    for asked in &*lock(&dav.seen) {
        assert_eq!(asked.header("authorization"), "Basic bWU6c2VjcmV0");
    }
    assert_eq!(lock(&other.seen)[0].header("authorization"), "");
}

#[tokio::test]
async fn a_download_is_the_whole_file_or_none() {
    let part = |range: &str| format!("206 Partial Content\r\n{range}Content-Length: 3\r\n\r\nall");
    let whole = "Content-Range: Bytes 0-2/3\r\n";
    let cases = [
        ("200 OK\r\nContent-Length: 3\r\n\r\nall".into(), Ok(())),
        (part(whole), Ok(())),
        (part("Content-Range: bytes 0-2/9\r\n"), Err("206 ")),
        (
            part(&format!("{whole}Content-Range: bytes 3-5/9\r\n")),
            Err("206 "),
        ),
        (
            "404 Not Found\r\nContent-Length: 0\r\n\r\n".into(),
            Err("404 "),
        ),
        (
            "200 OK\r\nContent-Length: 536870913\r\n\r\n".into(),
            Err("more than 536870912 bytes"),
        ),
    ];
    for (answer, expected) in cases {
        let told = answer.clone();
        let dav = Dav::serving(move |_| Act::Answer(told.clone())).await;
        match (Case::of(&dav).download("backup.zip").await, expected) {
            (Ok(file), Ok(())) => assert_eq!(file, "all"),
            (Err(error), Err(expected)) => {
                assert!(error.message.starts_with(expected), "{error:?}");
            }
            (got, _) => panic!("{answer}: {got:?}"),
        }
    }
}

#[tokio::test]
async fn a_name_of_no_file_asks_the_server_for_nothing() {
    let dav = Dav::serving(|_| Act::Serve).await;
    let case = Case::of(&dav);
    for name in ["", ".", "..", "a/", "a//b", "/a", "a/../b", "a/b"] {
        let error = case.download(name).await.unwrap_err();
        let error = serde_json::to_value(error.data).unwrap();
        assert_eq!(error["reason"], "backup_file_name", "{name}");
    }
    assert_eq!(dav.calls(), [""; 0]);
}

#[tokio::test]
async fn a_backup_never_takes_the_place_of_another() {
    for renames in [true, false] {
        let mut is_first = true;
        let dav = Dav::serving(move |asked| match &*asked.method {
            "MOVE" if !renames => status("405 Method Not Allowed"),
            // Another device took the name since the list.
            "MOVE" if std::mem::take(&mut is_first) => status("412 Precondition Failed"),
            _ => Act::Serve,
        })
        .await;
        let case = Case::of(&dav);
        let mut names = vec![];
        for _ in 0..3 {
            names.push(case.upload().await.unwrap());
        }
        let mut listed = case.names().await;
        listed.sort();
        names.sort();
        assert_eq!(listed, names, "{renames}");
        for asked in &*lock(&dav.seen) {
            let is_backup = asked.path.starts_with("/base/FlClash/FlClash_backup_");
            match &*asked.method {
                "MOVE" => assert_eq!(asked.header("overwrite"), "F"),
                "PUT" if is_backup => assert_eq!(asked.header("if-none-match"), "*"),
                _ => {}
            }
        }
        assert_eq!(dav.names().len(), 4, "{:?}", dav.names());
    }
}

#[tokio::test]
async fn what_breaks_on_a_server_that_cannot_rename_is_no_backup() {
    let is_down = Arc::new(Mutex::new(false));
    let down = is_down.clone();
    let mut is_first = true;
    let dav = Dav::serving(move |asked| {
        let is_backup = asked.path.starts_with("/base/FlClash/FlClash_backup_");
        match &*asked.method {
            _ if *lock(&down) => status("503 Service Unavailable"),
            "MOVE" => status("501 Not Implemented"),
            "PUT" if is_backup && std::mem::take(&mut is_first) => {
                *lock(&down) = true;
                Act::Break
            }
            _ => Act::Serve,
        }
    })
    .await;
    dav.put(DIRECTORY, "");
    dav.put(FILE, "last");
    let case = Case::of(&dav);
    case.upload().await.unwrap_err();
    *lock(&is_down) = false;
    let half = dav
        .names()
        .into_iter()
        .find(|name| name.contains("/FlClash_backup_"));
    assert!(half.is_some(), "{:?}", dav.names());
    assert_eq!(case.names().await, ["my backup.zip"]);

    let name = case.upload().await.unwrap();
    assert_eq!(case.names().await, [&*name, "my backup.zip"]);
    assert_eq!(case.download(&name).await.unwrap(), case.backup);
    assert_eq!(dav.names().len(), 3, "{:?}", dav.names());
}

#[tokio::test]
async fn a_rename_whose_answer_is_lost_makes_one_backup() {
    let dav = Dav::serving(|asked| match &*asked.method {
        "MOVE" => Act::Lose,
        _ => Act::Serve,
    })
    .await;
    let case = Case::of(&dav);
    let name = case.upload().await.unwrap();
    assert_eq!(case.names().await, [name]);
    assert_eq!(dav.names().len(), 2, "{:?}", dav.names());
}

#[tokio::test]
async fn only_backups_are_listed() {
    let dav = Dav::serving(|_| Act::Serve).await;
    let new = "FlClash_backup_ohos_20261224T084937Z.zip";
    for name in [
        "",
        "backup.zip",
        "my%20backup.zip",
        "notes.txt",
        "part-0b",
        "old/",
        "old/mine.zip",
        "FlClash_backup_linux_20261224T084938Z.zip/",
        "FlClash_backup_linux_2999991231T000000Z.zip",
        new,
    ] {
        dav.put(&format!("{DIRECTORY}{name}"), "it");
    }
    let mut case = Case::of(&dav);
    assert_eq!(case.names().await, [new, "my backup.zip", "backup.zip"]);
    assert_eq!(dav.calls().len(), 1);

    let mut account = dav.account();
    for (name, is_listed) in [("old/mine.zip", true), ("old/../notes.txt", false)] {
        account["fileName"] = name.into();
        case.web_dav = WebDav::new(&case.bench.net, case.bench.home.path(), &account).unwrap();
        assert_eq!(case.names().await.contains(&name.to_owned()), is_listed);
        assert_eq!(case.download(name).await.is_ok(), is_listed);
    }
}

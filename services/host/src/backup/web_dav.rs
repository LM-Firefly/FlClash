use std::collections::HashSet;
use std::fs;
use std::ops::ControlFlow;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use concord_proto::{ApiError, ErrorData};
use hyper::header::CONTENT_RANGE;
use hyper::{Method, StatusCode};
use percent_encoding::{utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};
use serde::{Deserialize, Serialize};
use serde_json::Value as Json;
use tokio::sync::watch;
use url::Url;

use super::listing::{children, entries, parts, Entry};
use super::names::{made_at, parsed, ONLY};
use super::{too_large, Halt, Scratch, MAX_BYTES};
use crate::files::is_plain_name;
use crate::net::{self, single, web, Login, Moved, Net, Reply, Request, Timeout};
use crate::settings::password;
use crate::Error;

type Answer<T> = Result<T, ApiError>;

const DIRECTORY: &str = "FlClash";
const CONNECT: Duration = Duration::from_secs(8);
const LIMIT: Timeout = Timeout::Idle {
    connect: CONNECT,
    idle: Duration::from_secs(60),
};
const MOST_LISTED: u64 = 8 << 20;
/// A server that says one of these did not rename and will not: it knows no
/// `MOVE`, or not the address it has behind a proxy.
const CANNOT_RENAME: [u16; 5] = [400, 403, 405, 501, 502];
const TAKEN: &str = "web_dav_taken";
const NAMES_TRIED: usize = 5;
const NAME: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'.')
    .remove(b'_')
    .remove(b'~');

/// As `davProps` is stored.
#[derive(Deserialize, PartialEq, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "DavAccount"))]
#[serde(rename_all = "camelCase")]
pub(crate) struct Account {
    uri: String,
    user: String,
    pub password: String,
    file_name: String,
}

impl Account {
    fn of(stored: &Json) -> Answer<Self> {
        let account = Account::deserialize(stored);
        let mut account = account.map_err(|error| ApiError::invalid_params(error.to_string()))?;
        account.password = password::shown(&account.password);
        Ok(account)
    }
}

pub(crate) fn is_same_account(one: &Json, other: &Json) -> bool {
    one == other || Account::of(one).ok() == Account::of(other).ok()
}

#[derive(Clone, Serialize)]
#[cfg_attr(test, derive(schemars::JsonSchema), schemars(rename = "BackupFile"))]
pub(crate) struct File {
    pub name: String,
    os: Option<String>,
    /// In milliseconds since 1970.
    #[cfg_attr(test, schemars(extend("format" = "unix-ms")))]
    time: Option<i64>,
    size: Option<u64>,
}

pub(crate) struct Listing {
    /// Newest first, and only whole ones.
    pub files: Vec<File>,
    /// Of all there is in the directory, or none if there is no directory.
    names: Option<HashSet<String>>,
}

pub(crate) struct Sending<'a> {
    pub file: &'a Path,
    pub os: &'a str,
    pub sender: &'a str,
    pub moved: watch::Sender<Moved>,
    pub halt: &'a Halt,
}

pub(crate) struct WebDav {
    net: Net,
    home: PathBuf,
    base: Url,
    login: Option<Arc<Login>>,
    file_name: String,
}

impl WebDav {
    pub fn new(net: &Net, home: &Path, account: &Json) -> Answer<Self> {
        let account = Account::of(account)?;
        let is_known = !account.user.is_empty() || !account.password.is_empty();
        let mut base = web(Url::parse(account.uri.trim()))?;
        let _has_a_host = base.set_username("").and(base.set_password(None));
        base.set_query(None);
        base.set_fragment(None);
        Ok(WebDav {
            net: net.clone(),
            home: home.to_owned(),
            base,
            login: is_known.then(|| Arc::new(Login::new(account.user, account.password))),
            file_name: account.file_name,
        })
    }

    pub async fn list(&self) -> Answer<Listing> {
        let Some(found) = self.find(DIRECTORY, true, "1").await? else {
            if self.find("", true, "0").await?.is_none() {
                let message = "the server has nothing at this address";
                return Err(ApiError::rejected_because("web_dav_address", message));
            }
            let (files, names) = (vec![], None);
            return Ok(Listing { files, names });
        };
        let found = children(found, parts(&self.url(DIRECTORY, true)));
        let names: HashSet<_> = found.iter().map(|(name, _)| name.clone()).collect();
        let broken: HashSet<_> = names.iter().filter_map(|name| marked(name)).collect();
        let files = found.iter().filter(|(name, entry)| {
            !entry.is_directory && is_plain_name(name) && !broken.contains(&**name)
        });
        let mut files: Vec<_> = files
            .filter_map(|(name, entry)| self.backup(name, entry))
            .collect();
        // One in a directory of its own was made there by hand.
        if self.file_name.contains('/') && self.is_known(&self.file_name) {
            let entry = self
                .file(&format!("{DIRECTORY}/{}", self.file_name))
                .await?;
            files.extend(entry.and_then(|entry| self.backup(&self.file_name, &entry)));
        }
        files.sort_by(|one, other| (other.time, &other.name).cmp(&(one.time, &one.name)));
        let names = Some(names);
        Ok(Listing { files, names })
    }

    /// To a name of its own first, so that one broken off is no backup. It never
    /// takes the place of another.
    pub async fn upload(&self, listing: &Listing, sending: &Sending<'_>) -> Answer<File> {
        if listing.names.is_none() {
            let make = self.request(extension(b"MKCOL"), DIRECTORY, true);
            self.expect(make, &[200, 201, 204, 405]).await?;
        }
        self.sweep(listing, sending.sender).await;
        let size = fs::metadata(sending.file).map_err(Error::io(sending.file))?;
        let size = size.len();
        let part = format!("{DIRECTORY}/part-{}", sending.sender);
        let put = self.put(&part, sending.file, sending.moved.clone(), false);
        if let Err(error) = sending.halt.unless(put).await {
            self.discard(&part).await;
            return Err(error);
        }
        let now = SystemTime::now().duration_since(UNIX_EPOCH);
        let now = now.unwrap_or_default().as_secs() as i64;
        let taken = |name: &String| listing.names.iter().any(|names| names.contains(name));
        let names = (now..).map(|at| made_at(sending.os, at));
        for name in names.filter(|name| !taken(name)).take(NAMES_TRIED) {
            if let ControlFlow::Break(done) = self.name(&part, &name, size, sending).await {
                let time = parsed(&name).map(|(_, at)| at * 1000);
                return done.map(|()| File {
                    os: Some(sending.os.to_owned()),
                    time,
                    size: Some(size),
                    name,
                });
            }
        }
        self.discard(&part).await;
        Err(refused(
            &extension(b"MOVE"),
            StatusCode::PRECONDITION_FAILED,
        ))
    }

    /// Gives the whole `part` its `name`, and goes on where that is taken.
    async fn name(
        &self,
        part: &str,
        name: &str,
        size: u64,
        sending: &Sending<'_>,
    ) -> ControlFlow<Answer<()>> {
        let target = format!("{DIRECTORY}/{name}");
        let method = extension(b"MOVE");
        let mut rename = self.request(method.clone(), part, false);
        rename.headers = vec![
            ("destination".into(), self.url(&target, false).into()),
            ("overwrite".into(), "F".into()),
        ];
        let answer = self.net.send(rename).await.map(|reply| reply.status);
        let error = match answer {
            Ok(StatusCode::OK | StatusCode::CREATED | StatusCode::NO_CONTENT) => {
                return ControlFlow::Break(Ok(()));
            }
            Ok(StatusCode::PRECONDITION_FAILED) => return ControlFlow::Continue(()),
            Ok(status) => refused(&method, status),
            Err(ref error) => error.clone(),
        };
        // It may have been renamed all the same, where the answer got lost.
        let there = self.file(&target).await;
        let cannot = answer.is_ok_and(|status| CANNOT_RENAME.contains(&status.as_u16()));
        ControlFlow::Break(match there {
            Ok(Some(file)) if file.size.is_none_or(|there| there == size) => Ok(()),
            Ok(None) if cannot => {
                let sent = self.send_named(&target, name, sending).await;
                self.discard(part).await;
                sent
            }
            _ => Err(error),
        })
    }

    /// Under its own name at once. Until it is whole, a marker beside it tells
    /// every device that it is not, also if nobody is left to delete it.
    async fn send_named(&self, target: &str, name: &str, sending: &Sending<'_>) -> Answer<()> {
        let marker = format!("{DIRECTORY}/part-{}-{name}", sending.sender);
        let note = self.scratch()?;
        fs::write(note.path(), name).map_err(Error::io(note.path()))?;
        let put = self.put(&marker, note.path(), watch::Sender::default(), false);
        if let Err(error) = put.await {
            self.discard(&marker).await;
            return Err(error);
        }
        let put = self.put(target, sending.file, sending.moved.clone(), true);
        match sending.halt.unless(put).await {
            Ok(()) => self.delete(&marker).await,
            Err(error) => {
                match is_taken(&error) {
                    true => _ = self.discard(&marker).await,
                    false => self.unmark(target, &marker).await,
                }
                Err(error)
            }
        }
    }

    /// Nothing else is being uploaded while this runs.
    async fn sweep(&self, listing: &Listing, sender: &str) {
        for marker in listing.names.iter().flatten() {
            let own = marker.strip_prefix(&format!("part-{sender}"));
            if let Some(name) = own.and_then(|_| marked(marker)) {
                let [target, marker] = [name, marker].map(|name| format!("{DIRECTORY}/{name}"));
                self.unmark(&target, &marker).await;
            }
        }
    }

    /// The marker stays for as long as what it marks.
    async fn unmark(&self, target: &str, marker: &str) {
        if self.discard(target).await {
            self.discard(marker).await;
        }
    }

    pub async fn download(&self, name: &str, into: &Path) -> Answer<()> {
        let mut request = self.request(Method::GET, &self.path(name)?, false);
        let encoding = ("accept-encoding".to_owned(), "identity".to_owned());
        request.headers.push(encoding);
        let reply = self.net.download(request, into, MAX_BYTES).await;
        let reply = reply.map_err(|error| match error.data {
            ErrorData::PayloadTooLarge { .. } => too_large().into(),
            _ => error,
        })?;
        match reply.status {
            StatusCode::OK => Ok(()),
            StatusCode::PARTIAL_CONTENT if is_whole(&reply, into) => Ok(()),
            status => Err(refused(&Method::GET, status)),
        }
    }

    pub async fn remove(&self, file: &File) -> Answer<()> {
        self.delete(&self.path(&file.name)?).await
    }

    fn backup(&self, name: &str, entry: &Entry) -> Option<File> {
        let made = parsed(name);
        if made.is_none() && ![ONLY, &self.file_name].contains(&name) {
            return None;
        }
        let time = made.map(|(_, at)| at).or(entry.modified);
        Some(File {
            name: name.to_owned(),
            os: made.map(|(os, _)| os.to_owned()),
            time: time.map(|seconds| seconds * 1000),
            size: entry.size,
        })
    }

    /// Servers name files too, and a name could lead anywhere.
    fn is_known(&self, name: &str) -> bool {
        name.split('/').all(is_plain_name) && (!name.contains('/') || name == self.file_name)
    }

    fn path(&self, name: &str) -> Answer<String> {
        if !self.is_known(name) {
            let message = "the file name does not name a file";
            return Err(ApiError::rejected_because("backup_file_name", message));
        }
        Ok(format!("{DIRECTORY}/{name}"))
    }

    async fn file(&self, path: &str) -> Answer<Option<Entry>> {
        let found = self.find(path, false, "0").await?;
        let mut found = found.into_iter().flatten();
        Ok(found.next().filter(|entry| !entry.is_directory))
    }

    async fn find(
        &self,
        path: &str,
        is_directory: bool,
        depth: &str,
    ) -> Answer<Option<Vec<Entry>>> {
        let method = extension(b"PROPFIND");
        let mut request = self.request(method.clone(), path, is_directory);
        request.headers.push(("depth".into(), depth.into()));
        let answer = self.scratch()?;
        let reply = self.net.download(request, answer.path(), MOST_LISTED);
        let reply = reply.await.map_err(|error| match error.data {
            ErrorData::PayloadTooLarge { .. } => unsupported(),
            _ => error,
        })?;
        match reply.status {
            StatusCode::MULTI_STATUS => {
                let text = fs::read(answer.path()).map_err(Error::io(answer.path()))?;
                entries(&text, &self.base).ok_or_else(unsupported).map(Some)
            }
            StatusCode::NOT_FOUND => Ok(None),
            StatusCode::METHOD_NOT_ALLOWED | StatusCode::NOT_IMPLEMENTED => Err(unsupported()),
            status if status.is_success() => Err(unsupported()),
            status => Err(refused(&method, status)),
        }
    }

    fn scratch(&self) -> Answer<Scratch> {
        let scratch = Scratch::new(&self.home);
        if let Some(temp) = scratch.path().parent() {
            fs::create_dir_all(temp).map_err(Error::io(temp))?;
        }
        Ok(scratch)
    }

    async fn put(
        &self,
        path: &str,
        file: &Path,
        moved: watch::Sender<Moved>,
        is_new: bool,
    ) -> Answer<()> {
        let mut request = self.request(Method::PUT, path, false);
        let kind = ("content-type", "application/octet-stream");
        let new = is_new.then_some(("if-none-match", "*"));
        let headers = [Some(kind), new].into_iter().flatten();
        request.headers = headers.map(|(name, it)| (name.into(), it.into())).collect();
        request.body = Some(file.to_owned());
        request.moved = moved;
        self.expect(request, &[200, 201, 204]).await
    }

    async fn delete(&self, path: &str) -> Answer<()> {
        let request = self.request(Method::DELETE, path, false);
        self.expect(request, &[200, 202, 204, 404]).await
    }

    async fn discard(&self, path: &str) -> bool {
        let mut request = self.request(Method::DELETE, path, false);
        request.timeout = Timeout::Whole(CONNECT);
        self.expect(request, &[200, 202, 204, 404]).await.is_ok()
    }

    async fn expect(&self, request: Request, accepted: &[u16]) -> Answer<()> {
        let method = request.method.clone();
        let status = self.net.send(request).await?.status;
        match accepted.contains(&status.as_u16()) {
            true => Ok(()),
            false => Err(refused(&method, status)),
        }
    }

    fn request(&self, method: Method, path: &str, is_directory: bool) -> Request {
        let mut request = Request::new(method, self.url(path, is_directory), LIMIT);
        request.login = self.login.clone();
        request
    }

    fn url(&self, path: &str, is_directory: bool) -> Url {
        let own = path.split('/');
        let own = own.map(|name| utf8_percent_encode(name, NAME).to_string());
        let names = self.base.path().split('/').map(str::to_owned).chain(own);
        let names = names.filter(|name| !name.is_empty());
        let mut path: String = names.map(|name| format!("/{name}")).collect();
        if is_directory {
            path.push('/');
        }
        let mut url = self.base.clone();
        url.set_path(&path);
        url
    }
}

fn extension(method: &'static [u8]) -> Method {
    Method::from_bytes(method).expect("a name of letters")
}

fn marked(marker: &str) -> Option<&str> {
    let (_, name) = marker.strip_prefix("part-")?.split_once('-')?;
    parsed(name).map(|_| name)
}

fn refused(method: &Method, status: StatusCode) -> ApiError {
    let reason = match status {
        StatusCode::UNAUTHORIZED => "web_dav_login",
        StatusCode::INSUFFICIENT_STORAGE => "web_dav_full",
        StatusCode::PRECONDITION_FAILED => TAKEN,
        _ => "request_bad_response",
    };
    net::refused(reason, status, format!("{} for {method}", status.as_str()))
}

fn is_taken(error: &ApiError) -> bool {
    matches!(&error.data, ErrorData::Rejected { reason: Some(reason), .. } if reason == TAKEN)
}

fn unsupported() -> ApiError {
    let message = "the server does not answer as WebDAV";
    ApiError::rejected_because("web_dav_unsupported", message)
}

/// Some servers answer a plain `GET` with a part that is all of it.
fn is_whole(reply: &Reply, file: &Path) -> bool {
    let range = single(&reply.headers, CONTENT_RANGE).and_then(|range| range.to_str().ok());
    let length = fs::metadata(file).map_or(0, |file| file.len());
    let whole = length.checked_sub(1);
    let whole = whole.map(|last| format!("bytes 0-{last}/{length}"));
    range
        .zip(whole)
        .is_some_and(|(range, whole)| range.trim().eq_ignore_ascii_case(&whole))
}

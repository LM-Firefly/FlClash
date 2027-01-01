//! Which release is the newest, and what its files are called.

use std::cmp::Ordering;
use std::collections::BTreeSet;
use std::sync::LazyLock;
use std::time::Duration;

use concord_proto::ApiError;
use hyper::header::LOCATION;
use hyper::{Method, StatusCode};
use percent_encoding::percent_decode_str;
use regex::Regex;
use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::Value as Json;
use url::Url;

use crate::net::{Net, Reply, Request, Timeout};

const REPOSITORY: &str = "concord-net/FlClash";
const PER_PAGE: usize = 100;
const PAGES: usize = 5;
const WITHIN: Duration = Duration::from_secs(30);
const LARGEST: u64 = 32 << 20;
const LARGEST_SUMS: u64 = 1 << 20;

/// Where the releases are.
pub(crate) struct Source {
    pub api: String,
    pub web: String,
}

impl Default for Source {
    fn default() -> Self {
        Source {
            api: format!("https://api.github.com/repos/{REPOSITORY}"),
            web: format!("https://github.com/{REPOSITORY}"),
        }
    }
}

#[derive(Clone, Deserialize)]
pub(crate) struct Release {
    #[serde(rename = "tag_name")]
    pub tag: String,
    #[serde(rename = "body")]
    pub notes: Option<String>,
}

#[derive(Deserialize)]
struct Listed {
    #[serde(flatten)]
    release: Release,
    draft: bool,
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
}

impl Source {
    pub fn file(&self, tag: &str, name: &str) -> String {
        format!("{}/releases/download/{tag}/{name}", self.web)
    }

    pub async fn newest(
        &self,
        net: &Net,
        prereleases: bool,
        log: &(dyn Fn(&str) + Send + Sync),
    ) -> Result<Release, ApiError> {
        match prereleases {
            false => self.latest(net, log).await,
            true => self.newest_of_all(net, log).await,
        }
    }

    /// The page still answers once the hourly quota of the API is spent.
    async fn latest(
        &self,
        net: &Net,
        log: &(dyn Fn(&str) + Send + Sync),
    ) -> Result<Release, ApiError> {
        match read(net, format!("{}/releases/latest", self.api)).await {
            Ok(release) => return Ok(release),
            Err(error) => log(&format!("the latest release was not told: {error}")),
        }
        let url = format!("{}/releases/latest", self.web);
        let mut page = Request::strict(Method::GET, url, Timeout::Whole(WITHIN));
        page.follows = false;
        let page = found(net.send(page).await?)?;
        let location = page.headers.get(LOCATION).and_then(|to| to.to_str().ok());
        let tag = location.and_then(tag_in);
        let tag = tag.ok_or_else(|| unknown("the page of the latest release names no tag"))?;
        Ok(Release { tag, notes: None })
    }

    /// `latest` never names a prerelease. The feed has no quota, but no notes
    /// either, and only the newest few, so each can be asked about.
    async fn newest_of_all(
        &self,
        net: &Net,
        log: &(dyn Fn(&str) + Send + Sync),
    ) -> Result<Release, ApiError> {
        match self.newest_listed(net).await {
            Ok(release) => return release.ok_or_else(|| unknown("no release is listed")),
            Err(error) => log(&format!("the releases were not listed: {error}")),
        }
        let feed = format!("{}/releases.atom", self.web);
        let feed = Request::strict(Method::GET, feed, Timeout::Whole(WITHIN));
        let feed = found(net.read(feed, LARGEST).await?)?;
        for tag in newest_first(tags_in(&String::from_utf8_lossy(&feed.body))) {
            if self.has_sums(net, &tag).await? {
                return Ok(Release { tag, notes: None });
            }
        }
        Err(unknown("no release is in the feed"))
    }

    async fn newest_listed(&self, net: &Net) -> Result<Option<Release>, ApiError> {
        for page in 1..=PAGES {
            let api = &self.api;
            let url = format!("{api}/releases?per_page={PER_PAGE}&page={page}");
            let listed: Vec<Json> = read(net, url).await?;
            let is_last = listed.len() < PER_PAGE;
            let listed = listed
                .into_iter()
                .filter_map(|one| Listed::deserialize(one).ok());
            let mut whole: Vec<_> = listed
                .filter(|one| !one.draft && one.has_sums())
                .map(|one| one.release)
                .collect();
            let tags = whole.iter().map(|release| release.tag.clone());
            if let Some(newest) = newest_first(tags).first() {
                whole.retain(|release| release.tag == *newest);
                return Ok(whole.pop());
            }
            if is_last {
                break;
            }
        }
        Ok(None)
    }

    /// The feed lists bare tags too, such as one whose release is still being built.
    async fn has_sums(&self, net: &Net, tag: &str) -> Result<bool, ApiError> {
        let Some(name) = sums_name(tag) else {
            return Ok(false);
        };
        let mut head = Request::strict(Method::HEAD, self.file(tag, &name), Timeout::Whole(WITHIN));
        head.follows = false;
        let reply = net.send(head).await?;
        match reply.status {
            StatusCode::NOT_FOUND => Ok(false),
            _ => found(reply).map(|_| true),
        }
    }

    /// What the file `name` is to hash to. None where the release lacks it.
    pub async fn sum(&self, net: &Net, tag: &str, name: &str) -> Result<Option<String>, ApiError> {
        let Some(sums) = sums_name(tag) else {
            return Ok(None);
        };
        let sums = Request::strict(Method::GET, self.file(tag, &sums), Timeout::Whole(WITHIN));
        let sums = net.read(sums, LARGEST_SUMS).await?;
        if sums.status == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        let sums = found(sums)?;
        Ok(sum_in(&String::from_utf8_lossy(&sums.body), name))
    }
}

impl Listed {
    fn has_sums(&self) -> bool {
        let name = sums_name(&self.release.tag);
        name.is_some_and(|name| self.assets.iter().any(|asset| asset.name == name))
    }
}

/// A redirect that is not followed is an answer too.
fn found(reply: Reply) -> Result<Reply, ApiError> {
    match reply.status.as_u16() {
        ..400 => Ok(reply),
        _ => Err(reply.refused()),
    }
}

async fn read<T: DeserializeOwned>(net: &Net, url: String) -> Result<T, ApiError> {
    let request = Request::strict(Method::GET, url, Timeout::Whole(WITHIN));
    let reply = net.read(request, LARGEST).await?;
    if !reply.status.is_success() {
        return Err(reply.refused());
    }
    serde_json::from_slice(&reply.body).map_err(|error| unknown(&error.to_string()))
}

fn unknown(message: &str) -> ApiError {
    ApiError::rejected_because("request_error", message)
}

fn tag_in(url: &str) -> Option<String> {
    let url = Url::parse(url).ok()?;
    let tag = url
        .path_segments()?
        .skip_while(|part| *part != "tag")
        .nth(1)?;
    Some(percent_decode_str(tag).decode_utf8().ok()?.into_owned())
}

fn tags_in(feed: &str) -> impl Iterator<Item = String> + '_ {
    static LINK: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r#"<link\b[^>]*\bhref="([^"]+)""#).expect("a pattern"));
    let links = LINK.captures_iter(feed);
    links.filter_map(|link| tag_in(&link[1]))
}

/// Only those a release can be made of and files be named after.
fn newest_first(tags: impl IntoIterator<Item = String>) -> Vec<String> {
    let tags: BTreeSet<_> = tags.into_iter().collect();
    let versions = tags.into_iter().filter_map(|tag| {
        let version = Version::parse(&tag).filter(Version::is_published)?;
        file_version(&tag).is_some().then_some((version, tag))
    });
    let mut versions: Vec<_> = versions.collect();
    versions.sort_by(|(a, _), (b, _)| b.compare(a));
    versions.into_iter().map(|(_, tag)| tag).collect()
}

/// As `ReleaseVersion` in `lib/common/release_version.dart` has it.
#[derive(Default)]
pub(super) struct Version {
    core: [u64; 3],
    prerelease: Vec<String>,
    build: u64,
}

impl Version {
    pub fn parse(tag: &str) -> Option<Self> {
        static TAG: LazyLock<Regex> = LazyLock::new(|| {
            let pattern = concat!(
                r"^v?([0-9]+)\.([0-9]+)\.([0-9]+)",
                r"(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9]+))?$",
            );
            Regex::new(pattern).expect("a pattern")
        });
        let parts = TAG.captures(tag.trim())?;
        let number = |at: usize| parts[at].parse().ok();
        let prerelease = parts.get(4).map(|part| part.as_str().split('.'));
        Some(Version {
            core: [number(1)?, number(2)?, number(3)?],
            prerelease: prerelease
                .into_iter()
                .flatten()
                .map(str::to_owned)
                .collect(),
            build: parts
                .get(5)
                .map_or(Some(0), |build| build.as_str().parse().ok())?,
        })
    }

    /// Semver ranks the `-rs.N` tags of a former preview above `-pre.N`.
    pub(super) fn is_published(&self) -> bool {
        match &self.prerelease[..] {
            [] => self.build == 0,
            [kind, number] => kind == "pre" && is_number(number),
            _ => false,
        }
    }

    /// The build, of a prerelease made again, only breaks a tie.
    pub fn compare(&self, other: &Self) -> Ordering {
        let (ours, theirs) = (&self.prerelease, &other.prerelease);
        let before = || match (ours.is_empty(), theirs.is_empty()) {
            (false, false) => {
                let mut parts = ours.iter().zip(theirs).map(|(a, b)| compare_parts(a, b));
                let differs = parts.find(|order| order.is_ne());
                differs.unwrap_or_else(|| ours.len().cmp(&theirs.len()))
            }
            (is_ours_whole, is_theirs_whole) => is_ours_whole.cmp(&is_theirs_whole),
        };
        let core = self.core.cmp(&other.core);
        core.then_with(before)
            .then_with(|| self.build.cmp(&other.build))
    }
}

fn is_number(part: &str) -> bool {
    !part.is_empty() && part.bytes().all(|byte| byte.is_ascii_digit())
}

fn compare_parts(a: &str, b: &str) -> Ordering {
    match (is_number(a), is_number(b)) {
        (true, true) => {
            let (a, b) = (a.trim_start_matches('0'), b.trim_start_matches('0'));
            a.len().cmp(&b.len()).then_with(|| a.cmp(b))
        }
        (false, false) => a.cmp(b),
        (is_a_number, is_b_number) => is_b_number.cmp(&is_a_number),
    }
}

/// `lib/common/release_asset.dart` names the files so when they are built, and
/// `tests/release_assets.json` holds the two to the same names.
fn file_version(tag: &str) -> Option<String> {
    static VERSION: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$").expect("a pattern")
    });
    let version = tag.strip_prefix('v').unwrap_or(tag).replace('+', ".");
    VERSION.is_match(&version).then_some(version)
}

pub(super) fn sums_name(tag: &str) -> Option<String> {
    Some(format!("FlClash-{}-SHA256SUMS", file_version(tag)?))
}

/// The file an app replaces itself with, `arch` being as Rust names it.
pub(super) fn asset_name(tag: &str, os: &str, arch: &str) -> Option<String> {
    let version = file_version(tag)?;
    let end = match os {
        "android" => ".apk",
        "windows" => "-setup.exe",
        "macos" => ".dmg",
        _ => return None,
    };
    let arch = match arch {
        "aarch64" => "arm64",
        "x86_64" => "amd64",
        "arm" if os == "android" => "armv7",
        _ => return None,
    };
    Some(format!("FlClash-{version}-{os}-{arch}{end}"))
}

fn sum_in(sums: &str, name: &str) -> Option<String> {
    let sums = sums.lines().filter_map(|line| {
        let (sum, file) = line.trim().split_once(' ')?;
        let is_sum = sum.len() == 64 && sum.bytes().all(|byte| byte.is_ascii_hexdigit());
        let file = file.strip_prefix([' ', '*'])?;
        (is_sum && file == name).then(|| sum.to_ascii_lowercase())
    });
    { sums }.next()
}

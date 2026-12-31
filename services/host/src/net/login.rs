use std::sync::Mutex;

use concord_common::basic;
use concord_common::sync::lock;
use digest_auth::{AuthContext, HttpMethod, WwwAuthenticateHeader};
use hyper::header::{HeaderMap, WWW_AUTHENTICATE};
use hyper::Method;
use url::{Position, Url};

use super::{failed, Answer};

/// Basic until a server asks for a digest, which later requests begin with.
pub(crate) struct Login {
    user: String,
    password: String,
    digest: Mutex<Option<WwwAuthenticateHeader>>,
}

impl Login {
    pub fn new(user: String, password: String) -> Self {
        Login {
            user,
            password,
            digest: Mutex::default(),
        }
    }

    pub(super) fn header(&self, method: &Method, url: &Url) -> Answer<String> {
        let Some(digest) = &mut *lock(&self.digest) else {
            return Ok(basic::encode(format!("{}:{}", self.user, self.password)));
        };
        let path = &url[Position::BeforePath..Position::AfterQuery];
        let method = HttpMethod::from(method.as_str());
        let body = None::<&[u8]>;
        let context =
            AuthContext::new_with_method(&*self.user, &*self.password, path, body, method);
        let answer = digest.respond(&context);
        let answer = answer.map_err(|_| failed("request_error", "an unknown kind of login"))?;
        Ok(answer.to_string())
    }

    /// Whether the server that refused asks for a digest.
    pub(super) fn adopt(&self, headers: &HeaderMap) -> bool {
        let asked = headers.get_all(WWW_AUTHENTICATE).iter().find_map(|value| {
            let value = value.to_str().ok()?;
            let at = value.to_ascii_lowercase().find("digest")?;
            digest_auth::parse(&named(&value[at + "digest".len()..])).ok()
        });
        let is_asked = asked.is_some();
        if is_asked {
            *lock(&self.digest) = asked;
        }
        is_asked
    }
}

/// With `MD5` in the only case `digest_auth` knows, which not every server uses.
fn named(challenge: &str) -> String {
    let lower = challenge.to_ascii_lowercase();
    let mut spellings = ["algorithm=md5", "algorithm=\"md5"].into_iter();
    let end = spellings.find_map(|name| lower.find(name).map(|at| at + name.len()));
    match end {
        Some(end) => [&challenge[..end - 3], "MD5", &challenge[end..]].concat(),
        None => challenge.to_owned(),
    }
}

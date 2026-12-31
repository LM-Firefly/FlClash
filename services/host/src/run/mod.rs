pub(crate) mod applying;
pub(crate) mod collector;
mod events;
pub(crate) mod gathering;
pub(crate) mod listening;
pub(crate) mod replay;
pub(crate) mod status;
mod sync;

use std::collections::BTreeMap;
use std::future::{pending, Future};
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};

use concord_config::mitm::module::ListEdit;
use concord_proto::types::{ResourcePhase, ServiceFault, UsageBatch};
use concord_proto::{ApiError, ErrorData};
use futures_util::future::BoxFuture;
use serde_json::Value as Json;
use tokio::sync::oneshot;

use gathering::Gathering;
use replay::Record;
use status::{NoticeKind, Summary, Tailnet};
pub(crate) use sync::Write;

use crate::making::LeftOut;

pub(crate) type Syncing = Arc<Mutex<sync::Sync>>;

/// `may_have_tun` is only leave, `compose` may be dropped halfway, `adopt` must not call `edited`.
pub(crate) trait Inputs: Send + Sync + 'static {
    /// Fails where nothing can be said of the config. Has what [`Inputs::collect`] saves in it.
    fn compose(
        &self,
        may_have_tun: bool,
        sync: Syncing,
    ) -> impl Future<Output = Result<Composed, ApiError>> + Send;

    /// What a config is made of changed while no Core is there to be given it.
    fn changed(&self);

    /// The config made last is of another profile than the current one.
    fn discard(&self) -> impl Future<Output = ()> + Send;

    fn patch_params(&self, may_have_tun: bool) -> impl Future<Output = String> + Send;

    fn init_params(&self) -> String;

    /// Takes its place among the writes before it returns, as `adopt` does.
    fn pick(&self, profile: i64, group: &str, proxy: &str, saved: Saved);

    /// Leaves a pick that is no longer `picked`.
    fn undo_pick(
        &self,
        profile: i64,
        group: &str,
        picked: &str,
        before: &str,
    ) -> impl Future<Output = Result<(), ApiError>> + Send;

    /// Answers a port that is of no use, which is not saved. `sync` is asked in the turn that
    /// saves them, which is when the app's own changes are ordered.
    fn adopt(
        &self,
        changes: Vec<Write>,
        sync: Syncing,
    ) -> BoxFuture<'static, Result<Option<u16>, ApiError>>;

    /// Saves what was picked, from where the Core keeps it. A group the app is picking in `waits`
    /// for the Core to have that, or keeps it where none is there to.
    fn collect(&self, sync: Syncing, waits: bool) -> BoxFuture<'static, ()>;

    /// Once all that `adopt` was given is saved or left out.
    fn adopted(&self) -> BoxFuture<'static, ()>;

    /// What a notice says to the user.
    fn words(&self, kind: NoticeKind, detail: &Json) -> String;

    /// None where what the Core told before may be outdated.
    fn note_geo(&self, told: Option<(String, ResourcePhase, String)>);

    /// Of those the Core downloaded by itself, only the files tell the kind.
    fn record_rule_sets(&self) -> impl Future<Output = ()> + Send;

    /// Elsewhere the system starts and stops the run.
    fn starts_run(&self) -> bool;

    fn replay(&self) -> Option<String>;

    fn record(&self) -> Option<&Record>;

    /// Whether some network pauses the run.
    fn may_pause(&self) -> bool;

    fn may_listen(&self) -> bool;

    fn wants_tun(&self) -> bool;

    fn minds_tun(&self) -> bool {
        self.wants_tun()
    }

    fn closes_connections(&self) -> bool;

    fn records_usage(&self) -> bool;

    fn store_usage(&self, batch: UsageBatch) -> impl Future<Output = Result<(), ApiError>> + Send;

    /// Of the records, which are taken in the same turn as the usage.
    fn gathering(&self) -> &Gathering;
}

/// Is told what was picked before.
pub(crate) type Saved = Box<dyn FnOnce(Result<String, ApiError>) + Send>;

pub(crate) trait Rights: Send + Sync + 'static {
    /// Does not wait for the user, who may have to be asked first.
    fn may_have_tun(&self, wanted: bool) -> impl Future<Output = bool> + Send;

    fn tun_failed(&self, fault: &ServiceFault);
}

/// What the system is to have up while the Core listens.
pub(crate) trait Ground: Send + Sync + 'static {
    /// May be dropped halfway, and `lower` follows.
    /// Fails without a reason where the user is not to be told.
    /// Answers with what the system was given as its proxy, which the Core is
    /// to listen on.
    fn raise(&self) -> impl Future<Output = Result<Option<SocketAddr>, Option<ApiError>>> + Send;

    /// Fails where what is up is up still.
    fn lower(&self) -> impl Future<Output = Result<(), ApiError>> + Send;

    /// What is to be left while the run is paused, whether or not it was raised
    /// before. `raise` or `lower` follows, also where it is dropped halfway, and it
    /// fails as `raise` does.
    fn pause(&self) -> impl Future<Output = Result<(), Option<ApiError>>> + Send {
        async { self.lower().await.map_err(Some) }
    }

    /// None where the user is not to be told.
    fn ended(&self) -> impl Future<Output = Option<Loss>> + Send;
}

/// Why what the system had up is gone.
pub(crate) enum Loss {
    Refused(ApiError),
    Broke(ServiceFault),
}

/// For a Core that needs nothing of the system, or has it by itself.
impl Ground for () {
    async fn raise(&self) -> Result<Option<SocketAddr>, Option<ApiError>> {
        Ok(None)
    }

    async fn lower(&self) -> Result<(), ApiError> {
        Ok(())
    }

    async fn ended(&self) -> Option<Loss> {
        pending().await
    }
}

pub(crate) struct Composed {
    pub profile: Option<i64>,
    pub apply_params: String,
    pub picks: BTreeMap<String, String>,
    pub patch_when_unchanged: String,
    pub made: Result<Made, ApiError>,
    /// As `Setup::stamps`, taken before the Core is given the config.
    pub stamps: String,
    /// As `Final::general`.
    pub general: Json,
    pub summary: Option<Summary>,
    /// What the modules make of the hosts the system proxy leaves out.
    pub bypasses: Option<ListEdit>,
    pub tailnet: Arc<Tailnet>,
    /// As `Status::own`; none where it could not be read.
    pub own: Option<Arc<Json>>,
    pub left_out: LeftOut,
    /// Why the profile still has no file.
    pub download_failed: Option<ApiError>,
}

/// Two that are equal are one config to the Core.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Made {
    /// Of the file, whose rest is told beside it.
    pub sha256: String,
    pub beside: String,
}

pub(crate) type Reply = oneshot::Sender<Result<(), ApiError>>;

pub(crate) fn answer() -> (Reply, impl Future<Output = Result<(), ApiError>>) {
    let (reply, answered) = oneshot::channel();
    let broke_off = || ApiError::internal("what was to do this has ended");
    let answered = async move { answered.await.unwrap_or_else(|_| Err(broke_off())) };
    (reply, answered)
}

const SESSION_ENDED: &str = "session_ended";

pub(crate) fn session_ended() -> ApiError {
    ApiError::conflict(SESSION_ENDED, "the Core this was for is gone")
}

pub(crate) fn is_session_ended(error: &ApiError) -> bool {
    matches!(&error.data, ErrorData::Conflict { state: Some(state) } if state == SESSION_ENDED)
}

#[cfg(test)]
pub(crate) mod tests;

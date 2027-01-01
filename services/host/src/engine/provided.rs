//! The files of a config's providers, which the host downloads while no Core
//! runs the config.

use std::fs;
use std::future::Future;
use std::sync::Arc;

use concord_config::subscription::{info_file, SubscriptionInfo};
use concord_proto::types::ProviderNameParams;
use concord_proto::ApiError;
use futures_util::stream::{self, StreamExt};
use tokio::sync::oneshot;
use tokio::task::JoinSet;

use super::control::Engine;
use super::sources::Sources;
use crate::fetch::{download, Staged, AT_ONCE, USERINFO};
use crate::files::{rename, write_text};
use crate::making::{on_parse_stack, Listed, Remote};
use crate::run::session_ended;
use crate::run::status::Lister;
use crate::updates::no_core;
use crate::Error;

type Answer<T> = Result<T, ApiError>;

#[derive(Default)]
pub(crate) struct Provided {
    under_way: JoinSet<()>,
    /// Of the config whose missing files were asked for, which is done once.
    tried: String,
}

impl Provided {
    fn start(&mut self, download: impl Future<Output = ()> + Send + 'static) {
        while self.under_way.try_join_next().is_some() {}
        self.under_way.spawn(download);
    }
}

impl Engine {
    pub(super) async fn get_missing(&self, listed: &Listed) {
        let remotes = listed.remotes.iter();
        let missing = remotes.filter(|remote| remote.is_for_host() && !remote.path.exists());
        let missing: Vec<_> = missing.cloned().collect();
        let mut provided = self.sources.provided.lock().await;
        if missing.is_empty() || provided.tried == listed.sha256 || !self.is_lister() {
            return;
        }
        provided.tried.clone_from(&listed.sha256);
        let sources = self.sources.clone();
        let downloads = stream::iter(missing).for_each_concurrent(AT_ONCE, move |remote| {
            let sources = sources.clone();
            async move {
                if let Err(error) = sources.download(&remote).await {
                    (sources.log)(&format!("provider {}: {error}", remote.name));
                }
            }
        });
        provided.start(downloads);
    }

    pub(super) async fn update_provider(
        &self,
        listed: Listed,
        named: ProviderNameParams,
    ) -> Answer<()> {
        let Some(remote) = listed.remote(&named).cloned() else {
            let is_listed = listed.provider(&named).is_some();
            self.sources.changes.send_replace(());
            return is_listed
                .then_some(())
                .ok_or_else(|| ApiError::not_found("provider", named.name));
        };
        if !remote.is_for_host() {
            return Err(no_core());
        }
        let (reply, answered) = oneshot::channel();
        let mut provided = self.sources.provided.lock().await;
        if !self.is_lister() {
            return Err(session_ended());
        }
        let sources = self.sources.clone();
        provided.start(async move {
            let _ = reply.send(sources.download(&remote).await);
        });
        drop(provided);
        answered.await.unwrap_or_else(|_| Err(session_ended()))
    }

    fn is_lister(&self) -> bool {
        if *self.closing.borrow() {
            return false;
        }
        let core = self.sources.relay.caller();
        let status = self.core.run().shown().status();
        status.lister(core.map(|core| core.session())) == Lister::Host
    }
}

impl Sources {
    /// The Core downloads what is missing itself, into the same files.
    pub(super) async fn end_downloads(&self) {
        self.provided.lock().await.under_way.shutdown().await;
    }

    async fn download(self: &Arc<Self>, remote: &Remote) -> Answer<()> {
        let staged = Staged::new(&self.host.home)?;
        let (source, file) = (&remote.source, &*staged.path);
        let headers = source.header.iter();
        let headers = headers.flat_map(|(name, values)| values.iter().map(move |v| (name, v)));
        let headers = headers.map(|(k, v)| (k.clone(), v.clone())).collect();
        let told = download::get(&self.net, &source.url, headers, file, remote.limit).await?;
        let (got, of) = (file.to_owned(), remote.clone());
        let checked = on_parse_stack(move || {
            let content = fs::read(&got).map_err(Error::io(&got))?;
            of.check(&content)
        });
        checked.await??;
        rename(file, &remote.path).map_err(|error| Error::io(&remote.path)(error))?;
        let usage = told.get(USERINFO);
        let usage = usage.and_then(|usage| usage.to_str().ok());
        let reads = |usage: &&str| SubscriptionInfo::read(usage.as_bytes()).is_some();
        if let Some(usage) = usage.filter(reads) {
            write_text(&info_file(&remote.path), usage)?;
        }
        self.changes.send_replace(());
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use std::future::{pending, ready};

    use tokio::task::yield_now;

    use super::Provided;

    #[tokio::test]
    async fn a_download_that_is_over_is_let_go_of_and_one_under_way_is_not() {
        let mut provided = Provided::default();
        provided.start(pending());
        for _ in 0..4 {
            provided.start(ready(()));
            yield_now().await;
        }
        assert_eq!(provided.under_way.len(), 2);
    }
}

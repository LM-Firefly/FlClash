use std::collections::BTreeMap;

use concord_message::Encoded;
use futures_util::stream::{self, BoxStream, StreamExt};
use tokio::sync::watch;

/// Each topic whole, under the revision that last changed it.
#[derive(Default)]
pub(crate) struct Topics(watch::Sender<Published>);

#[derive(Default)]
struct Published {
    rev: u64,
    topics: BTreeMap<&'static str, (u64, String)>,
}

impl Topics {
    /// Answers the revision `changes` are visible from.
    pub fn publish(&self, changes: BTreeMap<&'static str, String>) -> u64 {
        self.0.send_if_modified(|published| {
            let rev = published.rev + 1;
            for (topic, value) in changes {
                let held = published.topics.get(topic);
                if held.is_none_or(|(_, held)| *held != value) {
                    published.topics.insert(topic, (rev, value));
                    published.rev = rev;
                }
            }
            published.rev == rev
        });
        self.rev()
    }

    pub fn rev(&self) -> u64 {
        self.0.borrow().rev
    }

    /// Completes once one of `names` has changed after `seen`.
    pub async fn changed(&self, names: &[&str], seen: u64) {
        let mut published = self.0.subscribe();
        let later = |published: &Published| {
            let mut revs = names.iter().filter_map(|name| published.topics.get(name));
            revs.any(|(rev, _)| *rev > seen)
        };
        let _ = published.wait_for(later).await;
    }

    /// Reads only when polled, so a slow client skips to the latest.
    pub fn watch(&self) -> (Vec<u8>, BoxStream<'static, Encoded>) {
        let mut published = self.0.subscribe();
        let (seen, snapshot) = published.borrow_and_update().since(0);
        let changes = stream::unfold((published, seen), |(mut published, seen)| async move {
            let changed = published.wait_for(|published| published.rev > seen);
            let (seen, data) = changed.await.ok()?.since(seen);
            Some((Encoded::Event { data, dropped: 0 }, (published, seen)))
        });
        (snapshot, changes.boxed())
    }
}

impl Published {
    fn since(&self, seen: u64) -> (u64, Vec<u8>) {
        let topics = self.topics.iter().filter(|(_, (rev, _))| *rev > seen);
        let topics: Vec<_> = topics
            .map(|(topic, (_, value))| format!("\"{topic}\":{value}"))
            .collect();
        let rev = self.rev;
        let body = format!("{{\"rev\":{rev},\"topics\":{{{}}}}}", topics.join(","));
        (rev, body.into_bytes())
    }
}

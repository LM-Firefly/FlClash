//! The updates asked for by name. All are begun at once, so that a save of the user's ends the one
//! it replaces, also while that waits for its turn.

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Duration;
#[cfg(any(test, extension))]
use std::{collections::BTreeSet, sync::Mutex};

#[cfg(any(test, extension))]
use concord_common::sync::lock;
use futures_util::future::FutureExt;
use futures_util::stream::{self, StreamExt};
use tokio::sync::oneshot;
use tokio::time::timeout;

use super::plain::of_download;
use super::rules::update_core_set;
use super::{internal, Answer, Asker};
use crate::engine::control::Engine;
use crate::engine::fetching::conflicts;
use crate::fetch::AT_ONCE;
#[cfg(any(test, extension))]
use crate::run::status::now;
#[cfg(any(test, extension))]
use crate::updates::downloads::next;
use crate::updates::downloads::Mark;
use crate::updates::Item;
use crate::worker::closed;

/// Counted from when all were accepted, and well within what the extension waits.
const STARTED_AFTER: Duration = Duration::from_secs(20);

#[derive(Clone, PartialEq, Eq, PartialOrd, Ord)]
pub(super) enum Updated {
    Item(Item),
    /// A rule set of the Core's own, for as long as the profile is the current one.
    Provider {
        profile: i64,
        name: String,
    },
}

pub(super) enum Ended {
    Well,
    Failed(String),
    /// What the user did meanwhile won.
    Superseded,
    /// It was being updated, which is left to who began that.
    Already,
}

pub(super) enum Reply {
    Finished(Vec<(Updated, Ended)>),
    Started(Vec<Updated>),
}

#[cfg(any(test, extension))]
#[derive(Clone)]
pub(super) struct Outcome {
    pub error: Option<String>,
    pub ended_at: i64,
}

/// How the updates assistants asked for ended last.
#[cfg(any(test, extension))]
#[derive(Default)]
pub(crate) struct Results(Mutex<BTreeMap<Updated, Kept>>);

#[cfg(any(test, extension))]
#[derive(Default)]
struct Kept {
    /// The number of the one that goes on, which alone says how it ended.
    under_way: Option<u64>,
    last: Option<Outcome>,
}

#[cfg(any(test, extension))]
impl Results {
    pub(super) fn of(&self, one: &Updated) -> Option<Outcome> {
        let all = lock(&self.0);
        let kept = all.get(one).filter(|kept| kept.under_way.is_none())?;
        kept.last.clone()
    }

    pub(super) fn keep(&self, of: impl Fn(&Updated) -> bool, left: &BTreeSet<Updated>) {
        lock(&self.0)
            .retain(|one, kept| kept.under_way.is_some() || !of(one) || left.contains(one));
    }

    fn begin(&self, one: &Updated, mark: Option<&Mark<'_>>) -> Option<u64> {
        let mut all = lock(&self.0);
        let number = match one {
            Updated::Item(_) => mark?.download.1,
            Updated::Provider { .. } => {
                let is_free = all.get(one).is_none_or(|kept| kept.under_way.is_none());
                is_free.then(next)?
            }
        };
        all.entry(one.clone()).or_default().under_way = Some(number);
        Some(number)
    }

    fn end(&self, one: &Updated, number: u64, ended: &Ended) {
        let mut all = lock(&self.0);
        let own = all.get_mut(one);
        let Some(kept) = own.filter(|kept| kept.under_way == Some(number)) else {
            return;
        };
        kept.under_way = None;
        let error = match ended {
            Ended::Well => None,
            Ended::Failed(why) => Some(why.clone()),
            Ended::Already => return,
            Ended::Superseded => {
                all.remove(one);
                return;
            }
        };
        let ended_at = now() as i64;
        kept.last = Some(Outcome { error, ended_at });
    }
}

/// Until its new file is in place.
async fn update_file(engine: &Arc<Engine>, one: &Updated, mark: Option<Mark<'_>>) -> Ended {
    if let Updated::Provider { profile, name } = one {
        return update_core_set(engine, *profile, name).await;
    }
    let Some(mark) = mark else {
        return Ended::Already;
    };
    let download = mark.download;
    let state = &engine.sources.state;
    match state
        .run(move |state| Ok(state.downloads.has(download)))
        .await
    {
        Ok(true) => {}
        Ok(false) => return Ended::Superseded,
        Err(error) => return Ended::Failed(error.message),
    }
    match engine.updates.update_file(mark).await {
        Err(error) if conflicts(&error, "superseded") => Ended::Superseded,
        Err(error) if conflicts(&error, "updating") => Ended::Already,
        Err(error) => Ended::Failed(of_download(error)),
        Ok(()) => Ended::Well,
    }
}

async fn follow_file(engine: &Arc<Engine>, item: Item) {
    match engine.updates.after_file(item).await {
        Ok(after) => engine.follow(after),
        Err(error) => engine.log(&format!("after the update of {}: {error}", item.key())),
    }
}

async fn batch(
    engine: Arc<Engine>,
    each: Vec<Updated>,
    accepted: oneshot::Sender<Vec<Updated>>,
) -> Answer<Vec<(Updated, Ended)>> {
    let items = each.iter().filter_map(|one| match one {
        Updated::Item(item) => Some(*item),
        Updated::Provider { .. } => None,
    });
    let items = items.collect();
    let marks = Mark::start_all(&engine.sources.state, move |_| Ok(items)).await?;
    let marks = marks
        .into_iter()
        .map(|mark| (Updated::Item(mark.download.0), mark));
    let mut marks: BTreeMap<_, _> = marks.collect();
    #[cfg(any(test, extension))]
    let numbers: BTreeMap<_, _> = each
        .iter()
        .filter_map(|one| Some((one.clone(), engine.results.begin(one, marks.get(one))?)))
        .collect();
    #[cfg(any(test, extension))]
    let is_begun = |one: &&Updated| numbers.contains_key(one);
    #[cfg(not(any(test, extension)))]
    let is_begun = |one: &&Updated| match one {
        Updated::Item(_) => marks.contains_key(one),
        Updated::Provider { .. } => true,
    };
    let begun = each.iter().filter(is_begun).cloned().collect();
    let _ = accepted.send(begun);
    let updates = each.into_iter().map(|one| {
        let (mark, engine) = (marks.remove(&one), &engine);
        #[cfg(any(test, extension))]
        let number = numbers.get(&one).copied();
        let updated = async move {
            #[cfg(any(test, extension))]
            let Some(number) = number
            else {
                return (one, Ended::Already);
            };
            let ended = update_file(engine, &one, mark).await;
            #[cfg(any(test, extension))]
            engine.results.end(&one, number, &ended);
            if let (Updated::Item(item), Ended::Well) = (&one, &ended) {
                follow_file(engine, *item).await;
            }
            (one, ended)
        };
        updated.boxed()
    });
    let updates: Vec<_> = updates.collect();
    Ok(stream::iter(updates).buffered(AT_ONCE).collect().await)
}

/// Whether the answer goes by way of the extension, which waits only so long.
fn is_awaited_briefly(asker: Asker) -> bool {
    #[cfg(any(test, extension))]
    return matches!(asker, Asker::Assistant { until: Some(_) });
    #[cfg(not(any(test, extension)))]
    {
        let _ = asker;
        false
    }
}

pub(super) async fn within(
    engine: &Arc<Engine>,
    asker: Asker,
    each: Vec<Updated>,
) -> Answer<Reply> {
    let (accepted, accepting) = oneshot::channel();
    let mut done = engine.spawn(batch(engine.clone(), each, accepted));
    let done = match accepting.await {
        Ok(begun) if is_awaited_briefly(asker) => match timeout(STARTED_AFTER, &mut done).await {
            Ok(done) => done,
            Err(_) => return Ok(Reply::Started(begun)),
        },
        _ => done.await,
    };
    let done = done.map_err(internal)?.ok_or_else(closed)?;
    done.map(Reply::Finished)
}

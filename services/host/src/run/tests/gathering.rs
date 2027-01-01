use std::sync::Arc;

use tokio::time::{timeout, Duration, Instant};

use crate::run::gathering::{Gathering, Turns, UNSEEN_MS};

/// The whole seconds until it asks, or none when the Core would send by itself first.
async fn turn(turns: &mut Turns) -> Option<u64> {
    let since = Instant::now();
    let unasked = Duration::from_millis(UNSEEN_MS.into());
    timeout(unasked, turns.next()).await.ok()?;
    turns.took();
    Some(since.elapsed().as_secs())
}

#[tokio::test(start_paused = true)]
async fn the_core_is_asked_each_second_only_while_someone_looks() {
    let gathering = Arc::<Gathering>::default();
    let mut turns = gathering.follow();
    assert_eq!(turn(&mut turns).await, None);
    let viewing = gathering.view();
    assert_eq!(turn(&mut turns).await, Some(0));
    assert_eq!(turn(&mut turns).await, Some(1));
    drop(viewing);
    assert_eq!(turn(&mut turns).await, None);
    gathering.ask();
    assert_eq!(turn(&mut turns).await, Some(0));
    assert_eq!(turn(&mut turns).await, None);
}

#[tokio::test(start_paused = true)]
async fn only_what_no_one_looks_at_is_waited_for() {
    let gathering = Arc::<Gathering>::default();
    let waited = async || {
        let since = Instant::now();
        gathering.ask_and_wait().await;
        since.elapsed()
    };
    assert_eq!(waited().await, Duration::ZERO, "no Core is read");
    let mut turns = gathering.follow();
    assert!((100..110).contains(&waited().await.as_millis()));
    assert_eq!(turn(&mut turns).await, Some(0));
    let _viewing = gathering.view();
    assert_eq!(waited().await, Duration::ZERO);
}

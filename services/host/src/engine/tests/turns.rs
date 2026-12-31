use std::future::Future;
use std::pin::pin;
use std::sync::mpsc::{channel, Sender};
use std::sync::Arc;

use futures_util::poll;
use tokio::sync::oneshot;
use tokio::task::yield_now;

use crate::engine::control::Engine;
use crate::error::Result;
use crate::state::State;

struct Held(#[expect(dead_code, reason = "dropped to let go")] Sender<()>);

fn hold(engine: &Engine) -> impl Future<Output = Held> {
    let (release, released) = channel();
    let (begun, begins) = oneshot::channel();
    drop(engine.sources.state.run(move |_| {
        let _ = begun.send(());
        let _ = released.recv();
        Ok(())
    }));
    async {
        begins.await.unwrap();
        Held(release)
    }
}

/// Has `meanwhile` done right after the `turns`th turn that `asked` takes of the state. Between
/// those turns `asked` may wait for nothing else.
pub(crate) async fn amid<T>(
    engine: &Arc<Engine>,
    turns: usize,
    asked: impl Future<Output = T>,
    meanwhile: impl FnOnce(&mut State) -> Result<()> + Send + 'static,
) -> T {
    let mut asked = pin!(asked);
    let mut held = hold(engine).await;
    for turn in 1..=turns {
        for _ in 0..100 {
            assert!(poll!(&mut asked).is_pending());
            yield_now().await;
        }
        if turn < turns {
            let next = hold(engine);
            drop(held);
            held = next.await;
        }
    }
    drop(engine.sources.state.run(|state| Ok(meanwhile(state)?)));
    drop(held);
    asked.await
}

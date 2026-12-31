use block2::RcBlock;
use objc2_core_foundation::{kCFRunLoopCommonModes, CFRunLoop};
use std::cell::Cell;
use tokio::sync::oneshot;

/// Not to be blocked on: the main thread may be waiting for the one that asks.
pub async fn on_main<T: Send + 'static>(
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<T, String> {
    let (done, answered) = oneshot::channel();
    let work = Cell::new(Some(move || {
        let _ = done.send(work());
    }));
    {
        let main = CFRunLoop::main().ok_or("there is no main run loop")?;
        let block = RcBlock::new(move || {
            if let Some(work) = work.take() {
                work();
            }
        });
        unsafe { main.perform_block(kCFRunLoopCommonModes.map(|mode| &**mode), Some(&block)) };
        main.wake_up();
    }
    let gone = |_| "the main thread did not run it".to_owned();
    answered.await.map_err(gone)
}

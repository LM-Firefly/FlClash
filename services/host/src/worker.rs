use std::future::Future;
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::Mutex;
use std::thread::{self, JoinHandle};
use std::time::Instant;
use std::{io, mem};

use concord_common::sync::lock;
use concord_proto::ApiError;
use rusqlite::Connection;
use tokio::sync::oneshot;
use tokio::task::JoinSet;

type Job<T> = Box<dyn FnOnce(&mut Result<T, ApiError>) + Send>;

/// What a thread can own. It may ask to be woken when no job is due.
pub(crate) trait Owned: 'static {
    fn due(&self) -> Option<Instant> {
        None
    }

    fn wake(&mut self) {}
}

impl Owned for Connection {}

/// A thread that owns a `T` and does its jobs in order, awaited or not.
pub(crate) struct Worker<T> {
    jobs: mpsc::Sender<Job<T>>,
    thread: JoinHandle<()>,
}

impl<T: Owned> Worker<T> {
    pub fn start(
        name: &str,
        open: impl FnOnce() -> Result<T, ApiError> + Send + 'static,
    ) -> io::Result<Self> {
        let (jobs, queue) = mpsc::channel::<Job<T>>();
        let thread = thread::Builder::new().name(name.into()).spawn(move || {
            let mut owned = open();
            loop {
                let now = Instant::now();
                let due = owned.as_ref().ok().and_then(Owned::due);
                let job = match due.map(|due| due.saturating_duration_since(now)) {
                    None => queue.recv().map_err(|_| RecvTimeoutError::Disconnected),
                    Some(left) if left.is_zero() => Err(RecvTimeoutError::Timeout),
                    Some(left) => queue.recv_timeout(left),
                };
                match (job, &mut owned) {
                    (Ok(job), owned) => job(owned),
                    (Err(RecvTimeoutError::Timeout), Ok(owned)) => owned.wake(),
                    (Err(_), _) => return,
                }
            }
        })?;
        Ok(Worker { jobs, thread })
    }

    /// Whether a job panicked, after which none is done any more.
    pub fn is_broken(&self) -> bool {
        self.thread.is_finished()
    }

    /// Queues `job` at once, not when the answer is first polled.
    pub fn run<R: Send + 'static>(
        &self,
        job: impl FnOnce(&mut T) -> Result<R, ApiError> + Send + 'static,
    ) -> impl Future<Output = Result<R, ApiError>> + Send + 'static {
        self.queue(|owned| job(owned.as_mut().map_err(|error| error.clone())?))
    }

    /// Drops the `T` after the jobs already given and then does `job`, even
    /// when it never opened. Later ones are refused.
    pub fn close<R: Send + 'static>(
        &self,
        job: impl FnOnce() -> Result<R, ApiError> + Send + 'static,
    ) -> impl Future<Output = Result<R, ApiError>> + Send + 'static {
        self.queue(|owned| {
            *owned = Err(closed());
            job()
        })
    }

    /// The job also gets a `T` that never opened.
    pub fn queue<R: Send + 'static>(
        &self,
        job: impl FnOnce(&mut Result<T, ApiError>) -> Result<R, ApiError> + Send + 'static,
    ) -> impl Future<Output = Result<R, ApiError>> + Send + 'static {
        let (answer, answered) = oneshot::channel();
        let queued = self.jobs.send(Box::new(move |owned| {
            let _ = answer.send(job(owned));
        }));
        async move {
            let broken = || ApiError::internal("a panic ended the thread that does this");
            queued.map_err(|_| broken())?;
            answered.await.unwrap_or_else(|_| Err(broken()))
        }
    }
}

pub(crate) struct Work(Mutex<JoinSet<()>>);

impl Work {
    pub fn start(work: impl Future<Output = ()> + Send + 'static) -> Self {
        let mut tasks = JoinSet::new();
        tasks.spawn(work);
        Work(Mutex::new(tasks))
    }

    /// Breaks it off at once, and is done when it can do no more.
    pub fn end(&self) -> impl Future<Output = ()> + Send + 'static {
        let mut tasks = mem::take(&mut *lock(&self.0));
        tasks.abort_all();
        async move { tasks.shutdown().await }
    }
}

pub(crate) fn closed() -> ApiError {
    ApiError::unavailable("state", "the state is closed")
}

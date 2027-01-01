//! Moves the Core's usage into `<shared>/tunnel/usage`, one file a batch, for the app
//! to store and delete. A batch is acknowledged only once its file is in place.

use std::fs;
use std::future::Future;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use serde::Deserialize;
use serde_json::json;
use tokio::sync::{mpsc, oneshot};

use crate::error::{Result, RunError};
use crate::session::Session;
use crate::store::write_atomic;

/// The Core answers a batch again until it is acknowledged, so the last one may
/// hide a newer.
const LAST_TAKES: usize = 2;
const KEPT_FILES: usize = 2000;

#[derive(Deserialize)]
struct Batch {
    #[serde(default)]
    id: u64,
}

enum Step {
    Record(bool),
    Take,
    Finish,
}

pub(crate) struct Usage {
    steps: mpsc::UnboundedSender<(Step, oneshot::Sender<Result<()>>)>,
}

struct Spool {
    session: Rc<Session>,
    directory: PathBuf,
    recording: bool,
}

impl Usage {
    pub fn new(shared: &Path, session: Rc<Session>) -> Self {
        let directory = shared.join("tunnel/usage");
        let recording = false;
        let mut spool = Spool {
            session,
            directory,
            recording,
        };
        let (steps, mut asked) = mpsc::unbounded_channel::<(Step, oneshot::Sender<_>)>();
        tokio::task::spawn_local(async move {
            while let Some((step, done)) = asked.recv().await {
                let _ = done.send(spool.run(step).await);
            }
        });
        Self { steps }
    }

    /// The first take is what makes the Core record.
    pub fn record(&self, on: bool) -> impl Future<Output = Result<()>> {
        self.ask(Step::Record(on))
    }

    pub fn take(&self) -> impl Future<Output = Result<()>> {
        self.ask(Step::Take)
    }

    pub fn finish(&self) -> impl Future<Output = Result<()>> {
        self.ask(Step::Finish)
    }

    /// Steps run one at a time, in the order of these calls.
    fn ask(&self, step: Step) -> impl Future<Output = Result<()>> {
        let (done, answer) = oneshot::channel();
        let _ = self.steps.send((step, done));
        async { answer.await.map_err(RunError::internal)? }
    }
}

impl Spool {
    async fn run(&mut self, step: Step) -> Result<()> {
        match step {
            Step::Record(on) if on == self.recording => Ok(()),
            Step::Record(true) => {
                self.recording = true;
                self.keep().await
            }
            Step::Record(false) => {
                self.keep_last().await?;
                self.session.call("usage.stop", None::<&()>).await?;
                self.recording = false;
                Ok(())
            }
            Step::Take if self.recording => self.keep().await,
            Step::Finish if self.recording => self.keep_last().await,
            Step::Take | Step::Finish => Ok(()),
        }
    }

    async fn keep_last(&self) -> Result<()> {
        for _ in 0..LAST_TAKES {
            self.keep().await?;
        }
        Ok(())
    }

    async fn keep(&self) -> Result<()> {
        let batch = self.session.call("usage.take", None::<&()>).await?;
        let Batch { id } = serde_json::from_str(batch.get())?;
        if id == 0 || self.kept()? >= KEPT_FILES {
            return Ok(());
        }
        let path = self.directory.join(format!("{id}.json"));
        write_atomic(&path, batch.get().as_bytes())?;
        let taken = json!({ "id": id });
        self.session.call("usage.ack", Some(&taken)).await?;
        Ok(())
    }

    fn kept(&self) -> Result<usize> {
        let is_batch = |name: &str| {
            let id = name.strip_suffix(".json");
            id.is_some_and(|id| !id.is_empty() && id.bytes().all(|byte| byte.is_ascii_digit()))
        };
        let entries = match fs::read_dir(&self.directory) {
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(0),
            entries => entries?,
        };
        let mut kept = 0;
        for entry in entries {
            kept += usize::from(entry?.file_name().to_str().is_some_and(is_batch));
        }
        Ok(kept)
    }
}

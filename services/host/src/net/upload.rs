use std::fs::File;
use std::io::{self, Read};
use std::path::Path;
use std::pin::Pin;
use std::task::{Context, Poll};

use hyper::body::{Body, Bytes, Frame, SizeHint};
use tokio::sync::watch;

use super::{Answer, Moved};
use crate::Error;

const PIECE: u64 = 64 * 1024;

/// What a request sends: a file, piece by piece as the server takes it, or nothing.
pub(super) struct Upload {
    file: Option<File>,
    left: u64,
    moved: watch::Sender<Moved>,
}

impl Upload {
    pub fn open(path: Option<&Path>, moved: &watch::Sender<Moved>) -> Answer<Self> {
        let mut upload = Upload {
            file: None,
            left: 0,
            moved: moved.clone(),
        };
        if let Some(path) = path {
            let file = File::open(path).map_err(Error::io(path))?;
            upload.left = file.metadata().map_err(Error::io(path))?.len();
            upload.file = Some(file);
        }
        let total = path.is_some().then_some(upload.left);
        moved.send_replace(Moved { done: 0, total });
        Ok(upload)
    }

    fn piece(&mut self, file: &mut File) -> io::Result<Bytes> {
        let mut piece = vec![0; self.left.min(PIECE) as usize];
        file.read_exact(&mut piece)?;
        self.left -= piece.len() as u64;
        self.moved
            .send_modify(|moved| moved.done += piece.len() as u64);
        Ok(piece.into())
    }
}

impl Body for Upload {
    type Data = Bytes;
    type Error = io::Error;

    fn poll_frame(
        mut self: Pin<&mut Self>,
        _: &mut Context<'_>,
    ) -> Poll<Option<io::Result<Frame<Bytes>>>> {
        if self.is_end_stream() {
            return Poll::Ready(None);
        }
        let mut file = self.file.take().expect("nothing is left without a file");
        let piece = self.piece(&mut file);
        self.file = Some(file);
        Poll::Ready(Some(piece.map(Frame::data)))
    }

    fn is_end_stream(&self) -> bool {
        self.left == 0
    }

    fn size_hint(&self) -> SizeHint {
        SizeHint::with_exact(self.left)
    }
}

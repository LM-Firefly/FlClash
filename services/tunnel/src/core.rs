//! The Core in this process, as the C functions of `concord/crates/ffi` give it.

use std::os::fd::OwnedFd;
use std::path::Path;

use tokio::sync::mpsc::UnboundedSender;

use crate::error::Result;

pub(crate) trait Core {
    fn start(&self) -> Result<()>;
    /// A session whose messages arrive on `frames`, which the Core lets go of
    /// when the session ends. 0 when there is none.
    fn open(&self, frames: UnboundedSender<Vec<u8>>) -> u64;
    fn send(&self, session: u64, frame: &[u8]) -> bool;
    /// The descriptor is the Core's from here on; 0 when it did not take it.
    fn adopt(&self, descriptor: OwnedFd) -> u64;
    /// 0 once it serves the app at `path` to whoever shows `token`.
    fn listen(&self, path: &Path, token: &str) -> i32;
    /// False where only a session can pass it on.
    fn pressure(&self, level: i32) -> bool;
}

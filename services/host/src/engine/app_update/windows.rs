use std::path::PathBuf;
use std::sync::Arc;

use futures_util::future::{ready, BoxFuture, FutureExt};

use super::{Replaces, Update};
use crate::desktop::Platform;

pub(crate) struct Setup<P> {
    pub platform: Arc<P>,
    pub app: PathBuf,
}

impl<P: Platform> Replaces for Setup<P> {
    fn can_replace(&self) -> bool {
        let uninstaller = self.app.with_file_name("unins000.exe");
        uninstaller.is_file()
    }

    fn unpack(&self, file: PathBuf) -> BoxFuture<'static, Result<PathBuf, String>> {
        ready(Ok(file)).boxed()
    }

    /// `inno_setup.iss` waits for `updatefrom` to end, then starts the app again.
    fn install(&self, update: Update) -> BoxFuture<'static, Result<(), String>> {
        let platform = self.platform.clone();
        let pid = update.pid;
        let arguments = format!("/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom={pid}");
        let started = async move {
            let started = platform.start_elevated(update.file, arguments).await;
            let refused = || "the installer did not start, or the user refused it".to_owned();
            started.then_some(()).ok_or_else(refused)
        };
        started.boxed()
    }
}

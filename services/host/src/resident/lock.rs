use std::fs::File;
use std::io;
use std::path::Path;

/// As the released apps take it. Closing any handle of the file gives it up.
pub(super) struct Lock {
    _file: File,
}

impl Lock {
    pub fn take(path: &Path) -> io::Result<Option<Self>> {
        let mut options = File::options();
        let file = options
            .create(true)
            .truncate(false)
            .write(true)
            .open(path)?;
        Ok(is_taken(&file)?.then_some(Lock { _file: file }))
    }
}

#[cfg(unix)]
fn is_taken(file: &File) -> io::Result<bool> {
    use std::os::fd::AsRawFd;

    // SAFETY: all zero is the whole file, and the descriptor is open.
    let is_taken = unsafe {
        let mut whole: libc::flock = std::mem::zeroed();
        whole.l_type = libc::F_WRLCK as _;
        libc::fcntl(file.as_raw_fd(), libc::F_SETLK, &whole) != -1
    };
    if is_taken {
        return Ok(true);
    }
    let error = io::Error::last_os_error();
    match error.raw_os_error() {
        Some(libc::EACCES | libc::EAGAIN) => Ok(false),
        _ => Err(error),
    }
}

#[cfg(windows)]
fn is_taken(file: &File) -> io::Result<bool> {
    match file.try_lock() {
        Ok(()) => Ok(true),
        Err(std::fs::TryLockError::WouldBlock) => Ok(false),
        Err(std::fs::TryLockError::Error(error)) => Err(error),
    }
}

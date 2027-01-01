use std::fmt;
use std::io;
use std::path::{Path, PathBuf};

use concord_proto::ApiError;
use rusqlite::ffi;

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug)]
pub enum Error {
    Sqlite(rusqlite::Error),
    Io {
        path: PathBuf,
        source: io::Error,
    },
    /// A row this build cannot read in a table where leaving it out would
    /// change what the rest means.
    Unreadable {
        table: &'static str,
        column: &'static str,
    },
    InvalidBackup,
    NewerBackup,
    /// What a client asked for cannot be done as it is.
    Refused(ApiError),
    /// The change failed for `cause`, and these files are not what they were.
    /// The second path holds what the first did, if there was anything.
    NotPutBack {
        cause: Box<Error>,
        files: Vec<(PathBuf, Option<PathBuf>)>,
    },
}

impl Error {
    pub(crate) fn io(path: &Path) -> impl FnOnce(io::Error) -> Error + '_ {
        move |source| Error::Io {
            path: path.to_path_buf(),
            source,
        }
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Sqlite(error) => write!(f, "database: {error}"),
            Error::Io { path, source } => write!(f, "{}: {source}", path.display()),
            Error::Unreadable { table, column } => {
                write!(f, "unreadable {column} in {table}")
            }
            Error::InvalidBackup => f.write_str("not a backup"),
            Error::NewerBackup => f.write_str("the backup is from a newer version"),
            Error::Refused(error) => error.fmt(f),
            Error::NotPutBack { cause, files } => {
                write!(f, "{cause}\nNot put back:")?;
                files.iter().try_for_each(|(file, original)| {
                    write!(f, "\n{}", file.display())?;
                    match original {
                        Some(original) => write!(f, " ← {}", original.display()),
                        None => Ok(()),
                    }
                })
            }
        }
    }
}

impl std::error::Error for Error {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Error::Sqlite(error) => Some(error),
            Error::Io { source, .. } => Some(source),
            Error::NotPutBack { cause, .. } => Some(cause),
            Error::Refused(error) => Some(error),
            Error::Unreadable { .. } | Error::InvalidBackup | Error::NewerBackup => None,
        }
    }
}

impl From<rusqlite::Error> for Error {
    fn from(error: rusqlite::Error) -> Self {
        Error::Sqlite(error)
    }
}

impl From<ApiError> for Error {
    fn from(error: ApiError) -> Self {
        Error::Refused(error)
    }
}

impl From<Error> for ApiError {
    fn from(error: Error) -> Self {
        let reason = match error {
            Error::Refused(error) => return error,
            Error::InvalidBackup => "invalid_backup",
            Error::NewerBackup => "newer_backup",
            Error::Unreadable { .. } => "unreadable_row",
            Error::NotPutBack { .. } => "not_put_back",
            Error::Sqlite(ref source) if constrained(source) => {
                return ApiError::conflict("constraint", error.to_string());
            }
            Error::Sqlite(_) | Error::Io { .. } => {
                let target = if refuses(&error) { "disk" } else { "storage" };
                return ApiError::unavailable(target, error.to_string());
            }
        };
        ApiError::rejected_because(reason, error.to_string())
    }
}

/// Of the codes SQLite has for a disk that fails, those of writing to it.
const UNWRITTEN: [i32; 5] = [
    ffi::SQLITE_IOERR_WRITE,
    ffi::SQLITE_IOERR_FSYNC,
    ffi::SQLITE_IOERR_DIR_FSYNC,
    ffi::SQLITE_IOERR_TRUNCATE,
    ffi::SQLITE_IOERR_SHMSIZE,
];

/// The disk takes nothing, whatever the data on it is like.
fn refuses(error: &Error) -> bool {
    use rusqlite::ErrorCode::{CannotOpen, DiskFull, PermissionDenied, ReadOnly};
    match error {
        Error::Sqlite(error) => {
            let code = error.sqlite_error().map(|error| error.extended_code);
            matches!(
                error.sqlite_error_code(),
                Some(CannotOpen | DiskFull | PermissionDenied | ReadOnly)
            ) || code.is_some_and(|code| UNWRITTEN.contains(&code.get()))
        }
        Error::Io { source, .. } => matches!(
            source.kind(),
            io::ErrorKind::PermissionDenied
                | io::ErrorKind::QuotaExceeded
                | io::ErrorKind::ReadOnlyFilesystem
                | io::ErrorKind::StorageFull
        ),
        _ => false,
    }
}

/// Such as an id that is taken, or a row of a profile that is gone.
fn constrained(error: &rusqlite::Error) -> bool {
    error.sqlite_error_code() == Some(rusqlite::ErrorCode::ConstraintViolation)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::golden;

    #[test]
    fn a_disk_that_takes_nothing_is_told_from_damaged_data() {
        let sqlite = |code| {
            let failure = rusqlite::Error::SqliteFailure(ffi::Error::new(code), None);
            Error::Sqlite(failure)
        };
        let file = |kind: io::ErrorKind| Error::io(Path::new("file"))(kind.into());
        let told = golden("wire/unavailable");
        for (error, target) in [
            (sqlite(ffi::SQLITE_FULL), "disk"),
            (sqlite(ffi::SQLITE_READONLY), "disk"),
            (sqlite(ffi::SQLITE_IOERR_WRITE), "disk"),
            (sqlite(ffi::SQLITE_IOERR_SHMSIZE), "disk"),
            (sqlite(ffi::SQLITE_IOERR_READ), "storage"),
            (sqlite(ffi::SQLITE_CORRUPT), "storage"),
            (sqlite(ffi::SQLITE_NOTADB), "storage"),
            (file(io::ErrorKind::StorageFull), "disk"),
            (file(io::ErrorKind::PermissionDenied), "disk"),
            (file(io::ErrorKind::NotFound), "storage"),
        ] {
            let data = serde_json::to_value(ApiError::from(error).data).unwrap();
            assert_eq!(data, told[target], "{target}");
        }
    }
}

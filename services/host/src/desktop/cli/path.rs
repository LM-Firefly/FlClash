//! The directories in a `Path` of Windows, whose others are kept as they are written.

pub(super) fn lists(path: &str, directory: &str) -> bool {
    path.split(';').any(|entry| is_same(entry, directory))
}

pub(super) fn with(path: &str, directory: &str) -> String {
    match path {
        "" => directory.into(),
        _ => format!("{path};{directory}"),
    }
}

pub(super) fn without(path: &str, directory: &str) -> String {
    let kept = path.split(';').filter(|entry| !is_same(entry, directory));
    kept.collect::<Vec<_>>().join(";")
}

fn is_same(entry: &str, directory: &str) -> bool {
    let plain = |path: &str| {
        let path = path.trim().trim_matches('"');
        path.trim_end_matches('\\').to_lowercase()
    };
    plain(entry) == plain(directory)
}

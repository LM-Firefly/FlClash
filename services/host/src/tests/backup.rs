use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};

use zip::write::SimpleFileOptions;
use zip::ZipWriter;

use crate::backup::{unpack, Stop};

fn archive(home: &Path, names: &[&str]) -> PathBuf {
    let path = home.join("given.zip");
    let mut zip = ZipWriter::new(File::create(&path).unwrap());
    for name in names {
        zip.start_file(*name, SimpleFileOptions::default()).unwrap();
        zip.write_all(name.as_bytes()).unwrap();
    }
    zip.finish().unwrap();
    path
}

fn files_in(directory: &Path) -> Vec<PathBuf> {
    let entries = fs::read_dir(directory).unwrap().map(|entry| entry.unwrap());
    let mut files: Vec<_> = entries
        .flat_map(|entry| match entry.file_type().unwrap().is_dir() {
            true => files_in(&entry.path()),
            false => vec![entry.path()],
        })
        .collect();
    files.sort();
    files
}

#[test]
fn a_backup_writes_nothing_outside_of_where_it_is_unpacked() {
    let outer = tempfile::tempdir().unwrap();
    let home = outer.path().join("a/home");
    fs::create_dir_all(&home).unwrap();
    let absolute = outer.path().join("absolute");
    let names = [
        "../up",
        "../../../up",
        "..\\..\\..\\up",
        "profiles/../../../../up",
        absolute.to_str().unwrap(),
        "./config.json",
        "profiles\\1.yaml",
    ];
    let given = archive(&home, &names);
    let (_waiting, stop) = Stop::new();
    let staging = unpack(&home, &given, &stop).unwrap();
    let staged = ["config.json", "profiles/1.yaml"].map(|name| staging.path().join(name));
    let expected = [std::slice::from_ref(&given), &staged[..]].concat();
    assert_eq!(files_in(outer.path()), expected);
    drop(staging);
    assert_eq!(files_in(outer.path()), [given]);
}

#[test]
fn a_backup_that_says_it_is_too_large_is_not_unpacked() {
    let home = tempfile::tempdir().unwrap();
    let given = archive(home.path(), &["config.json"]);
    let mut bytes = fs::read(&given).unwrap();
    let central = bytes.windows(4).position(|four| four == b"PK\x01\x02");
    let size = central.unwrap() + 24;
    bytes[size..size + 4].copy_from_slice(&((512_u32 << 20) + 1).to_le_bytes());
    fs::write(&given, bytes).unwrap();
    let (_waiting, stop) = Stop::new();
    let error = unpack(home.path(), &given, &stop).err().unwrap();
    assert!(error.to_string().contains("more than"), "{error}");
    assert_eq!(files_in(home.path()), [given]);
}

use std::fs::{self, Permissions};
use std::os::unix::fs::PermissionsExt;
use std::time::Duration;

use serde_json::json;

use super::fake::{local, FakeCore, Steps};
use crate::session::Session;
use crate::usage::Usage;

#[tokio::test]
async fn a_batch_is_acknowledged_only_once_its_file_is_in_place() {
    local(async {
        let core = FakeCore::new(Steps::default());
        let batch = json!({"id": 7, "entries": []});
        core.answers
            .borrow_mut()
            .insert("usage.take", batch.clone());
        let shared = tempfile::tempdir().unwrap();
        let directory = shared.path().join("tunnel/usage");
        let in_the_way = directory.join("7.json.tmp");
        fs::create_dir_all(&in_the_way).unwrap();
        let limit = Duration::from_secs(30);
        let session = Session::open(core.clone(), limit).await.unwrap();
        let usage = Usage::new(shared.path(), session);

        usage.take().await.unwrap();
        assert!(core.params("usage.take").is_empty());
        assert!(usage.record(true).await.is_err());
        assert!(core.params("usage.ack").is_empty());

        fs::remove_dir(&in_the_way).unwrap();
        // Takes a new file, and cannot be counted.
        fs::set_permissions(&directory, Permissions::from_mode(0o300)).unwrap();
        assert!(usage.take().await.is_err());
        assert!(core.params("usage.ack").is_empty());

        fs::set_permissions(&directory, Permissions::from_mode(0o700)).unwrap();
        usage.take().await.unwrap();
        let kept = fs::read(directory.join("7.json")).unwrap();
        let kept: serde_json::Value = serde_json::from_slice(&kept).unwrap();
        assert_eq!(kept, batch);
        assert_eq!(core.params("usage.ack"), [json!({"id": 7})]);

        for id in 0..2000 {
            fs::write(directory.join(format!("{id}.json")), "{}").unwrap();
        }
        let next = json!({"id": 2001, "entries": []});
        core.answers.borrow_mut().insert("usage.take", next);
        usage.record(false).await.unwrap();
        assert_eq!(core.params("usage.ack").len(), 1);
        assert!(!directory.join("2001.json").exists());
        assert_eq!(core.methods().last().unwrap(), "usage.stop");
    })
    .await;
}

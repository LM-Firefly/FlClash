use std::fs;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use concord_common::sync::lock;
use concord_proto::types::UsageBatch;
use concord_proto::ApiError;
use mcp::Ended;
use rusqlite::Connection;
use serde_json::{json, Value as Json};
use tempfile::TempDir;

use super::host::App;
use super::{at, sample, start};
use crate::usage::calls::Call;
use crate::usage::{import, import_kept, Usage};
use crate::worker::Worker;

const DAY: i64 = 86_400_000;
const SLOT: i64 = 1_772_366_400_000;

struct Bench {
    home: TempDir,
    usage: Worker<Usage>,
    log: Arc<Mutex<Vec<String>>>,
}

fn bench() -> Bench {
    let home = tempfile::tempdir().unwrap();
    let mut usage = Usage::new(&at(home.path()), Arc::default());
    usage.kept = Some(home.path().join("kept"));
    fs::create_dir(home.path().join("kept")).unwrap();
    Bench {
        usage: Worker::start("usage", || Ok(usage)).unwrap(),
        log: Arc::default(),
        home,
    }
}

fn entry(slot: i64, host: &str, up: u64) -> Json {
    json!({
        "slot": slot, "app": "browser", "domain": "example.com", "host": host,
        "node": "HK", "direct": false, "up": up, "down": 0,
    })
}

fn batch(id: u64, entries: Vec<Json>) -> UsageBatch {
    serde_json::from_value(json!({"id": id, "entries": entries})).unwrap()
}

impl Bench {
    fn file(&self) -> PathBuf {
        self.home.path().join("usage.sqlite")
    }

    fn conn(&self) -> Connection {
        Connection::open(self.file()).unwrap()
    }

    fn count(&self, sql: &str) -> i64 {
        self.conn().query_row(sql, [], |row| row.get(0)).unwrap()
    }

    fn total(&self) -> i64 {
        self.count("SELECT COALESCE(SUM(up), 0) FROM usage_hours")
    }

    async fn store(&self, batches: Vec<UsageBatch>) -> Result<(), ApiError> {
        let stored = self.usage.run(move |usage| Ok(usage.store(&batches)?));
        stored.await
    }

    /// Batches that each hold as many bytes as their id.
    fn keep(&self, ids: impl IntoIterator<Item = u64>) {
        for id in ids {
            let text = json!({"id": id, "entries": [entry(SLOT, "a.example.com", id)]});
            let path = self.home.path().join(format!("kept/{id}.json"));
            fs::write(path, text.to_string()).unwrap();
        }
    }

    fn kept(&self) -> Vec<String> {
        let files = fs::read_dir(self.home.path().join("kept")).unwrap();
        let named = |file: std::io::Result<fs::DirEntry>| file.unwrap().file_name();
        let mut names: Vec<_> = files
            .map(|file| named(file).into_string().unwrap())
            .collect();
        names.sort_by_key(|name| (name.len(), name.clone()));
        names
    }

    async fn import(&self, files: &[&str]) -> Result<(), ApiError> {
        let files = serde_json::from_value(json!({"files": files})).unwrap();
        let log = self.log.clone();
        import(&self.usage, files, &move |line| {
            lock(&log).push(line.into())
        })
        .await
    }

    /// What a host does as it starts.
    async fn take_over(&self) {
        let log = self.log.clone();
        import_kept(&self.usage, &move |line| lock(&log).push(line.into())).await;
    }

    async fn import_kept(&self) -> Result<(), ApiError> {
        let kept = self.kept();
        let kept: Vec<_> = kept.iter().map(String::as_str).collect();
        self.import(&kept).await
    }
}

fn schema(conn: &Connection) -> Vec<(String, String)> {
    let sql = "SELECT name, sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY rowid";
    let mut query = conn.prepare(sql).unwrap();
    let rows = query.query_map([], |row| <(String, String)>::try_from(row));
    rows.unwrap().collect::<rusqlite::Result<_>>().unwrap()
}

/// `usage/drift.sql` holds a database made by the last app that opened the file
/// itself.
#[tokio::test]
async fn the_database_is_the_one_an_earlier_app_reads_and_wrote() {
    let bench = bench();
    bench.store(vec![]).await.unwrap();
    let earlier = tempfile::tempdir().unwrap();
    let conn = Connection::open(earlier.path().join("usage.sqlite")).unwrap();
    conn.execute_batch(&sample("usage/drift")).unwrap();
    let (now, then) = (schema(&bench.conn()), schema(&conn));
    assert_eq!(now[..then.len()], then);
    assert_eq!(bench.count("PRAGMA user_version"), 1);
    drop(conn);

    let mut usage = Usage::new(&at(earlier.path()), Arc::default());
    let calls = json!(usage.calls().unwrap());
    assert_eq!(calls, json!({"callers": [], "today": [], "strangers": []}));
    drop(usage);

    let (host, _) = start(earlier.path(), "1");
    let mut app = App::greeted(&host).await;
    let both = json!({"from": 20260301, "to": 20260302});
    assert_eq!(
        app.result("usage.hours", json!({"day": 20260301})).await,
        json!([[23, false, 10, 20], [23, true, 1, 2]])
    );
    assert_eq!(
        app.result("usage.days", both.clone()).await,
        json!([
            [20260301, false, 10, 20],
            [20260301, true, 1, 2],
            [20260302, false, 8, 10]
        ])
    );
    let mut apps = both;
    apps["dimension"] = "app".into();
    assert_eq!(app.result("usage.name_count", apps.clone()).await, 4);
    assert_eq!(
        app.result("usage.ranking", apps).await,
        json!([
            ["browser", 10, 20, 0],
            ["mail", 3, 4, 0],
            ["concord", 1, 2, 3],
            ["", 5, 6, 0]
        ])
    );
}

#[tokio::test]
async fn a_search_takes_each_term_as_it_is_written() {
    let home = tempfile::tempdir().unwrap();
    let conn = Connection::open(home.path().join("usage.sqlite")).unwrap();
    let rows = "INSERT INTO usage_records VALUES (1, 'a_b', 'x', '', 'HK', 0, 2, 0);
         INSERT INTO usage_records VALUES (1, 'aXb', 'x', '', 'HK', 0, 1, 0);";
    conn.execute_batch(&(sample("usage/drift") + rows)).unwrap();
    let (host, _) = start(home.path(), "1");
    let mut app = App::greeted(&host).await;
    for (terms, found) in [
        (json!(["A_B"]), json!([["a_b", 2, 0, 0]])),
        (json!(["a", "x"]), json!([["aXb", 1, 0, 0]])),
        (json!(["%"]), json!([])),
    ] {
        let asked = json!({"dimension": "app", "from": 1, "to": 1, "terms": terms});
        let ranking = app.result("usage.ranking", asked).await;
        assert_eq!(ranking, found);
    }
}

#[tokio::test]
async fn each_order_takes_the_rows_that_come_first_in_it() {
    let home = tempfile::tempdir().unwrap();
    let conn = Connection::open(home.path().join("usage.sqlite")).unwrap();
    let rows = "INSERT INTO usage_records VALUES
         (1, 'amy', 'x', '', 'HK', 0, 50, 1),
         (1, 'Bob', 'x', '', 'DIRECT', 1, 2, 60),
         (1, 'cat', 'x', '', 'HK', 0, 12, 22),
         (1, 'cat', 'x', '', 'DIRECT', 1, 12, 22),
         (1, 'dan', 'x', '', 'HK', 0, 1, 2),
         (1, '', 'x', '', 'HK', 0, 500, 500),
         (1, '', 'x', '', 'DIRECT', 1, 500, 500);";
    conn.execute_batch(&(sample("usage/drift") + rows)).unwrap();
    let (host, _) = start(home.path(), "1");
    let mut app = App::greeted(&host).await;
    let asked = json!({"dimension": "app", "from": 1, "to": 1});
    let all = app.result("usage.ranking", asked.clone()).await;
    let by_total = json!([
        ["cat", 24, 44, 34],
        ["Bob", 2, 60, 62],
        ["amy", 50, 1, 0],
        ["dan", 1, 2, 0],
        ["", 1000, 1000, 1000]
    ]);
    assert_eq!(all, by_total);
    for (order, largest, smallest) in [
        ("total", ["cat", "Bob"], ["dan", "amy"]),
        ("proxy", ["amy", "cat"], ["Bob", "dan"]),
        ("direct", ["Bob", "cat"], ["amy", "dan"]),
        ("up", ["amy", "cat"], ["dan", "Bob"]),
        ("down", ["Bob", "cat"], ["amy", "dan"]),
        ("name", ["dan", "cat"], ["amy", "Bob"]),
    ] {
        for (ascending, first) in [(false, largest), (true, smallest)] {
            let mut asked = asked.clone();
            asked["order"] = order.into();
            asked["ascending"] = ascending.into();
            let whole = app.result("usage.ranking", asked.clone()).await;
            let last = whole.as_array().unwrap().last().unwrap();
            assert_eq!(last[0], "", "{order} {ascending}");
            asked["limit"] = 2.into();
            let rows = app.result("usage.ranking", asked).await;
            let names: Vec<_> = rows.as_array().unwrap().iter().map(|row| &row[0]).collect();
            assert_eq!(names, first, "{order} {ascending}");
        }
    }
}

#[tokio::test]
async fn a_batch_is_counted_once_and_whole_or_not_at_all() {
    let bench = bench();
    let two = |id| batch(id, vec![entry(SLOT, "a", 1), entry(SLOT, "b", 2)]);
    bench.store(vec![two(5)]).await.unwrap();
    bench.store(vec![two(5), two(6)]).await.unwrap();
    assert_eq!(bench.total(), 6);

    for (id, at) in [(7, "usage_records WHEN NEW.up = 2"), (8, "usage_marks")] {
        let before = bench.total();
        let no_room = format!(
            "CREATE TRIGGER no_room BEFORE INSERT ON {at} BEGIN SELECT RAISE(ABORT, 'no room'); END"
        );
        bench.conn().execute_batch(&no_room).unwrap();
        assert!(bench.store(vec![two(id)]).await.is_err());
        assert_eq!(bench.total(), before, "{at}");
        bench.conn().execute_batch("DROP TRIGGER no_room").unwrap();
        bench.store(vec![two(id)]).await.unwrap();
        assert_eq!(bench.total(), before + 3);
    }
}

#[tokio::test]
async fn what_went_direct_is_of_no_node_it_was_to_go_through() {
    let bench = bench();
    let mut direct = entry(SLOT, "a", 1);
    direct["direct"] = true.into();
    let stored = bench.store(vec![batch(1, vec![direct, entry(SLOT, "a", 2)])]);
    stored.await.unwrap();
    let of = |node| format!("SELECT up FROM usage_records WHERE node = '{node}'");
    assert_eq!(bench.count(&of("DIRECT")), 1);
    assert_eq!(bench.count(&of("HK")), 2);
}

#[tokio::test]
async fn a_day_that_is_over_keeps_the_names_of_its_largest_hosts() {
    let bench = bench();
    let hosts = (1..=1003).map(|up| entry(SLOT, &format!("h{up}"), up));
    bench.store(vec![batch(1, hosts.collect())]).await.unwrap();
    let names = "SELECT COUNT(DISTINCT host) FROM usage_records WHERE host <> ''";
    assert_eq!(bench.count(names), 1003);
    let next = batch(2, vec![entry(SLOT + 3 * DAY, "h1", 1)]);
    bench.store(vec![next]).await.unwrap();
    let unnamed = "SELECT SUM(up) FROM usage_records WHERE host = ''";
    assert_eq!(bench.count(unnamed), 1 + 2 + 3);
    let all = "SELECT SUM(up) FROM usage_records";
    assert_eq!(bench.count(all), bench.total());
}

/// The pages count their days with the same clock.
#[tokio::test]
async fn a_slot_is_of_the_local_day_and_hour() {
    let bench = bench();
    let slots: Vec<_> = (0..366 * 48).map(|half| SLOT + half * DAY / 48).collect();
    let entries = slots.iter().map(|slot| entry(*slot, "a", 1)).collect();
    bench.store(vec![batch(1, entries)]).await.unwrap();
    let conn = bench.conn();
    let list = Json::from(slots).to_string();
    let differ = "WITH expected AS (
             SELECT CAST(strftime('%Y%m%d', value / 1000, 'unixepoch', 'localtime') AS INTEGER) AS day,
                    CAST(strftime('%H', value / 1000, 'unixepoch', 'localtime') AS INTEGER) AS hour,
                    COUNT(*) AS up FROM json_each(?1) GROUP BY 1, 2)
         SELECT COUNT(*) FROM (SELECT day, hour, up FROM usage_hours EXCEPT SELECT * FROM expected)";
    let differ: i64 = conn.query_row(differ, [list], |row| row.get(0)).unwrap();
    assert_eq!(differ, 0);
}

#[tokio::test]
async fn a_file_that_does_not_open_is_tried_again() {
    let bench = bench();
    fs::create_dir(bench.file()).unwrap();
    let one = || vec![batch(1, vec![entry(SLOT, "a", 1)])];
    assert!(bench.store(one()).await.is_err());
    fs::remove_dir(bench.file()).unwrap();
    bench.store(one()).await.unwrap();
    assert_eq!(bench.total(), 1);
}

#[tokio::test]
async fn a_client_that_is_forgotten_leaves_its_calls_in_the_total() {
    let bench = bench();
    let count = |times: usize| {
        let counted = bench.usage.run(move |usage| {
            for n in 0..times {
                let (client, ip) = (format!("client {n}"), format!("192.0.2.{n}"));
                let call = Call {
                    tool: "status",
                    ended: if n == 0 { Ended::Late } else { Ended::Well },
                    took: Duration::from_millis(5),
                };
                usage.count(client, ip.clone(), Some(call));
                usage.count(String::new(), ip, None);
            }
            Ok(json!(usage.calls()?))
        });
        counted
    };
    for (times, total, failures) in [(50, 50, 1), (300, 350, 2)] {
        let calls = count(times).await.unwrap();
        let sum = |list: &str, of: &str| {
            let rows = calls[list].as_array().unwrap().iter();
            rows.map(|row| row[of].as_i64().unwrap()).sum::<i64>()
        };
        assert_eq!(sum("callers", "calls"), total);
        assert_eq!(sum("callers", "failures"), failures);
        assert_eq!(sum("strangers", "calls"), total);
        assert_eq!(sum("today", "calls"), total);
        for list in ["callers", "strangers"] {
            assert_eq!(calls[list].as_array().unwrap().len(), 21, "{calls}");
        }
    }
}

#[tokio::test]
async fn a_file_of_a_newer_app_is_left_alone() {
    let bench = bench();
    let conn = bench.conn();
    conn.execute_batch(&sample("usage/drift")).unwrap();
    conn.pragma_update(None, "user_version", 2).unwrap();
    let before = bench.total();
    let stored = bench.store(vec![batch(1, vec![entry(SLOT, "a", 1)])]);
    let error = stored.await.unwrap_err();
    assert_eq!(json!(error.data)["kind"], "unavailable");
    assert_eq!(bench.total(), before);
}

#[tokio::test]
async fn kept_files_go_only_once_they_are_stored() {
    let bench = bench();
    bench.store(vec![]).await.unwrap();
    let no_room = "CREATE TRIGGER no_room BEFORE INSERT ON usage_records
         WHEN NEW.up = 17 BEGIN SELECT RAISE(ABORT, 'no room'); END";
    bench.conn().execute_batch(no_room).unwrap();
    bench.keep(1..=18);
    assert!(bench.import_kept().await.is_err());
    assert_eq!(bench.total(), (1..=16).sum::<i64>());
    assert_eq!(bench.kept(), ["17.json", "18.json"]);

    bench.conn().execute_batch("DROP TRIGGER no_room").unwrap();
    bench.import_kept().await.unwrap();
    assert_eq!(bench.total(), (1..=18).sum::<i64>());
    assert!(bench.kept().is_empty());
}

#[tokio::test]
async fn files_left_when_the_app_died_are_counted_once() {
    for (stored, dropped) in [(16, 0), (16, 1), (16, 15), (19, 17)] {
        let bench = bench();
        bench.keep(1..=stored);
        bench.import_kept().await.unwrap();
        bench.keep(dropped + 1..=20);
        bench.import_kept().await.unwrap();
        assert_eq!(bench.total(), (1..=20).sum::<i64>(), "{stored} {dropped}");
        assert!(bench.kept().is_empty());
    }
}

#[tokio::test]
async fn only_batches_kept_for_the_app_are_read_and_deleted() {
    let bench = bench();
    bench.keep([1, 3]);
    fs::write(bench.home.path().join("kept/2.json"), "not json").unwrap();
    let outside = bench.home.path().join("7.json");
    fs::write(&outside, "{}").unwrap();
    for name in [
        "../7.json",
        outside.to_str().unwrap(),
        "1.json.tmp",
        "a.json",
        "",
    ] {
        let error = bench.import(&["1.json", name]).await.unwrap_err();
        assert_eq!(json!(error.data)["kind"], "invalid_params", "{name}");
    }
    assert!(outside.exists());
    assert_eq!(bench.kept().len(), 3);

    bench.import_kept().await.unwrap();
    assert_eq!(bench.total(), 4);
    assert!(bench.kept().is_empty());
    assert_eq!(lock(&bench.log).len(), 1);
}

#[tokio::test]
async fn what_an_earlier_app_kept_is_taken_over_once() {
    for (stored, dropped) in [(0, 0), (16, 0), (16, 15), (19, 17)] {
        let bench = bench();
        bench.keep(1..=stored);
        bench.take_over().await;
        bench.keep(dropped + 1..=120);
        fs::write(bench.home.path().join("kept/kept.tmp"), "{").unwrap();
        bench.take_over().await;
        assert_eq!(bench.total(), (1..=120).sum::<i64>(), "{stored} {dropped}");
        assert_eq!(bench.kept(), ["kept.tmp"]);
    }
}

#[tokio::test]
async fn what_cannot_be_taken_over_is_left_for_the_next_start() {
    let bench = bench();
    fs::create_dir(bench.file()).unwrap();
    bench.keep([9, 10]);
    bench.take_over().await;
    assert_eq!(bench.kept(), ["9.json", "10.json"]);
    assert_eq!(lock(&bench.log).len(), 1);
    fs::remove_dir(bench.file()).unwrap();
    bench.take_over().await;
    assert_eq!(bench.total(), 19);

    fs::remove_dir(bench.home.path().join("kept")).unwrap();
    bench.take_over().await;
    assert_eq!(lock(&bench.log).len(), 1);
}

#[tokio::test]
async fn the_calls_an_extension_left_are_counted_once() {
    let bench = bench();
    let left = bench.home.path().join("calls");
    fs::create_dir(&left).unwrap();
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
    let now = now.as_millis() as i64;
    let leave = |number: i64, calls: i64| {
        let call = |tool: &str, ended: &str| {
            json!({
                "client": "agent", "ip": "192.0.2.9", "tool": tool, "ended": ended, "at": now,
                "calls": calls, "millis": 10 * calls, "longest": 10,
            })
        };
        let rows = json!([call("status", "well"), call("status", "late"), call("", "")]);
        fs::write(left.join(format!("{number}.json")), rows.to_string()).unwrap();
    };
    let take = async || {
        let left = left.clone();
        let taken = bench.usage.run(move |usage| {
            let dropped = usage.take_calls(&left)?;
            Ok((json!(usage.calls()?), dropped.len()))
        });
        taken.await.unwrap()
    };
    leave(9, 1);
    leave(10, 2);
    fs::write(left.join("8.json"), "[").unwrap();
    let (calls, dropped) = take().await;
    assert_eq!(dropped, 1);
    let caller = json!({
        "client": "agent", "ip": "192.0.2.9", "tool": "status", "calls": 6, "failures": 3,
    });
    assert_eq!(calls["callers"], json!([caller]));
    assert_eq!(calls["strangers"], json!([{"ip": "192.0.2.9", "calls": 3}]));
    let today = calls["today"].as_array().unwrap();
    assert_eq!(today.len(), 2);
    assert!(today
        .iter()
        .all(|hour| hour["calls"] == 3 && hour["millis"] == 30));
    assert_eq!(fs::read_dir(&left).unwrap().count(), 0);

    // It was stored, but could not be removed.
    leave(10, 2);
    assert_eq!(take().await, (calls, 0));
    leave(11, 1);
    assert_eq!(take().await.0["callers"][0]["calls"], 8);
}

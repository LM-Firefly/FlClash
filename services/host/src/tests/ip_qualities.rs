use std::time::{Duration, SystemTime, UNIX_EPOCH};

use super::at;
use crate::ip_qualities::{fresh, put, IpQuality, IpType, Report, Source, LASTS};
use crate::Database;

fn quality(ip: &str) -> IpQuality {
    IpQuality {
        ip: ip.into(),
        kind: IpType::Hosting,
        reports: vec![Report {
            source: Source::IpQuery,
            vpn: Some(true),
            proxy: Some(false),
            tor: None,
            abuser: None,
        }],
        organization: Some("Example".into()),
        asn: Some(64500),
    }
}

#[test]
fn a_quality_holds_for_three_days_and_is_dropped_by_the_next() {
    let home = tempfile::tempdir().unwrap();
    let conn = Database::open(&at(home.path())).unwrap().conn;
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
    let aged = |ip: &str, hours: i64| {
        let checked_at = now.as_secs() as i64 - hours * 3600;
        let sql = "UPDATE ip_qualities SET checked_at = ? WHERE ip = ?";
        assert_eq!(conn.execute(sql, (checked_at, ip)).unwrap(), 1);
    };
    for (ip, hours, left) in [("1.1.1.1", 71, 1), ("2.2.2.2", 0, 72)] {
        put(&conn, &quality(ip)).unwrap();
        aged(ip, hours);
        let (found, holds) = fresh(&conn, ip).unwrap().unwrap();
        assert_eq!(found, quality(ip));
        let left = Duration::from_secs(left * 3600);
        assert!(holds <= left.min(LASTS) && holds + Duration::from_secs(60) > left);
    }
    for hours in [73, -1] {
        aged("1.1.1.1", hours);
        assert!(fresh(&conn, "1.1.1.1").unwrap().is_none(), "{hours}");
    }
    put(&conn, &quality("2.2.2.2")).unwrap();
    let count = "SELECT count(*) FROM ip_qualities";
    let count: i64 = conn.query_row(count, [], |row| row.get(0)).unwrap();
    assert_eq!(count, 1);
}

#[test]
fn one_that_an_earlier_build_kept_another_way_is_none() {
    let home = tempfile::tempdir().unwrap();
    let conn = Database::open(&at(home.path())).unwrap().conn;
    for kept in ["{}", r#"{"ip":"1.1.1.1","type":"satellite","reports":[]}"#] {
        put(&conn, &quality("1.1.1.1")).unwrap();
        conn.execute("UPDATE ip_qualities SET quality = ?", [kept])
            .unwrap();
        assert!(fresh(&conn, "1.1.1.1").unwrap().is_none(), "{kept}");
    }
}

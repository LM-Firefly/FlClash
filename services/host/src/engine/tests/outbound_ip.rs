use std::thread;
use std::time::Duration;

use crate::engine::outbound_ip::look_up;
use crate::tests::net::{bench, page, serve};

const FOUND: &[u8] = b"ip=198.51.100.7\nloc=US\n";

/// Answers by the path that is asked for, and ends the connection of any other.
fn sources() -> u16 {
    serve(|url, _| match url.rsplit('/').next()? {
        "found" => Some(page(&[], FOUND)),
        "slow" => {
            thread::sleep(Duration::from_secs(4));
            Some(page(&[], b"ip=198.51.100.8\n"))
        }
        "captcha" => Some(page(&[], b"prove you are human")),
        "local" => Some(page(&[], b"ip=100.64.0.1 192.168.1.2")),
        _ => None,
    })
}

#[tokio::test]
async fn the_first_answer_with_a_public_address_counts() {
    let (bench, port) = (bench(Ok(None)), sources());
    let of = |names: &[&str]| -> Vec<String> {
        let urls = names.iter();
        urls.map(|name| format!("http://127.0.0.1:{port}/{name}"))
            .collect()
    };
    let within = Duration::from_secs(5);
    for names in [
        &["found"][..],
        &["captcha", "local", "gone", "found"],
        &["slow", "found"],
    ] {
        let told = look_up(&bench.net, &of(names), within).await;
        assert_eq!(told.url, of(&["found"])[0], "{names:?}");
        assert_eq!(told.body.as_bytes(), FOUND);
        assert_eq!((told.epoch, told.version, told.error), (0, 0, None));
    }
    for (names, within, error) in [
        (&["captcha", "local"][..], within, "failed"),
        (&["slow"], Duration::from_millis(300), "timeout"),
    ] {
        let told = look_up(&bench.net, &of(names), within).await;
        assert_eq!(told.error.as_deref(), Some(error), "{names:?}");
    }
}

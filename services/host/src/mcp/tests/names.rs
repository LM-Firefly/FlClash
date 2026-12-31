//! Profiles that are named by a link, as one is whose server gives it no name.

use mcp::Failed;

use super::*;
use crate::engine::tests::turns::amid;
use crate::mcp::tools::{Tools, TOOLS};
use crate::settings::edits::Edits;

const LINK: &str = "https://sub.example.org/s3cr3t?token=s3cr3t";

async fn named_by_links() -> Bench {
    let mut bench = bench().await;
    for (id, label) in [(1, LINK.to_owned()), (2, format!("{LINK}2"))] {
        let named = json!({"id": id, "set": {"label": label}});
        bench.phone.app.result("profiles.update", named).await;
    }
    bench
}

#[tokio::test]
async fn the_link_a_profile_is_named_by_is_shown_only_with_trust() {
    let mut bench = named_by_links().await;
    for (tool, given, holds) in [
        ("status", json!({}), "https://sub.example.org"),
        ("list_profiles", json!({}), "https://sub.example.org"),
        ("read_profile", json!({}), "https://sub.example.org"),
        (
            "read_profile",
            json!({"name": "sub.example"}),
            "https://sub.example.org",
        ),
        ("read_profile", json!({"name": format!("{LINK}3")}), ""),
        ("update_profiles", json!({"name": "sub.example"}), "fits 2"),
    ] {
        let said = match bench.call(tool, given.clone()).await {
            Ok(texts) => texts.concat(),
            Err(why) => why,
        };
        assert!(said.contains(holds), "{tool} {given}: {said}");
        assert!(!said.contains("s3cr3t"), "{tool} {given}: {said}");
    }
    bench.allow(true).await;
    let read = bench.told("read_profile", json!({})).await;
    assert_eq!(read["name"], LINK);
}

#[tokio::test]
async fn trust_taken_back_while_a_profile_is_read_shows_none_of_it() {
    let mut bench = named_by_links().await;
    bench.allow(true).await;
    let engine = bench.phone.engine();
    let tools = Tools::new(engine.clone());
    let mut entries = TOOLS.iter();
    let read = entries.find(|(tool, _)| tool.name == "read_profile");
    let given = json!({});
    let said = amid(engine, 1, tools.done(read.unwrap(), &given), |state| {
        state.edit(Edits::default().set("/mcp/allowEditing", false))?;
        Ok(())
    });
    let Err(Failed(_, why)) = said.await else {
        panic!("it is shown");
    };
    assert!(
        !why.contains("s3cr3t") && !why.contains("192.0.2.1"),
        "{why}"
    );
}

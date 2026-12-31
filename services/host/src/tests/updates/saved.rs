use std::fs;
use std::sync::Arc;

use futures_util::{poll, FutureExt};
use serde_json::json;

use super::{everything, held, serving, updating, Site};
use crate::engine::tests::handed::Hold;
use crate::tests::fetch::App;
use crate::updates::{Item, Updates};

#[tokio::test]
async fn what_is_saved_once_all_subscriptions_show_as_updating_is_kept() {
    let app = Arc::new(App::new(
        &json!({"profiles": [everything()["profiles"][2]]}),
    ));
    fs::create_dir_all(app.home.path().join("temp")).unwrap();
    fs::write(app.home.path().join("temp/mine"), "mine").unwrap();
    let updates = Updates::new(Site::of(&app, Some(serving(|_| ()).0)));
    let report = |_, _| ();
    let mut updating_all = updates.update_profiles(&report).boxed();
    let mut is_saved = false;
    while !is_saved {
        let turn = Hold::on(&app.state);
        assert!(poll!(&mut updating_all).is_pending(), "it never shows");
        let saved = app.state.change(|state| {
            let is_shown = !state.downloads.keys().is_empty();
            if is_shown {
                state.write(|_, files| files.place("temp/mine", "profiles/3.yaml"))?;
            }
            Ok(is_shown)
        });
        drop(turn);
        is_saved = saved.await.unwrap();
    }
    updating_all.await.unwrap();
    assert_eq!(held(&app, Item::Profile(3)).as_deref(), Some("mine"));
    assert_eq!(updating(&app), json!([]));
}

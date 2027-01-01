//! The user's own nodes, which any profile can use.

use std::sync::Arc;

use concord_proto::ApiError;
use rusqlite::Connection;
use serde_json::{json, Map, Value as Json};

use super::{
    among, check_users, guard, is_free, kept, mapping, names, one, store, unused, version,
};
use super::{Checked, Kept, Renamed, Trial};
use crate::engine::asked::given::{Changed, ItemKind};
use crate::engine::asked::writing::{expected, Of, Over};
use crate::engine::asked::{no, taken, Answer, Asker};
use crate::engine::control::Engine;
use crate::making::check_node;
use crate::queries::{self, Names};
use crate::recipe::Setup;
use crate::settings::legacy::fresh_id;
use crate::snapshot::GROUP_TYPES;
use crate::{proxies, Result};

const IS_GROUP: &str = "is_group";

/// The Core takes a group for a node too.
fn is_node(definition: &Map<String, Json>) -> Answer<()> {
    let kind = definition.get("type").and_then(Json::as_str);
    match kind.filter(|kind| GROUP_TYPES.contains(kind)) {
        Some(kind) => Err(ApiError::rejected_because(
            IS_GROUP,
            format!("\"{kind}\" is a type of group, not of node. Add it as a group instead."),
        )),
        None => Ok(()),
    }
}

/// `stored` is what the node was so far.
fn no_new_front(definition: &Map<String, Json>, stored: &Json) -> Answer<()> {
    let front = definition.get("dialer-proxy");
    if front.is_none() || front == stored.get("dialer-proxy") {
        return Ok(());
    }
    Err(no(
        "A dialer-proxy in a node has no effect. The user can choose what a node goes through in \
         FlClash.",
    ))
}

pub(super) async fn add_node(
    engine: &Arc<Engine>,
    asker: Asker,
    content: String,
) -> Answer<Changed> {
    let node = mapping(content).await?;
    is_node(&node)?;
    no_new_front(&node, &Json::Null)?;
    let node = Json::from(node);
    let (name, of) = (proxies::name(&node), Renamed::Node(None));
    let wanted = name.clone();
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        is_free(conn, &wanted, of)?;
        Ok(kept(conn, ItemKind::Node, 0)?.last().map(Kept::id))
    });
    let last = read.await?;
    check_node(node.clone()).await?;
    let new = fresh_id();
    let runs = json!([{"after": last, "rows": [{"id": new, "definition": node}]}]);
    let checked = Checked {
        over: Over::Adds(Of::Node(new)),
        basis: None,
        guard: guard(Some(name.clone()), of),
        command: ("proxies.insert", json!({"runs": runs})),
        users: vec![],
    };
    let (changed, _) = store(engine, asker, checked).await?;
    Ok(changed.with("name", name))
}

pub(super) async fn change_node(
    engine: &Arc<Engine>,
    asker: Asker,
    name: String,
    content: String,
    given: Option<String>,
) -> Answer<Changed> {
    let node = mapping(content).await?;
    is_node(&node)?;
    let new = Json::from(node.clone());
    let read = engine.sources.state.run(move |state| {
        let conn = &state.database.conn;
        let stored = one("node", &name, &kept(conn, ItemKind::Node, 0)?)?;
        no_new_front(&node, &stored.row["definition"])?;
        let (id, new) = (stored.id(), Json::from(node));
        let name = proxies::name(&new);
        let renamed = (name != stored.name).then(|| name.clone());
        if let Some(name) = &renamed {
            is_free(conn, name, Renamed::Node(Some(id)))?;
        }
        let users = queries::proxy_users(conn, Names::of([stored.name]))?;
        let users = among(&kept(conn, ItemKind::Profile, 0)?, &users);
        let now = version(state, Of::Node(id))?;
        let update = json!({"id": id, "set": {"definition": new}});
        let customs = users.iter().filter(|user| user.row["type"] == "custom");
        let customs: Vec<_> = customs.map(|user| (user.id(), user.name.clone())).collect();
        let settings = state.settings();
        let read = |conn: &Connection| {
            let setups = customs.iter();
            let setups = setups.map(|(id, _)| Setup::read(conn, settings.clone(), Some(*id)));
            setups.collect::<Result<Vec<_>>>()
        };
        let stored = read(&state.database.conn)?;
        let changed = state.tried(|tx| {
            proxies::update(tx, taken(update.clone())?)?;
            read(tx)
        })?;
        let trials = customs.iter().zip(changed).zip(stored);
        let trials = trials.map(|(((_, name), changed), stored)| Trial {
            name: name.clone(),
            changed,
            stored,
        });
        let trials: Vec<_> = trials.collect();
        Ok((id, name, renamed, users, trials, update, now))
    });
    let (id, name, renamed, users, trials, update, now) = read.await?;
    let expected = expected(asker, given, now)?;
    check_node(new).await?;
    check_users(engine, trials).await?;
    let of = Of::Node(id);
    let checked = Checked {
        over: Over::Stored { of, expected },
        basis: None,
        guard: guard(renamed, Renamed::Node(Some(id))),
        command: ("proxies.update", update),
        users: users.iter().map(Kept::id).collect(),
    };
    let (changed, _) = store(engine, asker, checked).await?;
    let changed = changed.with("name", name);
    Ok(changed.with("affected", names(&users)))
}

pub(super) async fn delete_node(
    engine: &Arc<Engine>,
    asker: Asker,
    name: String,
    given: Option<String>,
) -> Answer<Changed> {
    let read = engine.sources.state.run(move |state| {
        let nodes = kept(&state.database.conn, ItemKind::Node, 0)?;
        let node = one("node", &name, &nodes)?;
        let now = version(state, Of::Node(node.id()))?;
        Ok((node, now))
    });
    let (node, now) = read.await?;
    let (id, name) = (node.id(), node.name);
    let own = name.clone();
    let checked = Checked {
        over: Over::Stored {
            of: Of::Node(id),
            expected: expected(asker, given, now)?,
        },
        basis: None,
        guard: Box::new(move |state| {
            let conn = &state.database.conn;
            unused(conn, &queries::proxy_users(conn, Names::of([own]))?)
        }),
        command: ("proxies.delete", json!({"ids": [id]})),
        users: vec![],
    };
    let (changed, _) = store(engine, asker, checked).await?;
    Ok(changed.with("name", name))
}

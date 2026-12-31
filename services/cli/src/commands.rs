//! Which command of the host each of ours is, and with what.

use std::io::{stdin, Read as _};
use std::path::{Path, PathBuf};
use std::{fs, io};

use serde_json::{json, Map, Value as Json};

use crate::args::{
    word, Call, Capture, Connections, Dns, Listed, Logs, Module, Node, OneModule, Profile, Proxy,
    ProxyGroup, Rule, RuleSets, Scope, Script, SwitchedRule, Turn,
};
use crate::show::{self, live, stored};
use crate::{Failure, Output, USAGE};

pub const STATUS: &str = "query.status";

pub struct Asks {
    pub method: &'static str,
    pub params: Json,
    pub shape: fn(Json) -> Json,
    /// Said on a terminal before what takes long.
    pub wait: Option<&'static str>,
    pub text: fn(&Json) -> String,
    pub output: Output,
    /// Where the bytes go.
    pub file: Option<PathBuf>,
}

type Asked = Result<Asks, Failure>;

fn plain(method: &'static str, params: Json, text: fn(&Json) -> String) -> Asks {
    Asks {
        method,
        params,
        shape: |answer| answer,
        wait: None,
        text,
        output: Output::Shown,
        file: None,
    }
}

/// With only what was given of `params`.
fn given(method: &'static str, mut params: Json, text: fn(&Json) -> String) -> Asks {
    if let Some(params) = params.as_object_mut() {
        params.retain(|_, value| !value.is_null());
    }
    plain(method, params, text)
}

fn read(file: &Path) -> Result<String, Failure> {
    let text = match file == Path::new("-") {
        true => {
            let mut text = String::new();
            stdin().read_to_string(&mut text).map(|_| text)
        }
        false => fs::read_to_string(file),
    };
    text.map_err(|error: io::Error| {
        Failure::failed("unreadable", format!("{}: {error}", file.display()))
    })
}

fn name_of(file: &Path) -> Result<String, Failure> {
    let name = file.file_stem().filter(|_| file != Path::new("-"));
    let name = name.map(|name| name.to_string_lossy().into_owned());
    name.ok_or_else(|| {
        let message = "What comes from stdin has no name. Give it one with: --name NAME";
        Failure::new(USAGE, "usage", message)
    })
}

fn read_some(file: Option<&PathBuf>) -> Result<Option<String>, Failure> {
    file.map(|file| read(file)).transpose()
}

pub fn asks(call: Call) -> Asked {
    let listed = |Listed { search, lines }| json!({"search": search, "limit": lines});
    Ok(match call {
        Call::Status => plain(STATUS, json!({}), show::status),
        Call::Mode { mode: None } => Asks {
            shape: |status| json!({"mode": status["mode"]}),
            ..plain(STATUS, json!({}), live::mode)
        },
        Call::Mode { mode: Some(mode) } => {
            let params = json!({"mode": word(mode)});
            plain("asked.mode.set", params, live::set_mode)
        }
        Call::Tun { to: None } => Asks {
            shape: |status| json!({"tun": status["tun"], "tun_error": status["tun_error"]}),
            ..plain(STATUS, json!({}), live::tun)
        },
        Call::Tun { to: Some(to) } => turn("asked.tun.switch", to == Turn::On, live::turned_tun),
        Call::SystemProxy { to: None } => Asks {
            shape: |status| json!({"system_proxy": status["system_proxy"]}),
            ..plain(STATUS, json!({}), live::system_proxy)
        },
        Call::SystemProxy { to: Some(to) } => {
            let method = "asked.system_proxy.switch";
            turn(method, to == Turn::On, live::turned_system_proxy)
        }
        Call::Profile { act } => return profile(act.unwrap_or(Profile::List)),
        Call::Proxy { act } => match act.unwrap_or(Proxy::List) {
            Proxy::List => plain("query.proxies", json!({}), show::proxies),
            Proxy::Use { name, group } => {
                let params = json!({"name": name, "group": group});
                plain("proxies.pick", params, show::picked)
            }
            Proxy::Test { name, group } => {
                let params = json!({"name": name, "group": group});
                Asks {
                    wait: Some("Testing, which can take some seconds…"),
                    ..plain("proxies.test", params, show::proxies)
                }
            }
        },
        Call::Rule { act, lines } => rule(act.unwrap_or(Rule::List { lines })),
        Call::Module { act } => return module(act.unwrap_or(Module::List)),
        Call::Script { act } => return script(act.unwrap_or(Script::List)),
        Call::Node { act } => return node(act.unwrap_or(Node::List)),
        Call::Group { act, of } => return group(act.unwrap_or(ProxyGroup::List(of))),
        Call::Connections { act, of } => match act.unwrap_or(Connections::List(of)) {
            Connections::List(of) => plain("query.connections", listed(of), show::connections),
            Connections::Close { ids, all } => {
                let params = match all {
                    true => json!({"all": true}),
                    false => json!({"ids": ids}),
                };
                plain("asked.connections.close", params, live::closed)
            }
        },
        Call::Requests(of) => Asks {
            shape: |mut answer| {
                let requests = answer["connections"].take();
                json!({"total": answer["total"], "requests": requests})
            },
            ..plain("query.requests", listed(of), show::requests)
        },
        Call::Dns { act, of } => match act.unwrap_or(Dns::List(of)) {
            Dns::List(of) => plain("query.dns", listed(of), show::lookups),
            Dns::Lookup { name, kind } => {
                let params = json!({"name": name, "type": kind});
                given("asked.dns.query", params, live::answers)
            }
            Dns::Clear => plain("asked.dns.clear", json!({}), live::cleared),
        },
        Call::Capture { act, of } => capture(act.unwrap_or(Capture::List(of))),
        Call::Ip { node, group } => {
            let params = json!({"node": node, "group": group});
            given("asked.exit_ip", params, live::exit_ip)
        }
        Call::Tailscale => plain("asked.tailnet.status", json!({}), live::tailnet),
        Call::Traffic { days, by, .. } => {
            let by = by.map(word);
            let params = json!({"days": days, "by": by});
            plain("query.traffic", params, show::traffic)
        }
        Call::Logs { act: None, of } => plain("query.logs", listed(of), show::logs),
        Call::Logs { act: Some(to), .. } => {
            let enabled = matches!(to, Logs::On);
            turn("asked.core_logs.switch", enabled, live::turned_core_logs)
        }
    })
}

fn turn(method: &'static str, enabled: bool, text: fn(&Json) -> String) -> Asks {
    plain(method, json!({"enabled": enabled}), text)
}

fn items(params: Json) -> Asks {
    given("asked.items.list", params, stored::items)
}

/// One of them, whose text is what is asked for.
fn item(params: Json) -> Asks {
    Asks {
        output: Output::Verbatim,
        ..given("asked.items.list", params, stored::content)
    }
}

fn edit(params: Json) -> Asks {
    given("asked.items.edit", params, stored::changed)
}

fn profile(act: Profile) -> Asked {
    Ok(match act {
        Profile::List => plain("query.profiles", json!({}), show::profiles),
        Profile::Use { name } => plain("profiles.use", json!({"name": name}), show::used_profile),
        Profile::Update { name } => plain("profiles.refresh", json!({"name": name}), show::updated),
        Profile::Show { name } => Asks {
            output: Output::Verbatim,
            ..plain("query.profile", json!({"name": name}), show::content)
        },
        Profile::Info { name } => {
            let current = name.is_none();
            items(json!({"kind": "profile", "name": name, "current": current}))
        }
        Profile::Add { url, file, name } => {
            let name = match (&file, name) {
                (Some(file), None) => Some(name_of(file)?),
                (_, name) => name,
            };
            let content = read_some(file.as_ref())?;
            let params = json!({"url": url, "content": content, "name": name});
            given("asked.profiles.add", params, stored::added_profile)
        }
        Profile::Create { name } => {
            let params = json!({"name": name});
            plain("asked.profiles.create", params, stored::added_profile)
        }
        Profile::Edit {
            name,
            file,
            old,
            stop_auto_update,
            read: of,
        } => {
            let mut content = read(&file)?;
            // The end of the last line is of the file, and not of what takes the place.
            if old.as_ref().is_some_and(|old| !old.ends_with('\n')) && content.ends_with('\n') {
                content.pop();
                content.truncate(content.strip_suffix('\r').unwrap_or(&content).len());
            }
            let params = json!({
                "name": name, "content": content, "old_text": old,
                "stop_auto_update": stop_auto_update, "version": of.version,
            });
            given("asked.profiles.edit", params, stored::changed)
        }
        Profile::Rename { name, new, read } => {
            let params = json!({"name": name, "new_name": new, "version": read.version});
            given("asked.profiles.rename", params, stored::changed)
        }
        Profile::Delete { name, read } => {
            let params = json!({"name": name, "version": read.version});
            given("asked.profiles.delete", params, stored::changed)
        }
    })
}

fn rule(act: Rule) -> Asks {
    let scope = |is_global| if is_global { "global" } else { "profile" };
    let change = |method, Scope { global, of }: Scope, mut params: Json| {
        params["scope"] = scope(global).into();
        params["profile"] = of.profile.into();
        given(method, params, stored::changed)
    };
    let switch = |SwitchedRule { position, of, read }, enabled| {
        let params = json!({
            "position": position, "enabled": enabled, "profile": of.profile,
            "version": read.version,
        });
        given("asked.rules.switch", params, stored::changed)
    };
    match act {
        Rule::List { lines } => plain("query.rules", json!({"limit": lines}), show::rules),
        Rule::Search { text, lines } => {
            let params = json!({"search": text, "limit": lines});
            plain("query.rules", params, show::rules)
        }
        Rule::Match { address } => plain("query.route", json!({"address": address}), show::route),
        Rule::Added { global, of, listed } => {
            let params = json!({
                "scope": scope(global), "profile": of.profile, "search": listed.search,
                "limit": listed.lines,
            });
            given("asked.rules.list", params, stored::added_rules)
        }
        Rule::Add {
            rule,
            at,
            scope,
            read,
        } => {
            let params = json!({"rule": rule, "position": at, "version": read.version});
            change("asked.rules.add", scope, params)
        }
        Rule::Change {
            position,
            rule,
            scope,
            read,
        } => {
            let params = json!({"position": position, "rule": rule, "version": read.version});
            change("asked.rules.change", scope, params)
        }
        Rule::Move {
            position,
            to,
            scope,
            read,
        } => {
            let params = json!({"position": position, "to": to, "version": read.version});
            change("asked.rules.move", scope, params)
        }
        Rule::Delete {
            position,
            scope,
            read,
        } => {
            let params = json!({"position": position, "version": read.version});
            change("asked.rules.delete", scope, params)
        }
        Rule::Off(of) => switch(of, false),
        Rule::On(of) => switch(of, true),
        Rule::Update { name } => {
            let params = json!({"name": name});
            given("asked.rule_sets.update", params, stored::updated_rule_sets)
        }
        Rule::Sets {
            act: None | Some(RuleSets::List),
        } => items(json!({"kind": "rule_set"})),
        Rule::Sets {
            act:
                Some(RuleSets::Add {
                    name,
                    url,
                    behavior,
                    format,
                }),
        } => {
            let params = json!({
                "name": name, "url": url, "behavior": word(behavior), "format": word(format),
            });
            Asks {
                wait: Some("Downloading…"),
                ..plain("asked.rule_sets.add", params, stored::added_rule_set)
            }
        }
    }
}

fn module(act: Module) -> Asked {
    let switch = |OneModule { name, read }, enabled| {
        let params = json!({"name": name, "enabled": enabled, "version": read.version});
        given("asked.modules.switch", params, stored::changed)
    };
    Ok(match act {
        Module::List => plain("asked.modules.list", json!({}), stored::modules),
        Module::Show { name } => Asks {
            output: Output::Verbatim,
            ..plain("asked.modules.read", json!({"name": name}), stored::content)
        },
        Module::Add { file, on } => {
            let params = json!({"text": read(&file)?, "enabled": on});
            plain("asked.modules.add", params, stored::changed)
        }
        Module::Edit {
            name,
            file,
            set,
            reset,
            read: of,
        } => {
            let set = set.into_iter().map(|(key, value)| (key, value.into()));
            let reset = reset.into_iter().map(|key| (key, Json::Null));
            let arguments: Map<String, Json> = set.chain(reset).collect();
            let arguments = (!arguments.is_empty()).then_some(arguments);
            let params = json!({
                "name": name, "text": read_some(file.as_ref())?, "arguments": arguments,
                "version": of.version,
            });
            given("asked.modules.edit", params, stored::changed)
        }
        Module::On(of) => switch(of, true),
        Module::Off(of) => switch(of, false),
        Module::Delete(OneModule { name, read }) => {
            let params = json!({"name": name, "version": read.version});
            given("asked.modules.delete", params, stored::changed)
        }
    })
}

fn script(act: Script) -> Asked {
    Ok(match act {
        Script::List => items(json!({"kind": "script"})),
        Script::Show { name } => item(json!({"kind": "script", "name": name})),
        Script::Add { name, file } => edit(json!({
            "kind": "script", "action": "add", "name": name, "content": read(&file)?,
        })),
        Script::Edit {
            name,
            file,
            rename,
            read: of,
        } => edit(json!({
            "kind": "script", "action": "change", "name": name, "new_name": rename,
            "content": read_some(file.as_ref())?, "version": of.version,
        })),
        Script::Delete { name, read } => edit(json!({
            "kind": "script", "action": "delete", "name": name, "version": read.version,
        })),
        Script::Use {
            name,
            none,
            of,
            read,
        } => edit(json!({
            "kind": "script", "action": if none { "stop_using" } else { "use" }, "name": name,
            "profile": of.profile, "version": read.version,
        })),
    })
}

fn node(act: Node) -> Asked {
    Ok(match act {
        Node::List => items(json!({"kind": "node"})),
        Node::Show { name } => item(json!({"kind": "node", "name": name})),
        Node::Add { file } => {
            edit(json!({"kind": "node", "action": "add", "content": read(&file)?}))
        }
        Node::Edit {
            name,
            file,
            read: of,
        } => edit(json!({
            "kind": "node", "action": "change", "name": name, "content": read(&file)?,
            "version": of.version,
        })),
        Node::Delete { name, read } => edit(json!({
            "kind": "node", "action": "delete", "name": name, "version": read.version,
        })),
    })
}

fn group(act: ProxyGroup) -> Asked {
    Ok(match act {
        ProxyGroup::List(of) => items(json!({"kind": "group", "profile": of.profile})),
        ProxyGroup::Show { name, of } => {
            item(json!({"kind": "group", "name": name, "profile": of.profile}))
        }
        ProxyGroup::Add {
            file,
            at,
            of,
            read: since,
        } => edit(json!({
            "kind": "group", "action": "add", "content": read(&file)?, "position": at,
            "profile": of.profile, "version": since.version,
        })),
        ProxyGroup::Edit {
            name,
            file,
            of,
            read: since,
        } => edit(json!({
            "kind": "group", "action": "change", "name": name, "content": read(&file)?,
            "profile": of.profile, "version": since.version,
        })),
        ProxyGroup::Delete { name, of, read } => edit(json!({
            "kind": "group", "action": "delete", "name": name, "profile": of.profile,
            "version": read.version,
        })),
    })
}

fn capture(act: Capture) -> Asks {
    let switch = |enabled| turn("asked.captures.switch", enabled, live::switched_capture);
    let read = "asked.captures.read";
    match act {
        Capture::List(of) => {
            let params = json!({
                "search": of.search, "host": of.host, "limit": of.lines, "before": of.before,
            });
            given("asked.captures.list", params, live::captures)
        }
        Capture::Show { id } => plain(read, json!({"id": id, "part": "summary"}), live::capture),
        Capture::Body { id, request, file } => {
            let part = if request { "request" } else { "response" };
            let params = json!({"id": id, "part": part, "base64": file.is_some()});
            Asks {
                output: Output::Bytes,
                file,
                ..plain(read, params, stored::content)
            }
        }
        Capture::On => switch(true),
        Capture::Off => switch(false),
    }
}

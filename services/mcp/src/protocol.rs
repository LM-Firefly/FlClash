//! The two revisions of the protocol, which nothing else here tells apart. In the one of 2026 a
//! request says of itself all that the other settles in a handshake.

use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use base64::Engine;
use hyper::{HeaderMap, StatusCode};
use serde_json::{json, Value as Json};

use crate::{Assistant, Client};

const MODERN: &str = "2026-07-28";
const FORMER: &str = "2025-11-25";

const VERSION_HEADER: &str = "MCP-Protocol-Version";
const METHOD_HEADER: &str = "Mcp-Method";
const NAME_HEADER: &str = "Mcp-Name";
pub(super) const SESSION: &str = "mcp-session-id";
const CLIENT: &str = "io.modelcontextprotocol/clientInfo";
const VERSION: &str = "io.modelcontextprotocol/protocolVersion";
const CAPABILITIES: &str = "io.modelcontextprotocol/clientCapabilities";
const SERVER: &str = "io.modelcontextprotocol/serverInfo";

const LONGEST_NAME: usize = 64;

const PARSE_ERROR: i32 = -32700;
const INVALID_REQUEST: i32 = -32600;
const METHOD_NOT_FOUND: i32 = -32601;
const INVALID_PARAMS: i32 = -32602;
const HEADER_MISMATCH: i32 = -32020;
const UNSUPPORTED_VERSION: i32 = -32022;

pub(super) struct Reply {
    pub status: StatusCode,
    pub body: Option<Json>,
    pub session: Option<String>,
}

/// Said by the client itself, so only to be shown.
fn client_name(info: &Json) -> Option<String> {
    let name = info["name"].as_str()?.trim().chars();
    Some(
        name.filter(|c| !c.is_control())
            .take(LONGEST_NAME)
            .collect(),
    )
}

/// Of a client of 2025, which names itself in the handshake alone, the session holds the name.
fn name_of(headers: &HeaderMap, params: &Json) -> String {
    let of_session = || {
        let session = URL_SAFE_NO_PAD.decode(headers.get(SESSION)?).ok()?;
        client_name(&json!({"name": String::from_utf8(session).ok()?}))
    };
    let named = client_name(&params["_meta"][CLIENT]);
    named.or_else(of_session).unwrap_or_default()
}

struct Refusal {
    status: StatusCode,
    error: Json,
}

fn refusal(status: StatusCode, code: i32, message: impl Into<String>) -> Refusal {
    let error = json!({"code": code, "message": message.into()});
    Refusal { status, error }
}

fn bad(code: i32, message: impl Into<String>) -> Refusal {
    refusal(StatusCode::BAD_REQUEST, code, message)
}

/// In the body of an answer: over HTTP the request itself was fine.
fn refused(code: i32, message: impl Into<String>) -> Refusal {
    refusal(StatusCode::OK, code, message)
}

fn unsupported(requested: &str) -> Refusal {
    let mut refusal = bad(UNSUPPORTED_VERSION, "Unsupported protocol version");
    refusal.error["data"] = json!({"supported": [MODERN, FORMER], "requested": requested});
    refusal
}

pub(super) async fn answer(
    headers: &HeaderMap,
    body: &[u8],
    client: Client,
    tools: &impl Assistant,
) -> Reply {
    let mut session = None;
    let (id, answered) = match serde_json::from_slice::<Json>(body) {
        Err(error) => (Json::Null, Err(bad(PARSE_ERROR, error.to_string()))),
        Ok(message) => {
            let id = message.get("id").cloned();
            let method = message["method"].as_str();
            let is_call = message["jsonrpc"] == "2.0" && method.is_some();
            match (id, method) {
                (None, Some(_)) if is_call => {
                    return Reply {
                        status: StatusCode::ACCEPTED,
                        body: None,
                        session,
                    }
                }
                (Some(id), Some(method)) if is_call && (id.is_string() || is_whole(&id)) => {
                    let params = &message["params"];
                    let answered = result(headers, method, params, client, tools).await;
                    if method == "initialize" && answered.is_ok() {
                        session = client_name(&params["clientInfo"])
                            .filter(|name| !name.is_empty())
                            .map(|name| URL_SAFE_NO_PAD.encode(name));
                    }
                    (id, answered)
                }
                _ => {
                    let why = "Not a JSON-RPC 2.0 request with an id";
                    (Json::Null, Err(bad(INVALID_REQUEST, why)))
                }
            }
        }
    };
    let (status, body) = match answered {
        Ok(result) => (
            StatusCode::OK,
            json!({"jsonrpc": "2.0", "id": id, "result": result}),
        ),
        Err(Refusal { status, error }) => {
            (status, json!({"jsonrpc": "2.0", "id": id, "error": error}))
        }
    };
    Reply {
        status,
        body: Some(body),
        session,
    }
}

fn is_whole(id: &Json) -> bool {
    id.is_i64() || id.is_u64()
}

async fn result<T: Assistant>(
    headers: &HeaderMap,
    method: &str,
    params: &Json,
    mut client: Client,
    tools: &T,
) -> Result<Json, Refusal> {
    let version = headers
        .get(VERSION_HEADER)
        .and_then(|value| value.to_str().ok());
    let is_modern = !params["_meta"][VERSION].is_null()
        || version == Some(MODERN)
        || method == "server/discover";
    if is_modern {
        check(headers, method, params)?;
    } else if let Some(version) = version.filter(|version| *version != FORMER) {
        return Err(unsupported(version));
    }
    let server = json!({"name": "FlClash", "version": tools.version()});
    let mut result = match method {
        "server/discover" => json!({
            "supportedVersions": [MODERN, FORMER],
            "capabilities": {"tools": {}},
            "instructions": T::INSTRUCTIONS,
        }),
        // Whichever revision is asked for: the client goes, or takes this one.
        "initialize" if !is_modern => json!({
            "protocolVersion": FORMER,
            "capabilities": {"tools": {}},
            "serverInfo": server,
            "instructions": T::INSTRUCTIONS,
        }),
        "ping" if !is_modern => json!({}),
        "tools/list" if params["cursor"].is_null() => json!({"tools": tools.listed()}),
        "tools/list" => return Err(refused(INVALID_PARAMS, "Invalid cursor")),
        "tools/call" => {
            client.name = name_of(headers, params);
            call(params, client, tools).await?
        }
        _ => {
            // For a client of 2025 a 404 would end the session.
            let status = match is_modern {
                true => StatusCode::NOT_FOUND,
                false => StatusCode::OK,
            };
            let why = format!("Method not found: {method}");
            return Err(refusal(status, METHOD_NOT_FOUND, why));
        }
    };
    if is_modern {
        result["resultType"] = "complete".into();
        result["_meta"] = json!({SERVER: server});
        if method != "tools/call" {
            result["ttlMs"] = 0.into();
            result["cacheScope"] = "private".into();
        }
    }
    Ok(result)
}

async fn call(params: &Json, client: Client, tools: &impl Assistant) -> Result<Json, Refusal> {
    let name = params["name"].as_str();
    let name = name.ok_or_else(|| refused(INVALID_PARAMS, "No tool is named"))?;
    let called = tools.call(name, &params["arguments"], client).await;
    let called = called.ok_or_else(|| refused(INVALID_PARAMS, format!("Unknown tool: {name}")))?;
    let (texts, is_error) = match called {
        Ok(texts) => (texts, false),
        Err(why) => (vec![why], true),
    };
    let content = texts.into_iter();
    let content: Vec<_> = content
        .map(|text| json!({"type": "text", "text": text}))
        .collect();
    Ok(json!({"content": content, "isError": is_error}))
}

/// What a request of 2026 says of itself, which its headers have to repeat.
fn check(headers: &HeaderMap, method: &str, params: &Json) -> Result<(), Refusal> {
    let meta = &params["_meta"];
    let version = meta[VERSION].as_str().ok_or_else(|| {
        let why = format!("_meta needs {VERSION}");
        bad(INVALID_PARAMS, why)
    })?;
    matches(headers, VERSION_HEADER, version)?;
    if version != MODERN {
        return Err(unsupported(version));
    }
    if !meta[CAPABILITIES].is_object() {
        let why = format!("_meta needs {CAPABILITIES}");
        return Err(bad(INVALID_PARAMS, why));
    }
    matches(headers, METHOD_HEADER, method)?;
    if method == "tools/call" {
        matches(
            headers,
            NAME_HEADER,
            params["name"].as_str().unwrap_or_default(),
        )?;
    }
    Ok(())
}

fn matches(headers: &HeaderMap, name: &str, expected: &str) -> Result<(), Refusal> {
    let value = headers.get(name).and_then(|value| value.to_str().ok());
    let value = value.ok_or_else(|| {
        let why = format!("Header mismatch: {name} is missing or cannot be read");
        bad(HEADER_MISMATCH, why)
    })?;
    let encoded = value.strip_prefix("=?base64?");
    let encoded = encoded.and_then(|rest| rest.strip_suffix("?="));
    let decoded = encoded.and_then(|encoded| STANDARD.decode(encoded).ok());
    if value == expected || decoded.is_some_and(|decoded| decoded == expected.as_bytes()) {
        return Ok(());
    }
    let why = format!(
        "Header mismatch: {name} header value '{value}' does not match body value '{expected}'"
    );
    Err(bad(HEADER_MISMATCH, why))
}

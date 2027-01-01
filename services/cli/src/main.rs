//! `flc`, which asks the host of FlClash and prints what it answers. It reads no
//! data of the app and decides nothing.

mod args;
mod commands;
mod hints;
mod host;
mod show;
mod start;
#[cfg(test)]
mod tests;

use std::env;
use std::ffi::OsString;
use std::fs::{remove_file, OpenOptions};
use std::io::{stderr, stdout, IsTerminal, Write};
use std::path::Path;
use std::process::ExitCode;

use base64::prelude::{Engine, BASE64_STANDARD};
use clap::Parser;
use serde_json::{json, Value as Json};

use args::{Args, Command};
use commands::{asks, Asks, STATUS};
use host::{Host, Place};

const FAILED: u8 = 1;
const USAGE: u8 = 2;
const NOT_RUNNING: u8 = 3;
const NOT_AUTHORIZED: u8 = 4;

/// How the text is written where no terminal reads it.
#[derive(Clone, Copy, PartialEq)]
enum Output {
    Shown,
    /// To be the same in a file, but for the end of its last line.
    Verbatim,
    /// To the byte.
    Bytes,
}

struct Done {
    json: Json,
    text: String,
    /// For the user, and in no way part of what was asked for.
    note: Option<String>,
    output: Output,
    exit: u8,
}

struct Failure {
    exit: u8,
    code: String,
    message: String,
}

impl Done {
    fn new(json: Json, text: String) -> Self {
        Done {
            json,
            text,
            note: None,
            output: Output::Shown,
            exit: 0,
        }
    }

    /// What was asked for is there, but for what `error` says.
    fn partly(mut json: Json, text: String, exit: u8, error: Json) -> Self {
        let note = error["message"].as_str().map(str::to_owned);
        json["error"] = error;
        Done {
            note,
            exit,
            ..Done::new(json, text)
        }
    }
}

impl Failure {
    fn new(exit: u8, code: &str, message: impl Into<String>) -> Self {
        Failure {
            exit,
            code: code.into(),
            message: message.into(),
        }
    }

    fn failed(code: &str, message: impl Into<String>) -> Self {
        Failure::new(FAILED, code, message)
    }

    fn not_running() -> Self {
        let message = "FlClash is not running. Start it with: flc start";
        Failure::new(NOT_RUNNING, "not_running", message)
    }

    /// Why no host of this user's is there.
    fn absent(place: &Place) -> Self {
        if place.launch().is_some() {
            return Failure::not_running();
        }
        let message = match env::var_os("SUDO_USER") {
            Some(_) => "Root never opened FlClash here. Run this without sudo.",
            None => "FlClash was never opened here. Open the app once, then use flc.",
        };
        Failure::new(NOT_RUNNING, "never_opened", message)
    }

    fn gone() -> Self {
        Failure::failed("gone", "FlClash quit before it answered.")
    }

    /// From a `code` and a `message` the host tells, where it does.
    fn why(why: &Json, otherwise: &str) -> Self {
        let code = why["code"].as_str().unwrap_or("not_started");
        Failure::failed(code, why["message"].as_str().unwrap_or(otherwise))
    }

    /// From the error of a call.
    fn of(method: &str, params: &Json, error: &Json) -> Self {
        let data = &error["data"];
        let code = [&data["reason"], &data["state"], &data["kind"]];
        let code = code.iter().find_map(|code| code.as_str());
        let code = code.unwrap_or("internal");
        let message = match code {
            "unsupported" => "The FlClash that runs is of another version. \
                 Quit it, open it again, then try once more."
                .into(),
            _ => {
                let mut message = show::error(error);
                if let Some(hint) = hints::hint(method, params, code, error) {
                    message += &format!("\n{hint}");
                }
                message
            }
        };
        Failure::failed(code, message)
    }
}

impl From<std::io::Error> for Failure {
    fn from(error: std::io::Error) -> Self {
        Failure::failed("unreachable", format!("FlClash cannot be reached: {error}"))
    }
}

async fn run(command: Command, as_json: bool, place: &Place) -> Result<Done, Failure> {
    match command {
        Command::Start => start::start(place).await,
        Command::Stop => start::stop(place).await,
        Command::Quit => start::quit(place).await,
        Command::Call(call) => ask(place, asks(call)?, as_json).await,
    }
}

async fn ask(place: &Place, asks: Asks, as_json: bool) -> Result<Done, Failure> {
    let Asks { method, params, .. } = asks;
    let mut host = match Host::enter(place).await? {
        Some(host) => host,
        None if method == STATUS => {
            let absent = Failure::absent(place);
            return Ok(Done {
                note: Some(absent.message),
                exit: absent.exit,
                ..Done::new(json!({"running": false}), String::new())
            });
        }
        None => return Err(Failure::absent(place)),
    };
    if let Some(wait) = asks.wait.filter(|_| stderr().is_terminal() && !as_json) {
        eprintln!("{wait}");
    }
    let answer = host.call(method, params).await?;
    let answer = (asks.shape)(answer);
    if asks.output == Output::Bytes {
        return body(answer, asks.file.as_deref(), as_json);
    }
    let text = (asks.text)(&answer);
    let note = show::note(&answer);
    let done = match show::failed(method, &answer) {
        Some(error) => Done::partly(answer, text, FAILED, error),
        None => Done::new(answer, text),
    };
    let notes: Vec<_> = done.note.into_iter().chain(note).collect();
    Ok(Done {
        note: (!notes.is_empty()).then(|| notes.join("\n")),
        output: asks.output,
        ..done
    })
}

fn body(mut answer: Json, file: Option<&Path>, as_json: bool) -> Result<Done, Failure> {
    let is_cut = answer["cut_by_capture"] == true;
    let note = is_cut.then(|| "The capture holds only the start of it.".to_owned());
    let Some(file) = file else {
        if answer["binary"] == true && !as_json {
            let message = "The body is no text. Write it to a file with: -o FILE";
            return Err(Failure::failed("binary", message));
        }
        let text = show::stored::content(&answer);
        return Ok(Done {
            note,
            output: Output::Bytes,
            ..Done::new(answer, text)
        });
    };
    let text = answer.as_object_mut().and_then(|all| all.remove("text"));
    let text = text.as_ref().and_then(Json::as_str).unwrap_or_default();
    let bytes = BASE64_STANDARD.decode(text);
    let bytes = bytes.map_err(|error| Failure::failed("internal", error.to_string()))?;
    let name = file.display();
    let unwritten = |error| Failure::failed("unwritten", format!("{name}: {error}"));
    let new = OpenOptions::new().write(true).create_new(true).open(file);
    new.map_err(unwritten)?.write_all(&bytes).map_err(|error| {
        let _ = remove_file(file);
        unwritten(error)
    })?;
    let said = format!("Wrote {} bytes to {name}.", bytes.len());
    answer["file"] = name.to_string().into();
    Ok(Done {
        note,
        ..Done::new(answer, said)
    })
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    let given = env::args_os().collect::<Vec<_>>();
    let Args { json, command } = match Args::try_parse_from(&given) {
        Ok(args) => args,
        Err(error) => return written_wrong(&error, &given),
    };
    let done = match Place::own() {
        Ok(place) => run(command, json, &place).await,
        Err(error) => Err(Failure::failed("misplaced", error.to_string())),
    };
    let done = done.unwrap_or_else(|failure| {
        let error = json!({"code": failure.code, "message": failure.message});
        Done::partly(json!({}), String::new(), failure.exit, error)
    });
    let exit = done.exit;
    print(done, json);
    exit.into()
}

/// Help and the version are what was asked for, and go out as they are.
fn written_wrong(error: &clap::Error, given: &[OsString]) -> ExitCode {
    let options = given.iter().take_while(|word| *word != "--");
    let as_json = options.into_iter().any(|word| word == "--json");
    if !as_json || !error.use_stderr() {
        let _ = error.print();
        return u8::try_from(error.exit_code()).unwrap_or(USAGE).into();
    }
    let message = error.render().to_string();
    let message = message.trim().trim_start_matches("error: ");
    println!(
        "{}",
        show::json(&json!({"error": {"code": "usage", "message": message}}))
    );
    USAGE.into()
}

fn print(done: Done, as_json: bool) {
    let mut out = stdout();
    let text = printed(&done, as_json, out.is_terminal());
    // Whoever reads it may have read enough.
    let _ = out.write_all(text.as_bytes()).and_then(|()| out.flush());
    if let (false, Some(note)) = (as_json, done.note) {
        eprintln!("{}", show::harmless(&note));
    }
}

/// What a pipe is given may end up in a terminal too.
fn printed(done: &Done, as_json: bool, to_terminal: bool) -> String {
    let is_raw = !as_json && !to_terminal;
    let mut text = match (as_json, done.output) {
        (true, _) => show::json(&done.json),
        (false, Output::Verbatim | Output::Bytes) if is_raw => done.text.clone(),
        (false, _) => show::harmless(&done.text),
    };
    let is_exact = is_raw && done.output == Output::Bytes;
    if !is_exact && !text.is_empty() && !text.ends_with('\n') {
        text.push('\n');
    }
    text
}

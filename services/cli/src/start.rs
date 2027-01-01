use std::future::Future;
use std::io::{stdin, IsTerminal};
use std::time::Duration;

use door::resident::{ask_to_quit, Door};
use serde_json::{json, Value as Json};
use tokio::time::{sleep, timeout, Instant};

use crate::host::{Host, Place};
use crate::{show, Done, Failure, FAILED, NOT_AUTHORIZED};

pub const START: &str = "run.start";
pub const STOP: &str = "run.stop";
const CLOSE: &str = "asked.connections.close";
const WITHIN: Duration = Duration::from_secs(30);
const ASKED_EVERY: Duration = Duration::from_millis(250);

/// What is left of the time for all but waiting for the user.
struct Budget(Duration);

impl Budget {
    async fn spend<T>(&mut self, work: impl Future<Output = T>) -> Result<T, Failure> {
        let since = Instant::now();
        let done = timeout(self.0, work).await;
        self.0 = self.0.saturating_sub(since.elapsed());
        done.map_err(|_| Failure::failed("timeout", "FlClash did not get done within 30 seconds."))
    }
}

pub async fn start(place: &Place) -> Result<Done, Failure> {
    let mut budget = Budget(WITHIN);
    let mut host = budget.spend(Host::enter_or_start(place)).await??;
    budget.spend(host.watch()).await??;
    let mut status = budget.spend(host.call("query.status", json!({}))).await??;
    if status["settled"] == true && status["running"] == true {
        let text = format!("Already running.\n{}", show::status(&status));
        return Ok(Done::new(status, text));
    }
    let start = host.call(START, json!({"quiet": true}));
    budget.spend(start).await??;
    let mut has_told = false;
    loop {
        status = budget.spend(host.call("query.status", json!({}))).await??;
        if status["settled"] == true {
            return match status["running"] == true {
                true => Ok(ended(status)),
                false => Err(Failure::why(&status["error"], "FlClash did not start.")),
            };
        }
        if let Some(number) = host.question.take() {
            has_told = true;
            let answer = json!({"number": number, "password": ask_password()});
            // It may have been given up by now, which the status tells.
            let _ = budget.spend(host.call("run.password", answer)).await?;
        } else if status["tun"] != "pending" {
            budget.spend(sleep(ASKED_EVERY)).await?;
        } else {
            if !has_told {
                has_told = true;
                eprintln!(
                    "Waiting for TUN to be authorized, maybe on this computer's screen. \
                     Press Ctrl+C to stop waiting."
                );
            }
            sleep(ASKED_EVERY).await;
        }
    }
}

pub async fn stop(place: &Place) -> Result<Done, Failure> {
    let mut budget = Budget(WITHIN);
    let Some(mut host) = budget.spend(Host::enter(place)).await?? else {
        return Ok(Done::new(
            json!({"running": false}),
            "Already stopped.".into(),
        ));
    };
    budget.spend(host.call(STOP, json!({}))).await??;
    loop {
        let status = budget.spend(host.call("query.status", json!({}))).await??;
        if status["settled"] != true {
            budget.spend(sleep(ASKED_EVERY)).await?;
        } else if status["running"] == true {
            let message = "FlClash did not stop and is still running.";
            return Err(Failure::failed("not_stopped", message));
        } else {
            let close = host.call(CLOSE, json!({"all": true}));
            return Ok(match budget.spend(close).await? {
                Err(error) if error.code != "unavailable" => {
                    let message = format!("Stopped, but connections stay open: {}", error.message);
                    let error = json!({"code": error.code, "message": message});
                    Done::partly(status, String::new(), FAILED, error)
                }
                // Without a Core there are none.
                _ => Done::new(status, "Stopped.".into()),
            });
        }
    }
}

pub async fn quit(place: &Place) -> Result<Done, Failure> {
    let there = match Host::enter(place).await? {
        Some(_) => Door::find(&place.programs, place.data.as_deref()),
        None => None,
    };
    let said = match there {
        Some((door, at)) => ask_to_quit(&at, &door).await.map(|_| "FlClash has quit.")?,
        None => "FlClash is not running.",
    };
    Ok(Done::new(json!({"running": false}), said.into()))
}

fn ended(status: Json) -> Done {
    if let Some(why) = status["error"]["message"].as_str() {
        let message = format!("Started, but not with this config: {why}");
        let error = json!({"code": status["error"]["code"], "message": message});
        return Done::partly(status, String::new(), FAILED, error);
    }
    if status["tun"] != "failed" {
        let text = format!("Started.\n{}", show::status(&status));
        return Done::new(status, text);
    }
    let why = &status["tun_error"];
    let code = why["code"].as_str().unwrap_or_default();
    // macOS shows no dialog for a host that was started over SSH.
    let is_macos_over_ssh =
        cfg!(target_os = "macos") && std::env::var_os("SSH_CONNECTION").is_some();
    let reason = match code {
        "not_authorized" if std::env::var_os("APPIMAGE").is_some() => {
            "an AppImage cannot use TUN, so install the deb or the rpm instead"
        }
        "not_authorized" if !stdin().is_terminal() || is_macos_over_ssh => {
            "it was not authorized, so turn on TUN at this computer once first"
        }
        "not_authorized" => "it was not authorized",
        "not_own_data" => "the data directory of FlClash belongs to another user",
        "damaged_install" => "the installation of FlClash is damaged",
        _ => why["message"].as_str().unwrap_or(code),
    };
    let message = format!("Started, but TUN is off: {reason}.");
    let exit = match code {
        "not_authorized" | "not_own_data" | "damaged_install" => NOT_AUTHORIZED,
        _ => FAILED,
    };
    let error = json!({"code": code, "message": message});
    Done::partly(status, String::new(), exit, error)
}

/// None has the host go on without, as where nobody is there to ask.
#[cfg(target_os = "linux")]
fn ask_password() -> Option<String> {
    if !stdin().is_terminal() {
        return None;
    }
    rpassword::prompt_password("TUN needs your password for sudo: ").ok()
}

#[cfg(not(target_os = "linux"))]
fn ask_password() -> Option<String> {
    None
}

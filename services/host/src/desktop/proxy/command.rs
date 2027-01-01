use super::ProxyCommand;
use crate::desktop::platform::{Output, Platform};

impl ProxyCommand {
    pub fn new<I, S>(program: &str, args: I) -> Self
    where
        I: IntoIterator<Item = S>,
        S: Into<String>,
    {
        Self {
            program: program.to_owned(),
            args: args.into_iter().map(Into::into).collect(),
            optional: false,
        }
    }
}

#[derive(Debug)]
pub struct Refusal {
    #[cfg_attr(not(target_os = "macos"), allow(dead_code))]
    pub code: Option<i32>,
    pub message: String,
}

/// In order, until one that is not optional fails.
#[cfg(any(target_os = "linux", test))]
pub async fn run_until_failure(
    platform: &impl Platform,
    commands: Vec<ProxyCommand>,
) -> Result<(), String> {
    for command in commands {
        let ran = run_whole(platform, &command).await;
        if !command.optional {
            ran?;
        }
    }
    Ok(())
}

/// Tells every failure.
#[cfg(any(target_os = "linux", test))]
pub async fn run_every(
    platform: &impl Platform,
    commands: Vec<ProxyCommand>,
) -> Result<(), String> {
    let mut failures = vec![];
    for command in commands {
        if let (Err(failure), false) = (run_whole(platform, &command).await, command.optional) {
            failures.push(failure);
        }
    }
    match failures.is_empty() {
        true => Ok(()),
        false => Err(failures.join("; ")),
    }
}

pub async fn run(
    platform: &impl Platform,
    command: &ProxyCommand,
    shown: &str,
) -> Result<(), Refusal> {
    let refusal = |code, message| Refusal { code, message };
    let arguments: Vec<_> = command.args.iter().map(String::as_str).collect();
    let ran = platform.run(&command.program, &arguments, None).await;
    let output = ran.map_err(|error| refusal(None, format!("{shown} could not start: {error}")))?;
    let code = match (output.code, output.signal) {
        (Some(0), _) => return Ok(()),
        (Some(code), _) => code,
        (None, Some(signal)) => -signal,
        (None, None) => {
            platform.log(&format!("{shown} ran, and its exit code was lost"));
            return Ok(());
        }
    };
    Err(refusal(output.code, exited(shown, code, &output)))
}

/// What it tells, or nothing and why in the log.
pub async fn read(platform: &impl Platform, program: &str, arguments: &[&str]) -> String {
    // The other arguments may name what is the user's own.
    let shown = format!("{program} {}", arguments[0]);
    let why = match platform.run(program, arguments, None).await {
        Ok(output) if output.code == Some(0) => return output.stdout,
        Ok(output) => {
            let code = output.code.or(output.signal).unwrap_or_default();
            exited(&shown, code, &output)
        }
        Err(error) => format!("{shown} could not start: {error}"),
    };
    platform.log(&why);
    String::new()
}

pub fn exited(shown: &str, code: i32, output: &Output) -> String {
    let said = match (output.stderr.trim(), output.stdout.trim()) {
        ("", "") => String::new(),
        // networksetup explains itself there.
        ("", stdout) => format!(": {stdout}"),
        (stderr, _) => format!(": {stderr}"),
    };
    format!("{shown} exited with {code}{said}")
}

#[cfg(any(target_os = "linux", test))]
async fn run_whole(platform: &impl Platform, command: &ProxyCommand) -> Result<(), String> {
    let words = [std::slice::from_ref(&command.program), &command.args].concat();
    let ran = run(platform, command, &words.join(" ")).await;
    ran.map_err(|refusal| refusal.message)
}

#[cfg(test)]
mod tests {
    use concord_common::sync::lock;

    use super::{run_every, run_until_failure, ProxyCommand};
    use crate::desktop::tests::Fake;

    fn command(line: &str, optional: bool) -> ProxyCommand {
        let mut words = line.split(' ');
        ProxyCommand {
            optional,
            ..ProxyCommand::new(words.next().unwrap(), words)
        }
    }

    fn three() -> Vec<ProxyCommand> {
        let commands = ["set a", "tell b", "set c"];
        commands.map(|line| command(line, line == "tell b")).into()
    }

    #[tokio::test]
    async fn a_start_stops_at_the_first_failure_and_tells_a_lost_code_apart() {
        for (code, signal, fails) in [
            (Some(0), None, None),
            (Some(3), None, Some("set a exited with 3: bad key")),
            (None, Some(9), Some("set a exited with -9: bad key")),
            (None, None, None),
        ] {
            let fake = Fake::default().ends("set a", code, signal);
            let fake = fake
                .ends("tell b", Some(1), None)
                .ends("set c", Some(0), None);
            let ran = run_until_failure(&fake, three()).await;
            assert_eq!(ran.err().as_deref(), fails);
            let ran = lock(&fake.ran).len();
            assert_eq!(ran, if fails.is_some() { 1 } else { 3 });
            let is_lost = code.is_none() && signal.is_none();
            assert_eq!(lock(&fake.logged).len(), usize::from(is_lost));
        }
    }

    #[tokio::test]
    async fn a_clear_runs_every_command_and_tells_each_failure() {
        let fake = Fake::default()
            .ends("set a", Some(1), None)
            .ends("tell b", Some(1), None);
        let failed = run_every(&fake, three()).await.unwrap_err();
        let (first, second) = failed.split_once("; ").unwrap();
        assert_eq!(first, "set a exited with 1: bad key");
        assert!(second.starts_with("set c could not start: "), "{second}");
        assert_eq!(*lock(&fake.ran), ["set a", "tell b", "set c"]);
    }
}

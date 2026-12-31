use std::path::PathBuf;

use clap::builder::RangedI64ValueParser;
use clap::{Args as Group, Parser, Subcommand, ValueEnum};

const HELP: &str = "\
Examples:
  flc status --json
  flc proxy use \"HK 01\"
  flc rule match https://example.com
  flc rule add DOMAIN-SUFFIX,example.com,DIRECT
  flc profile show | flc profile edit --file -

Without a subcommand, or with list, a command lists what there is: flc profile, flc profile list.

Changed only in FlClash itself, under Tools: HTTPS decryption and its certificate, the settings for
AI assistants, and FlClash's own passwords (General, and Backup and restore).

Exit codes:
  0  Done
  1  Failed, or started without TUN or the current config. With --json, error.code says why
  2  The command is written wrong
  3  FlClash is not running, or was never opened
  4  Started without TUN: no permission, another user's data, or a damaged install

Run it as the user FlClash runs as, without sudo.";

/// Control FlClash from a terminal
#[derive(Parser)]
#[command(
    name = "flc",
    version = env!("FLC_VERSION"),
    arg_required_else_help = true,
    after_help = HELP
)]
pub struct Args {
    /// Print one JSON object
    #[arg(long, global = true)]
    pub json: bool,
    #[command(subcommand)]
    pub command: Command,
}

#[derive(Subcommand)]
pub enum Command {
    /// Start the proxy, and FlClash if it is not there
    #[command(display_order = 1)]
    Start,
    /// Stop the proxy and close its connections, which ends an SSH session that goes through it
    #[command(display_order = 2)]
    Stop,
    /// Quit FlClash with its window, which stops the proxy too
    #[command(display_order = 3)]
    Quit,
    #[command(flatten)]
    Call(Call),
}

/// What one call of the host does.
#[derive(Subcommand)]
pub enum Call {
    /// Show whether FlClash runs, and with what
    #[command(display_order = 0)]
    Status,
    /// Show the mode, or switch it
    Mode { mode: Option<Mode> },
    /// Show whether TUN is on, or turn it on or off
    ///
    /// The permission it needs is given only in FlClash itself, once: Tools > Network > TUN.
    Tun { to: Option<Turn> },
    /// Show whether the system sends its traffic to FlClash, or turn that on or off
    SystemProxy { to: Option<Turn> },
    /// List the profiles, or act on one
    Profile {
        #[command(subcommand)]
        act: Option<Profile>,
    },
    /// List the proxies by group, or act on one
    #[command(alias = "proxies")]
    Proxy {
        #[command(subcommand)]
        act: Option<Proxy>,
    },
    /// List the rules, search them, or find the one for an address
    #[command(args_conflicts_with_subcommands = true)]
    Rule {
        #[command(subcommand)]
        act: Option<Rule>,
        /// How many
        #[arg(short = 'n', value_name = "N", default_value_t = LINES)]
        lines: u32,
    },
    /// List the modules, or act on one
    Module {
        #[command(subcommand)]
        act: Option<Module>,
    },
    /// List the scripts, or act on one
    Script {
        #[command(subcommand)]
        act: Option<Script>,
    },
    /// List your own nodes, or act on one
    Node {
        #[command(subcommand)]
        act: Option<Node>,
    },
    /// List the proxy groups, or add, change and delete those of a custom profile
    ///
    /// To have a group use another proxy, write: flc proxy use. The groups of a subscription or of
    /// a file come from its config, and a script can change them: flc script.
    #[command(args_conflicts_with_subcommands = true)]
    Group {
        #[command(subcommand)]
        act: Option<ProxyGroup>,
        #[command(flatten)]
        of: Whose,
    },
    /// List the open connections, or close some
    #[command(args_conflicts_with_subcommands = true)]
    Connections {
        #[command(subcommand)]
        act: Option<Connections>,
        #[command(flatten)]
        of: Listed,
    },
    /// List the latest requests, closed ones too
    Requests(Listed),
    /// List the latest DNS queries, look a name up, or clear the cache
    #[command(args_conflicts_with_subcommands = true)]
    Dns {
        #[command(subcommand)]
        act: Option<Dns>,
        #[command(flatten)]
        of: Listed,
    },
    /// List the HTTP captured, read it, or turn the capture on or off
    #[command(args_conflicts_with_subcommands = true)]
    Capture {
        #[command(subcommand)]
        act: Option<Capture>,
        #[command(flatten)]
        of: Captured,
    },
    /// Show the address traffic leaves by
    Ip {
        /// Through this proxy
        #[arg(long, value_name = "NAME")]
        node: Option<String>,
        /// The group to look for it in
        #[arg(long, value_name = "NAME", requires = "node")]
        group: Option<String>,
    },
    /// Show the state of Tailscale
    Tailscale,
    /// Show how much was used
    Traffic {
        /// Only today, which is the default
        #[arg(long, conflicts_with = "days")]
        today: bool,
        /// The last days, today included
        #[arg(long, value_name = "N", default_value_t = 1, value_parser = clap::value_parser!(u32).range(1..))]
        days: u32,
        /// Rank what used it
        #[arg(long)]
        by: Option<Dimension>,
    },
    /// Print the log, which names the sites visited, or have it hold the lines of the core or not
    #[command(args_conflicts_with_subcommands = true)]
    Logs {
        #[command(subcommand)]
        act: Option<Logs>,
        #[command(flatten)]
        of: Listed,
    },
}

const LINES: u32 = 100;

#[derive(Subcommand)]
pub enum Profile {
    #[command(hide = true)]
    List,
    /// Switch to a profile
    Use {
        /// Its name, a part of it, or its id
        name: String,
    },
    /// Update a profile, or all of them
    Update { name: Option<String> },
    /// Print the config of a profile, the current one by default, with its passwords and keys
    Show { name: Option<String> },
    /// Show what a profile uses, the current one by default, with its id and versions
    Info { name: Option<String> },
    /// Add a profile from a link or a file
    Add {
        #[arg(required_unless_present = "file", conflicts_with = "file")]
        url: Option<String>,
        /// A config, or - for stdin
        #[arg(long)]
        file: Option<PathBuf>,
        /// What to call it, by default as the server or the file does
        #[arg(long)]
        name: Option<String>,
    },
    /// Create a custom profile, empty until you give it groups and rules
    Create { name: String },
    /// Change the config of a profile, the current one by default
    Edit {
        name: Option<String>,
        /// The new config, or - for stdin
        #[arg(long)]
        file: PathBuf,
        /// Replace only this text, which it has to have once
        #[arg(long, value_name = "TEXT")]
        old: Option<String>,
        /// Keep updates by themselves from replacing it
        #[arg(long)]
        stop_auto_update: bool,
        #[command(flatten)]
        read: Read,
    },
    /// Rename a profile
    Rename {
        name: String,
        new: String,
        #[command(flatten)]
        read: Read,
    },
    /// Delete a profile with its rules and groups
    Delete {
        name: String,
        #[command(flatten)]
        read: Read,
    },
}

#[derive(Clone, Copy, PartialEq, ValueEnum)]
pub enum Turn {
    On,
    Off,
}

#[derive(Subcommand)]
pub enum Logs {
    /// Log the lines of the core too
    On,
    /// Log only the lines of FlClash itself
    Off,
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Mode {
    Rule,
    Global,
    Direct,
}

/// For a script, which knows what it read.
#[derive(Group)]
pub struct Read {
    /// Fail if it changed since this version, which --json shows
    #[arg(long, value_name = "V")]
    pub version: Option<String>,
}

#[derive(Group)]
pub struct Whose {
    /// Of this profile, the current one by default
    #[arg(long, value_name = "NAME")]
    pub profile: Option<String>,
}

#[derive(Group)]
pub struct Scope {
    /// The rules for all profiles
    #[arg(long, conflicts_with = "profile")]
    pub global: bool,
    #[command(flatten)]
    pub of: Whose,
}

#[derive(Subcommand)]
pub enum Proxy {
    #[command(hide = true)]
    List,
    /// Switch a group to a proxy
    Use {
        /// Its name, or a part of it
        name: String,
        /// The group to switch, by default the first that has the proxy
        #[arg(long, value_name = "NAME")]
        group: Option<String>,
    },
    /// Test the delay of a proxy, or of all
    ///
    /// Each group may test at an address of its own, so one proxy can have another delay in
    /// another group. It fails only where not one proxy answers.
    Test {
        name: Option<String>,
        /// Only in this group
        #[arg(long, value_name = "NAME")]
        group: Option<String>,
    },
}

#[derive(Subcommand)]
pub enum Rule {
    #[command(hide = true)]
    List {
        #[arg(short = 'n', value_name = "N", default_value_t = LINES)]
        lines: u32,
    },
    /// List the rules that contain a text
    Search {
        text: String,
        #[arg(short = 'n', value_name = "N", default_value_t = LINES)]
        lines: u32,
    },
    /// Find the rule an address would match
    Match {
        /// A domain, an IP address or a URL
        address: String,
    },
    /// List the rules you added to a profile, or to all, by the number to change them by
    Added {
        /// The rules for all profiles, and whether the profile leaves them out
        #[arg(long)]
        global: bool,
        #[command(flatten)]
        of: Whose,
        #[command(flatten)]
        listed: Listed,
    },
    /// Add a rule
    Add {
        /// Such as DOMAIN-SUFFIX,example.com,DIRECT
        rule: String,
        /// Where it will stand, first by default
        #[arg(long, value_name = "N", value_parser = place())]
        at: Option<u32>,
        #[command(flatten)]
        scope: Scope,
        #[command(flatten)]
        read: Read,
    },
    /// Change an added rule
    Change {
        /// Its number, as flc rule added shows it
        #[arg(value_name = "N", value_parser = place())]
        position: u32,
        rule: String,
        #[command(flatten)]
        scope: Scope,
        #[command(flatten)]
        read: Read,
    },
    /// Move an added rule
    Move {
        /// Its number, as flc rule added shows it
        #[arg(value_name = "N", value_parser = place())]
        position: u32,
        #[arg(long, value_name = "N", value_parser = place())]
        to: u32,
        #[command(flatten)]
        scope: Scope,
        #[command(flatten)]
        read: Read,
    },
    /// Delete an added rule
    Delete {
        /// Its number, as flc rule added shows it
        #[arg(value_name = "N", value_parser = place())]
        position: u32,
        #[command(flatten)]
        scope: Scope,
        #[command(flatten)]
        read: Read,
    },
    /// Turn a global rule off for one profile
    ///
    /// A rule added to the profile itself has no switch: delete it instead.
    Off(SwitchedRule),
    /// Turn a global rule on again for one profile
    On(SwitchedRule),
    /// Update a rule set, or all of them
    Update { name: Option<String> },
    /// List the rule sets, or add one
    Sets {
        #[command(subcommand)]
        act: Option<RuleSets>,
    },
}

#[derive(Subcommand)]
pub enum RuleSets {
    #[command(hide = true)]
    List,
    /// Add a rule set and download it, for rules such as RULE-SET,NAME,DIRECT
    Add {
        name: String,
        url: String,
        /// What it holds: domains, IP ranges, or whole rules without a target
        #[arg(long)]
        behavior: Behavior,
        /// How it is written
        #[arg(long)]
        format: Format,
    },
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Behavior {
    Domain,
    Ipcidr,
    Classical,
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Format {
    Yaml,
    Text,
    Mrs,
}

/// As it is written on the command line.
pub fn word(of: impl ValueEnum) -> String {
    let word = of.to_possible_value();
    word.map_or_else(String::new, |word| word.get_name().to_owned())
}

#[derive(Group)]
pub struct SwitchedRule {
    /// Its number, as flc rule added --global shows it
    #[arg(value_name = "N", value_parser = place())]
    pub position: u32,
    #[command(flatten)]
    pub of: Whose,
    #[command(flatten)]
    pub read: Read,
}

#[derive(Subcommand)]
pub enum Module {
    #[command(hide = true)]
    List,
    /// Print a module as it is stored
    Show { name: String },
    /// Add a module
    Add {
        /// Its text, or - for stdin
        file: PathBuf,
        /// Turn it on
        #[arg(long)]
        on: bool,
    },
    /// Change a module, its arguments or both
    Edit {
        name: String,
        /// Its new text, or - for stdin
        #[arg(long, required_unless_present_any = ["set", "reset"])]
        file: Option<PathBuf>,
        /// Give an argument a value
        #[arg(long, value_name = "KEY=VALUE", value_parser = pair)]
        set: Vec<(String, String)>,
        /// Put the default of an argument back
        #[arg(long, value_name = "KEY")]
        reset: Vec<String>,
        #[command(flatten)]
        read: Read,
    },
    /// Turn a module on
    On(OneModule),
    /// Turn a module off
    Off(OneModule),
    /// Delete a module
    Delete(OneModule),
}

#[derive(Group)]
pub struct OneModule {
    pub name: String,
    #[command(flatten)]
    pub read: Read,
}

fn place() -> RangedI64ValueParser<u32> {
    clap::value_parser!(u32).range(1..)
}

fn pair(given: &str) -> Result<(String, String), String> {
    let (key, value) = given.split_once('=').ok_or("write it as KEY=VALUE")?;
    Ok((key.into(), value.into()))
}

#[derive(Subcommand)]
pub enum Script {
    #[command(hide = true)]
    List,
    /// Print a script
    Show { name: String },
    /// Add a script
    Add {
        name: String,
        /// Its JavaScript, or - for stdin
        #[arg(long)]
        file: PathBuf,
    },
    /// Change a script, its name or both
    Edit {
        name: String,
        /// Its new JavaScript, or - for stdin
        #[arg(long, required_unless_present = "rename")]
        file: Option<PathBuf>,
        /// What to call it
        #[arg(long, value_name = "NEW")]
        rename: Option<String>,
        #[command(flatten)]
        read: Read,
    },
    /// Delete a script
    Delete {
        name: String,
        #[command(flatten)]
        read: Read,
    },
    /// Have a profile use a script, or none
    Use {
        #[arg(required_unless_present = "none", conflicts_with = "none")]
        name: Option<String>,
        /// Have it use none
        #[arg(long)]
        none: bool,
        #[command(flatten)]
        of: Whose,
        #[command(flatten)]
        read: Read,
    },
}

#[derive(Subcommand)]
pub enum Node {
    #[command(hide = true)]
    List,
    /// Print a node of your own, with its passwords and keys
    Show { name: String },
    /// Add a node
    Add {
        /// Its YAML or JSON, or - for stdin
        #[arg(long)]
        file: PathBuf,
    },
    /// Replace a node
    Edit {
        name: String,
        /// Its new YAML or JSON, or - for stdin
        #[arg(long)]
        file: PathBuf,
        #[command(flatten)]
        read: Read,
    },
    /// Delete a node that no profile uses
    Delete {
        name: String,
        #[command(flatten)]
        read: Read,
    },
}

#[derive(Subcommand)]
pub enum ProxyGroup {
    #[command(hide = true)]
    List(Whose),
    /// Print a group
    Show {
        name: String,
        #[command(flatten)]
        of: Whose,
    },
    /// Add a group
    Add {
        /// Its YAML or JSON, or - for stdin
        #[arg(long)]
        file: PathBuf,
        /// Where it will stand, last by default
        #[arg(long, value_name = "N", value_parser = place())]
        at: Option<u32>,
        #[command(flatten)]
        of: Whose,
        #[command(flatten)]
        read: Read,
    },
    /// Replace a group
    Edit {
        name: String,
        /// Its new YAML or JSON, or - for stdin
        #[arg(long)]
        file: PathBuf,
        #[command(flatten)]
        of: Whose,
        #[command(flatten)]
        read: Read,
    },
    /// Delete a group, and what only works with it
    Delete {
        name: String,
        #[command(flatten)]
        of: Whose,
        #[command(flatten)]
        read: Read,
    },
}

#[derive(Subcommand)]
pub enum Connections {
    #[command(hide = true)]
    List(Listed),
    /// Close connections, which may end an SSH session that is one
    Close {
        /// As flc connections shows them
        #[arg(
            value_name = "ID",
            required_unless_present = "all",
            conflicts_with = "all"
        )]
        ids: Vec<u64>,
        #[arg(long)]
        all: bool,
    },
}

#[derive(Subcommand)]
pub enum Dns {
    #[command(hide = true)]
    List(Listed),
    /// Look up a domain
    Lookup {
        name: String,
        /// Such as AAAA, A by default
        #[arg(long = "type", value_name = "TYPE")]
        kind: Option<String>,
    },
    /// Forget every answer kept
    Clear,
}

#[derive(Group)]
pub struct Captured {
    /// Only those that contain a text
    #[arg(long, value_name = "TEXT")]
    pub search: Option<String>,
    /// Only this host, given whole
    #[arg(long)]
    pub host: Option<String>,
    /// How many, 64 at most
    #[arg(short = 'n', value_name = "N", default_value_t = 50, value_parser = clap::value_parser!(u32).range(1..=64))]
    pub lines: u32,
    /// Only those older than this one
    #[arg(long, value_name = "ID")]
    pub before: Option<u64>,
}

#[derive(Subcommand)]
pub enum Capture {
    #[command(hide = true)]
    List(Captured),
    /// Show the headers of a request and its response
    Show { id: u64 },
    /// Print the body of a response, or of a request
    Body {
        id: u64,
        /// Of the request
        #[arg(long)]
        request: bool,
        /// Write it to a new file, which one that is no text needs
        #[arg(short = 'o', value_name = "FILE")]
        file: Option<PathBuf>,
    },
    /// Turn the capture on, which needs HTTPS decryption to be on in FlClash
    On,
    /// Turn the capture off, which deletes all that was captured
    Off,
}

#[derive(Group)]
pub struct Listed {
    /// Only those that contain a text
    #[arg(long, value_name = "TEXT")]
    pub search: Option<String>,
    /// How many
    #[arg(short = 'n', value_name = "N", default_value_t = LINES)]
    pub lines: u32,
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Dimension {
    App,
    Domain,
    Host,
    Node,
}

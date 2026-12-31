use crate::api::commands;
use crate::desktop::cli::{CliInstall, CliStep};
use crate::queries::Empty;

commands! {
    "cli.check": Empty => CliInstall = |engine, _| engine.core.cli(CliStep::Check);
    "cli.install": Empty => CliInstall = |engine, _| engine.core.cli(CliStep::Install);
    "cli.remove": Empty => CliInstall = |engine, _| engine.core.cli(CliStep::Remove);
}

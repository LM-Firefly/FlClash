//! All that can be asked without the app's pages. The command line has each of these and an
//! assistant a tool for it, which tests hold them to.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Needs {
    Nothing,
    /// It leaves out what is private until the user trusts the assistant.
    Masks,
    Trust,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Where {
    Extension,
    App,
    /// The app for what the extension has not at hand.
    Either,
    Never,
}

#[derive(Clone, Copy, Debug)]
pub struct Offered {
    pub name: &'static str,
    pub tool: &'static str,
    pub needs: Needs,
    pub on_iphone: Where,
}

const fn of(name: &'static str, tool: &'static str, needs: Needs, on_iphone: Where) -> Offered {
    Offered {
        name,
        tool,
        needs,
        on_iphone,
    }
}

use Needs::{Masks, Nothing, Trust};
use Where::{App, Either, Extension, Never};

pub const OFFERED: [Offered; 50] = [
    of("asked.rules.list", "list_added_rules", Masks, App),
    of("asked.rules.add", "add_rule", Trust, App),
    of("asked.rules.change", "change_rule", Trust, App),
    of("asked.rules.move", "move_rule", Trust, App),
    of("asked.rules.delete", "delete_rule", Trust, App),
    of("asked.rules.switch", "switch_rule", Trust, App),
    of("asked.rule_sets.update", "update_rule_sets", Nothing, App),
    of("asked.rule_sets.add", "add_rule_set", Trust, App),
    of("asked.modules.list", "list_modules", Masks, Either),
    of("asked.modules.read", "read_module", Masks, App),
    of("asked.modules.add", "add_module", Trust, App),
    of("asked.modules.edit", "edit_module", Trust, App),
    of("asked.modules.switch", "switch_module", Trust, App),
    of("asked.modules.delete", "delete_module", Trust, App),
    of("asked.profiles.edit", "edit_profile", Trust, App),
    of("asked.profiles.add", "manage_profiles", Trust, App),
    of("asked.profiles.create", "manage_profiles", Trust, App),
    of("asked.profiles.rename", "manage_profiles", Trust, App),
    of("asked.profiles.delete", "manage_profiles", Trust, App),
    of("asked.items.list", "list_items", Masks, App),
    of("asked.items.edit", "edit_item", Trust, App),
    of("asked.mode.set", "set_mode", Nothing, App),
    of("asked.core_logs.switch", "switch_core_logs", Trust, App),
    of("asked.tun.switch", "switch_tun", Trust, Never),
    of(
        "asked.system_proxy.switch",
        "switch_system_proxy",
        Trust,
        Never,
    ),
    of("asked.captures.list", "list_captures", Masks, Extension),
    of("asked.captures.read", "read_capture", Trust, Extension),
    of("asked.captures.switch", "switch_capture", Trust, App),
    of(
        "asked.connections.close",
        "close_connections",
        Nothing,
        Extension,
    ),
    of("asked.exit_ip", "diagnose", Nothing, Extension),
    of("asked.dns.query", "diagnose", Nothing, Extension),
    of("asked.tailnet.status", "diagnose", Masks, Extension),
    of("asked.dns.clear", "clear_dns_cache", Nothing, Extension),
    of("profiles.use", "use_profile", Nothing, App),
    of("profiles.refresh", "update_profiles", Nothing, App),
    of("query.status", "status", Nothing, Extension),
    of("query.profiles", "list_profiles", Nothing, Extension),
    of("query.proxies", "list_proxies", Nothing, Extension),
    of("query.rules", "search_rules", Nothing, Extension),
    of("query.route", "match_rule", Nothing, Extension),
    of("query.traffic", "traffic", Nothing, Extension),
    of("query.profile", "read_profile", Masks, Either),
    of("query.connections", "list_connections", Nothing, Extension),
    of("query.requests", "list_requests", Nothing, Extension),
    of("query.dns", "list_dns_queries", Nothing, Extension),
    of("query.logs", "list_logs", Nothing, Extension),
    of("proxies.pick", "use_proxy", Nothing, Extension),
    of("proxies.test", "test_proxies", Nothing, Extension),
    of("run.start", "start", Nothing, Never),
    of("run.stop", "stop", Nothing, Extension),
];

pub fn offered(name: &str) -> Option<&'static Offered> {
    OFFERED.iter().find(|offered| offered.name == name)
}

pub fn needs_trust(tool: &str) -> bool {
    let mut commands = OFFERED.iter().filter(|offered| offered.tool == tool);
    commands.any(|offered| offered.needs == Needs::Trust)
}

/// Where a tool is answered on an iPhone and on HarmonyOS, which is one place for all its commands.
pub fn tool_on_iphone(tool: &str) -> Where {
    let found = OFFERED.iter().find(|offered| offered.tool == tool);
    found.map_or(Where::Never, |offered| offered.on_iphone)
}

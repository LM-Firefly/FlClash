//! What is asked, as it comes, and what is answered.

use query::status::Profile;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value as Json};

use crate::listed_profiles::Listed;

/// Only groups that pick by themselves have the node, which is pinned there only if one is named.
pub(in crate::engine) const GROUP_NEEDED: &str = "group_needed";
pub(super) const NOT_A_SUBSCRIPTION: &str = "not_a_subscription";
pub(super) const NOT_CUSTOM: &str = "not_custom";

/// A whole name, an id, or a part that only one name has.
#[derive(Deserialize)]
pub(super) struct Name {
    pub name: String,
}

/// Without a name the current profile, and for a refresh every subscription.
#[derive(Deserialize)]
pub(super) struct Named {
    pub name: Option<String>,
}

impl From<&Listed> for Profile {
    fn from(listed: &Listed) -> Self {
        Profile {
            id: listed.id,
            name: listed.name.clone(),
        }
    }
}

#[derive(Default, Serialize)]
pub(super) struct Refreshed {
    pub updated: Vec<Profile>,
    pub failed: Vec<NotRefreshed>,
}

#[derive(Serialize)]
pub(super) struct NotRefreshed {
    #[serde(serialize_with = "query::as_text")]
    pub id: i64,
    pub name: String,
    pub message: String,
}

/// What a change came to. That it was saved and that it is in effect are two things.
#[derive(Serialize)]
pub(super) struct Changed {
    pub saved: bool,
    pub version: Option<String>,
    pub in_effect: bool,
    /// False where the current profile goes without it anyway, which is no failure.
    pub used: bool,
    pub why_not: Option<String>,
    #[serde(flatten)]
    pub beside: Map<String, Json>,
}

impl Changed {
    pub fn with(mut self, name: &str, value: impl Into<Json>) -> Self {
        self.beside.insert(name.into(), value.into());
        self
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Nothing {}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct One {
    pub name: String,
}

/// All of them without a name.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Which {
    pub name: Option<String>,
}

#[derive(Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Scope {
    Profile,
    Global,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct RulesAsked {
    pub scope: Scope,
    pub profile: Option<String>,
    pub search: Option<String>,
    pub limit: Option<usize>,
}

/// Positions count from 1. Without a `version` the user changes what is there now.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct AddRule {
    pub scope: Scope,
    pub profile: Option<String>,
    pub rule: String,
    pub position: Option<usize>,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct ChangeRule {
    pub scope: Scope,
    pub profile: Option<String>,
    pub position: usize,
    pub rule: String,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct MoveRule {
    pub scope: Scope,
    pub profile: Option<String>,
    pub position: usize,
    pub to: usize,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct DeleteRule {
    pub scope: Scope,
    pub profile: Option<String>,
    pub position: usize,
    pub version: Option<String>,
}

/// Of a global rule, for one profile.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct SwitchRule {
    pub position: usize,
    pub enabled: bool,
    pub profile: Option<String>,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct AddModule {
    pub text: String,
    #[serde(default)]
    pub enabled: bool,
}

/// Null puts an argument's default back.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct EditModule {
    pub name: String,
    pub text: Option<String>,
    pub arguments: Option<Map<String, Json>>,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct SwitchModule {
    pub name: String,
    pub enabled: bool,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct DeleteModule {
    pub name: String,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct EditProfile {
    pub name: Option<String>,
    pub content: String,
    pub old_text: Option<String>,
    #[serde(default)]
    pub stop_auto_update: bool,
    pub version: Option<String>,
}

/// Either `url` or `content`.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct AddProfile {
    pub url: Option<String>,
    pub content: Option<String>,
    pub name: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct RenameProfile {
    pub name: String,
    pub new_name: String,
    pub version: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct DeleteProfile {
    pub name: String,
    pub version: Option<String>,
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum ItemKind {
    Script,
    Node,
    Group,
    Profile,
    RuleSet,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct ItemsAsked {
    pub kind: ItemKind,
    pub name: Option<String>,
    pub profile: Option<String>,
    /// The current profile, whatever it is called.
    #[serde(default)]
    pub current: bool,
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Mode {
    Rule,
    Global,
    Direct,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct SetMode {
    pub mode: Mode,
}

/// A custom one, which has no config of its own.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct CreateProfile {
    pub name: String,
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Behavior {
    Domain,
    IpCidr,
    Classical,
}

#[derive(Clone, Copy, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Format {
    Yaml,
    Text,
    Mrs,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct AddRuleSet {
    pub name: String,
    pub url: String,
    pub behavior: Behavior,
    pub format: Format,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Turn {
    pub enabled: bool,
}

#[cfg(queried)]
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct ReadCapture {
    pub id: i64,
    pub part: query::captures::Part,
    #[serde(default)]
    pub base64: bool,
}

/// A group only with a node.
#[cfg(queried)]
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct FindExit {
    pub node: Option<String>,
    pub group: Option<String>,
}

#[cfg(queried)]
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct LookUp {
    pub name: String,
    #[serde(rename = "type")]
    pub kind: Option<String>,
}

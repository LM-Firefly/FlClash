use std::fs;
use std::path::Path;

use concord_compose::{compose, ComposeError, Console, Host, Level, Made, Recipe, Stage};
use flutter_rust_bridge::frb;
use serde_json::Value;

/// What a compose failed on: the crate's stage, its message, and the JSON
/// Pointer of the value at fault where the error names one.
#[derive(Debug, Clone)]
pub struct ComposeProfileError {
    pub stage: String,
    pub message: String,
    pub path: Option<String>,
}

impl From<ComposeError> for ComposeProfileError {
    fn from(error: ComposeError) -> Self {
        Self {
            stage: match error.stage {
                Stage::Source => "source",
                Stage::Script => "script",
                Stage::Patch => "patch",
                Stage::Load => "load",
            }
            .to_string(),
            message: error.error.message().into_owned(),
            path: error.error.path,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ComposeProfileOutput {
    /// The composed profile as YAML text: the bytes the whole file takes.
    pub document: String,
    /// The inbounds the source asked for and was not given.
    pub inbounds_dropped: u32,
    /// The outbounds and rules a host shows of the made config without loading it.
    pub proxies: Vec<ComposedOutbound>,
    pub proxy_groups: Vec<ComposedOutbound>,
    pub rules: u32,
    pub match_rules: Vec<String>,
}

#[derive(Debug, Clone)]
pub struct ComposedOutbound {
    pub name: String,
    pub kind: String,
}

struct HomeHost {
    home: String,
    build_id: String,
}

impl Host for HomeHost {
    fn read(&self, path: &str) -> std::io::Result<Vec<u8>> {
        fs::read(path)
    }

    fn kept(&self, slot: &str) -> Option<Vec<u8>> {
        fs::read(Path::new(&self.home).join(slot)).ok()
    }

    fn keep(&self, slot: &str, text: &str) {
        let path = Path::new(&self.home).join(slot);
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let _ = fs::write(path, text);
    }

    fn build(&self) -> &str {
        &self.build_id
    }

    fn console(&self, script: &str) -> Console {
        let script = script.to_string();
        Box::new(move |level: Level, message: &str| {
            let tag = match level {
                Level::Debug => "debug",
                Level::Info => "info",
                Level::Warn => "warn",
                Level::Error => "error",
            };
            eprintln!("[compose:{tag}] {script}: {message}");
        })
    }
}

fn input_error(message: String) -> ComposeProfileError {
    ComposeProfileError {
        stage: "recipe".to_string(),
        message,
        path: None,
    }
}

/// Makes the whole profile a recipe names: source, optional script and patch,
/// composed exactly as the Core did before it stopped composing.
#[frb]
pub fn compose_profile(
    recipe_json: String,
    home: String,
    build_id: String,
) -> Result<ComposeProfileOutput, ComposeProfileError> {
    let value: Value =
        serde_json::from_str(&recipe_json).map_err(|err| input_error(err.to_string()))?;
    let recipe = Recipe::from_value(value).map_err(|err| input_error(err.to_string()))?;
    let host = HomeHost { home, build_id };
    let made: Made = compose(&host, &recipe)?;
    let projection = concord_compose::project(&made.document, &[]);
    Ok(ComposeProfileOutput {
        document: made.document.to_text(),
        inbounds_dropped: u32::try_from(made.inbounds).unwrap_or(u32::MAX),
        proxies: projection
            .proxies
            .into_iter()
            .map(|item| ComposedOutbound {
                name: item.name,
                kind: item.kind,
            })
            .collect(),
        proxy_groups: projection
            .proxy_groups
            .into_iter()
            .map(|item| ComposedOutbound {
                name: item.name,
                kind: item.kind,
            })
            .collect(),
        rules: u32::try_from(projection.rules).unwrap_or(u32::MAX),
        match_rules: projection.match_rules,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn composes_a_source_with_a_patch_into_a_whole_document() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("source.yaml");
        fs::write(
            &source,
            "proxies:\n  - {name: a, type: direct}\nrules:\n  - MATCH,DIRECT\n",
        )
        .unwrap();
        let recipe = json!({
            "source": {"path": source.to_str().unwrap()},
            "patch": [
                {"op": "replace", "path": "/log-level", "value": "debug"},
                {"op": "prepend", "path": "/rules", "value": ["IP-CIDR,1.1.1.1/32,DIRECT"]},
            ],
        });

        let out = compose_profile(
            recipe.to_string(),
            dir.path().to_str().unwrap().to_string(),
            "test-build".to_string(),
        )
        .unwrap();

        assert!(
            out.document.contains("log-level: debug"),
            "document: {}",
            out.document
        );
        let ip = out.document.find("IP-CIDR,1.1.1.1/32,DIRECT").unwrap();
        let matched = out.document.find("MATCH,DIRECT").unwrap();
        assert!(ip < matched, "prepend runs first: {}", out.document);
        assert_eq!(out.inbounds_dropped, 0);
        assert_eq!(out.rules, 2);
        assert_eq!(out.match_rules, vec!["MATCH,DIRECT"]);
        assert_eq!(out.proxies.len(), 1);
        assert_eq!(out.proxies[0].name, "a");
        assert_eq!(out.proxies[0].kind, "direct");
        assert!(out.proxy_groups.is_empty());
    }

    #[test]
    fn a_missing_source_reports_the_source_stage() {
        let dir = tempfile::tempdir().unwrap();
        let recipe = json!({"source": {"path": dir.path().join("absent.yaml").to_str().unwrap()}});

        let err = compose_profile(
            recipe.to_string(),
            dir.path().to_str().unwrap().to_string(),
            "test-build".to_string(),
        )
        .unwrap_err();

        assert_eq!(err.stage, "source");
        assert!(!err.message.is_empty());
    }

    #[test]
    fn a_fill_without_a_default_reports_the_patch_stage() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("source.yaml");
        fs::write(&source, "rules: []\n").unwrap();
        let recipe = json!({
            "source": {"path": source.to_str().unwrap()},
            "patch": [{"op": "fill", "path": "/no-such-key"}],
        });

        let err = compose_profile(
            recipe.to_string(),
            dir.path().to_str().unwrap().to_string(),
            "test-build".to_string(),
        )
        .unwrap_err();

        assert_eq!(err.stage, "patch");
    }
}

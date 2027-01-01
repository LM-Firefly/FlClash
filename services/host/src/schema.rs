/// The structure `lib/database/database.dart` declares, spelled as drift spells
/// it: SQLite keeps this text, and an older build's upgrades edit it.
pub(crate) const VERSION: i32 = 30;

pub(crate) struct Table {
    pub name: &'static str,
    pub columns: &'static [(&'static str, &'static str)],
    pub key: &'static [&'static str],
}

impl Table {
    pub fn create_as(&self, name: &str) -> String {
        let columns: Vec<_> = self
            .columns
            .iter()
            .map(|(column, definition)| format!("\"{column}\" {definition}"))
            .collect();
        format!(
            "CREATE TABLE IF NOT EXISTS \"{name}\" ({}, PRIMARY KEY ({}))",
            columns.join(", "),
            quoted(self.key.iter().copied()),
        )
    }

    pub fn definition(&self, column: &str) -> &'static str {
        self.columns
            .iter()
            .find_map(|(name, definition)| (*name == column).then_some(*definition))
            .expect("a column of the table")
    }
}

pub(crate) fn quoted<'a>(columns: impl IntoIterator<Item = &'a str>) -> String {
    let columns: Vec<_> = columns.into_iter().map(|c| format!("\"{c}\"")).collect();
    columns.join(", ")
}

pub(crate) const PROFILES: Table = Table {
    name: "profiles",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("type", "TEXT NOT NULL"),
        ("label", "TEXT NOT NULL"),
        ("current_group_name", "TEXT NULL"),
        ("url", "TEXT NOT NULL"),
        ("age_secret_key", "TEXT NULL"),
        ("last_update_date", "INTEGER NULL"),
        ("extend_type", "TEXT NOT NULL"),
        ("script_id", "INTEGER NULL"),
        ("match_target", "TEXT NULL"),
        ("exit_targets", "TEXT NULL"),
        ("auto_update_duration_millis", "INTEGER NOT NULL"),
        ("subscription_info", "TEXT NULL"),
        (
            "auto_update",
            r#"INTEGER NOT NULL CHECK ("auto_update" IN (0, 1))"#,
        ),
        (
            "trust_inbounds",
            r#"INTEGER NOT NULL DEFAULT 0 CHECK ("trust_inbounds" IN (0, 1))"#,
        ),
        ("selected_map", "TEXT NOT NULL"),
        ("unfold_set", "TEXT NOT NULL"),
        ("order", "INTEGER NULL"),
        ("overrides", "TEXT NULL"),
    ],
    key: &["id"],
};

pub(crate) const SCRIPTS: Table = Table {
    name: "scripts",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("label", "TEXT NOT NULL"),
        ("last_update_time", "INTEGER NOT NULL"),
        ("url", "TEXT NULL"),
        ("order", "INTEGER NULL"),
    ],
    key: &["id"],
};

pub(crate) const RULES: Table = Table {
    name: "rules",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        (
            "profile_id",
            "INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE",
        ),
        ("rule_action", "TEXT NOT NULL"),
        ("content", "TEXT NULL"),
        ("rule_target", "TEXT NULL"),
        ("rule_provider", "TEXT NULL"),
        ("sub_rule", "TEXT NULL"),
        (
            "no_resolve",
            r#"INTEGER NOT NULL DEFAULT 0 CHECK ("no_resolve" IN (0, 1))"#,
        ),
        (
            "src",
            r#"INTEGER NOT NULL DEFAULT 0 CHECK ("src" IN (0, 1))"#,
        ),
        ("order", "TEXT NULL"),
        (
            "custom_exit",
            r#"INTEGER NOT NULL DEFAULT 0 CHECK ("custom_exit" IN (0, 1))"#,
        ),
    ],
    key: &["id"],
};

pub(crate) const DISABLED_RULES: Table = Table {
    name: "disabled_rules",
    columns: &[
        (
            "profile_id",
            "INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE",
        ),
        (
            "rule_id",
            "INTEGER NOT NULL REFERENCES rules (id) ON DELETE CASCADE",
        ),
    ],
    key: &["profile_id", "rule_id"],
};

pub(crate) const PROXY_GROUPS: Table = Table {
    name: "proxy_groups",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        (
            "profile_id",
            "INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE",
        ),
        ("name", "TEXT NOT NULL"),
        ("type", "TEXT NOT NULL"),
        ("proxies", "TEXT NULL"),
        ("use", "TEXT NULL"),
        ("definition", "TEXT NOT NULL DEFAULT '{}'"),
        ("order", "TEXT NULL"),
    ],
    key: &["id"],
};

pub(crate) const ICON_RECORDS: Table = Table {
    name: "icon_records",
    columns: &[
        ("url", "TEXT NOT NULL"),
        ("last_accessed", "INTEGER NOT NULL"),
    ],
    key: &["url"],
};

pub(crate) const ICON_SETS: Table = Table {
    name: "icon_sets",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("name", "TEXT NOT NULL"),
        ("url", "TEXT NOT NULL"),
        ("icons", "TEXT NOT NULL"),
        ("last_update_time", "INTEGER NULL"),
        ("order", "INTEGER NULL"),
    ],
    key: &["id"],
};

pub(crate) const CLASH_PROVIDERS: Table = Table {
    name: "clash_providers",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("kind", "TEXT NOT NULL"),
        ("label", "TEXT NOT NULL"),
        ("url", "TEXT NOT NULL"),
        ("behavior", "TEXT NULL"),
        ("format", "TEXT NULL"),
        ("order", "INTEGER NULL"),
    ],
    key: &["id"],
};

pub(crate) const CUSTOM_PROXIES: Table = Table {
    name: "custom_proxies",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("definition", "TEXT NOT NULL"),
        ("order", "TEXT NULL"),
        ("empty_options", "TEXT NULL"),
    ],
    key: &["id"],
};

pub(crate) const PROXY_DIALERS: Table = Table {
    name: "proxy_dialers",
    columns: &[
        (
            "profile_id",
            "INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE",
        ),
        (
            "proxy_id",
            "INTEGER NOT NULL REFERENCES custom_proxies (id) ON DELETE CASCADE",
        ),
        ("target", "TEXT NOT NULL"),
    ],
    key: &["profile_id", "proxy_id"],
};

pub(crate) const IP_QUALITIES: Table = Table {
    name: "ip_qualities",
    columns: &[
        ("ip", "TEXT NOT NULL"),
        ("quality", "TEXT NOT NULL"),
        ("checked_at", "INTEGER NOT NULL"),
    ],
    key: &["ip"],
};

pub(crate) const MITM_MODULES: Table = Table {
    name: "mitm_modules",
    columns: &[
        ("id", "INTEGER NOT NULL"),
        ("name", "TEXT NOT NULL"),
        ("description", "TEXT NOT NULL DEFAULT ''"),
        ("url", "TEXT NULL"),
        (
            "enabled",
            r#"INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1))"#,
        ),
        ("order", "INTEGER NULL"),
        ("arguments", "TEXT NOT NULL DEFAULT '{}'"),
        ("resources", "TEXT NOT NULL DEFAULT '{}'"),
        ("system", "TEXT NULL"),
        ("scripts", "INTEGER NOT NULL DEFAULT 0"),
        (
            "asks_consent",
            r#"INTEGER NOT NULL DEFAULT 0 CHECK ("asks_consent" IN (0, 1))"#,
        ),
        ("accepted", r#"INTEGER NULL CHECK ("accepted" IN (0, 1))"#),
        ("last_update_time", "INTEGER NOT NULL"),
        ("user_agent", "TEXT NULL"),
        ("icon", "TEXT NULL"),
    ],
    key: &["id"],
};

pub(crate) const TABLES: [&Table; 12] = [
    &PROFILES,
    &SCRIPTS,
    &RULES,
    &DISABLED_RULES,
    &PROXY_GROUPS,
    &ICON_RECORDS,
    &ICON_SETS,
    &CLASH_PROVIDERS,
    &CUSTOM_PROXIES,
    &PROXY_DIALERS,
    &IP_QUALITIES,
    &MITM_MODULES,
];

pub(crate) const IDX_RULE_TARGET: (&str, &str) = ("idx_rule_target", "ON rules (rule_target)");
pub(crate) const IDX_RULES_PROFILE_ORDER: (&str, &str) = (
    "idx_rules_profile_order",
    r#"ON rules (profile_id, "order")"#,
);
pub(crate) const IDX_PROXY_GROUPS_PROFILE_ORDER: (&str, &str) = (
    "idx_proxy_groups_profile_order",
    r#"ON proxy_groups (profile_id, "order")"#,
);
pub(crate) const LAST_ACCESSED_URL: (&str, &str) =
    ("last_accessed_url", "ON icon_records (last_accessed, url)");

pub(crate) const INDEXES: [(&str, &str); 4] = [
    IDX_RULE_TARGET,
    IDX_RULES_PROFILE_ORDER,
    IDX_PROXY_GROUPS_PROFILE_ORDER,
    LAST_ACCESSED_URL,
];

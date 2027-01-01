CREATE TABLE "profiles" ("id" INTEGER NOT NULL, "type" TEXT NOT NULL, "label" TEXT NOT NULL, "current_group_name" TEXT NULL, "url" TEXT NOT NULL, "age_secret_key" TEXT NULL, "last_update_date" INTEGER NULL, "extend_type" TEXT NOT NULL, "script_id" INTEGER NULL, "match_target" TEXT NULL, "exit_targets" TEXT NULL, "auto_update_duration_millis" INTEGER NOT NULL, "subscription_info" TEXT NULL, "auto_update" INTEGER NOT NULL CHECK ("auto_update" IN (0, 1)), "trust_inbounds" INTEGER NOT NULL DEFAULT 0 CHECK ("trust_inbounds" IN (0, 1)), "selected_map" TEXT NOT NULL, "unfold_set" TEXT NOT NULL, "order" INTEGER NULL, "overrides" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "scripts" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "last_update_time" INTEGER NOT NULL, "url" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "rules" ("id" INTEGER NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_action" TEXT NOT NULL, "content" TEXT NULL, "rule_target" TEXT NULL, "rule_provider" TEXT NULL, "sub_rule" TEXT NULL, "no_resolve" INTEGER NOT NULL DEFAULT 0 CHECK ("no_resolve" IN (0, 1)), "src" INTEGER NOT NULL DEFAULT 0 CHECK ("src" IN (0, 1)), "order" TEXT NULL, "custom_exit" INTEGER NOT NULL DEFAULT 0 CHECK ("custom_exit" IN (0, 1)), PRIMARY KEY ("id"));
CREATE TABLE "disabled_rules" ("profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_id" INTEGER NOT NULL REFERENCES rules (id) ON DELETE CASCADE, PRIMARY KEY ("profile_id", "rule_id"));
CREATE TABLE "proxy_groups" ("id" INTEGER NOT NULL, "profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "name" TEXT NOT NULL, "type" TEXT NOT NULL, "proxies" TEXT NULL, "use" TEXT NULL, "definition" TEXT NOT NULL DEFAULT '{}', "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "icon_records" ("url" TEXT NOT NULL, "last_accessed" INTEGER NOT NULL, PRIMARY KEY ("url"));
CREATE TABLE "icon_sets" ("id" INTEGER NOT NULL, "name" TEXT NOT NULL, "url" TEXT NOT NULL, "icons" TEXT NOT NULL, "last_update_time" INTEGER NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "clash_providers" ("id" INTEGER NOT NULL, "kind" TEXT NOT NULL, "label" TEXT NOT NULL, "url" TEXT NOT NULL, "behavior" TEXT NULL, "format" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "custom_proxies" ("id" INTEGER NOT NULL, "definition" TEXT NOT NULL, "order" TEXT NULL, "empty_options" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "proxy_dialers" ("profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "proxy_id" INTEGER NOT NULL REFERENCES custom_proxies (id) ON DELETE CASCADE, "target" TEXT NOT NULL, PRIMARY KEY ("profile_id", "proxy_id"));
CREATE TABLE "ip_qualities" ("ip" TEXT NOT NULL, "quality" TEXT NOT NULL, "checked_at" INTEGER NOT NULL, PRIMARY KEY ("ip"));
CREATE TABLE "mitm_modules" ("id" INTEGER NOT NULL, "name" TEXT NOT NULL, "description" TEXT NOT NULL DEFAULT '', "url" TEXT NULL, "enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1)), "order" INTEGER NULL, "arguments" TEXT NOT NULL DEFAULT '{}', "resources" TEXT NOT NULL DEFAULT '{}', "system" TEXT NULL, "scripts" INTEGER NOT NULL DEFAULT 0, "asks_consent" INTEGER NOT NULL DEFAULT 0 CHECK ("asks_consent" IN (0, 1)), "accepted" INTEGER NULL CHECK ("accepted" IN (0, 1)), "last_update_time" INTEGER NOT NULL, "user_agent" TEXT NULL, "icon" TEXT NULL, PRIMARY KEY ("id"));
CREATE INDEX idx_rule_target ON rules (rule_target);
CREATE INDEX idx_rules_profile_order ON rules (profile_id, "order");
CREATE INDEX idx_proxy_groups_profile_order ON proxy_groups (profile_id, "order");
CREATE INDEX last_accessed_url ON icon_records (last_accessed, url);
INSERT INTO profiles (id, type, label, url, extend_type, script_id, auto_update_duration_millis, auto_update, selected_map, unfold_set, "order") VALUES
 (1, 'url', 'Live name', 'https://example.com/live', 'standard', NULL, 86400000, 1, '{"Select":"JP"}', '[]', 0),
 (7, 'custom', 'Only here', '', 'standard', NULL, 86400000, 0, '{}', '[]', 1);
INSERT INTO scripts (id, label, last_update_time, "order") VALUES (5, 'Live script', 1750000000, 0), (8, 'Only here', 1750000000, 1);
INSERT INTO rules (id, profile_id, rule_action, content, rule_target, "order") VALUES
 (10, NULL, 'DOMAIN', 'live.example', 'DIRECT', 'a5'), (50, 1, 'DOMAIN', 'one.example', 'DIRECT', 'a0'), (51, 7, 'MATCH', NULL, 'Mine', 'a0');
INSERT INTO disabled_rules (profile_id, rule_id) VALUES (1, 10);
INSERT INTO proxy_groups (id, profile_id, name, type, definition, "order") VALUES (9, 7, 'Mine', 'select', '{}', 'a0');
INSERT INTO icon_records (url, last_accessed) VALUES ('https://example.com/live.png', 1750000000000);
INSERT INTO icon_sets (id, name, url, icons, "order") VALUES (9, 'Live set', 'https://example.com/live.json', '[]', 0);
INSERT INTO clash_providers (id, kind, label, url, behavior, format, "order") VALUES (1, 'rule', 'Live ads', 'https://example.com/other.yaml', 'domain', 'yaml', 0), (9, 'rule', 'Only here', '', 'domain', 'text', 1);
INSERT INTO custom_proxies (id, definition, "order", empty_options) VALUES (1, '{"name":"Live","type":"ss"}', 'a3', '[]'), (9, '{"name":"Only here","type":"ss"}', 'a4', '[]');
INSERT INTO proxy_dialers (profile_id, proxy_id, target) VALUES (7, 1, 'Mine'), (7, 9, 'DIRECT');
INSERT INTO mitm_modules (id, name, url, enabled, last_update_time, accepted) VALUES (1, 'Live remote', 'https://example.com/other.sgmodule', 1, 1750000000, 1), (9, 'Only here', NULL, 1, 1750000000, 1);
PRAGMA user_version = 30;

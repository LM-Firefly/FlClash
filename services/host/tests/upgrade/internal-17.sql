CREATE TABLE "profiles" ("id" INTEGER NOT NULL, "type" TEXT NOT NULL, "label" TEXT NOT NULL, "current_group_name" TEXT NULL, "url" TEXT NOT NULL, "last_update_date" INTEGER NULL, "extend_type" TEXT NOT NULL, "script_id" INTEGER NULL, "match_target" TEXT NULL, "auto_update_duration_millis" INTEGER NOT NULL, "subscription_info" TEXT NULL, "auto_update" INTEGER NOT NULL CHECK ("auto_update" IN (0, 1)), "selected_map" TEXT NOT NULL, "unfold_set" TEXT NOT NULL, "order" INTEGER NULL, "overrides" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "scripts" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "last_update_time" INTEGER NOT NULL, "url" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "rules" ("id" INTEGER NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_action" TEXT NOT NULL, "content" TEXT NULL, "rule_target" TEXT NULL, "rule_provider" TEXT NULL, "sub_rule" TEXT NULL, "no_resolve" INTEGER NOT NULL DEFAULT 0 CHECK ("no_resolve" IN (0, 1)), "src" INTEGER NOT NULL DEFAULT 0 CHECK ("src" IN (0, 1)), "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "disabled_rules" ("profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_id" INTEGER NOT NULL REFERENCES rules (id) ON DELETE CASCADE, PRIMARY KEY ("profile_id", "rule_id"));
CREATE TABLE "proxy_groups" ("id" INTEGER NOT NULL, "profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "name" TEXT NOT NULL, "type" TEXT NOT NULL, "proxies" TEXT NULL, "use" TEXT NULL, "url" TEXT NULL, "interval" INTEGER NULL, "timeout" INTEGER NULL, "max_failed_times" INTEGER NULL, "lazy" INTEGER NULL CHECK ("lazy" IN (0, 1)), "disable_u_d_p" INTEGER NULL CHECK ("disable_u_d_p" IN (0, 1)), "filter" TEXT NULL, "exclude_filter" TEXT NULL, "exclude_type" TEXT NULL, "expected_status" TEXT NULL, "tolerance" INTEGER NULL, "strategy" TEXT NULL, "hash_key" TEXT NULL, "default_selected" TEXT NULL, "empty_fallback" TEXT NULL, "include_all" INTEGER NULL CHECK ("include_all" IN (0, 1)), "include_all_proxies" INTEGER NULL CHECK ("include_all_proxies" IN (0, 1)), "include_all_providers" INTEGER NULL CHECK ("include_all_providers" IN (0, 1)), "hidden" INTEGER NULL CHECK ("hidden" IN (0, 1)), "icon" TEXT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "icon_records" ("url" TEXT NOT NULL, "last_accessed" INTEGER NOT NULL, PRIMARY KEY ("url"));
CREATE TABLE "icon_sets" ("id" INTEGER NOT NULL, "name" TEXT NOT NULL, "url" TEXT NOT NULL, "icons" TEXT NOT NULL, "last_update_time" INTEGER NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "clash_providers" ("id" INTEGER NOT NULL, "kind" TEXT NOT NULL, "label" TEXT NOT NULL, "url" TEXT NOT NULL, "behavior" TEXT NULL, "format" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "custom_proxies" ("id" INTEGER NOT NULL, "definition" TEXT NOT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "proxy_dialers" ("profile_id" INTEGER NOT NULL REFERENCES profiles (id) ON DELETE CASCADE, "proxy_id" INTEGER NOT NULL REFERENCES custom_proxies (id) ON DELETE CASCADE, "target" TEXT NOT NULL, PRIMARY KEY ("profile_id", "proxy_id"));
CREATE INDEX idx_rule_target ON rules (rule_target);
CREATE INDEX idx_rules_profile_order ON rules (profile_id, "order");
CREATE INDEX idx_proxy_groups_profile_order ON proxy_groups (profile_id, "order");
CREATE INDEX last_accessed_url ON icon_records (last_accessed, url);
INSERT INTO profiles (id, type, label, url, extend_type, script_id, match_target, last_update_date, auto_update_duration_millis, subscription_info, auto_update, selected_map, unfold_set, "order", overrides) VALUES
 (1, 'url', 'Sub', 'https://example.com/sub', 'standard', NULL, ' HK ', 1760000000, 86400000, '{"upload":1,"download":2,"total":3,"expire":4}', 1, '{"Select":"HK"}', '["Select"]', 1, NULL),
 (2, 'file', 'File', '', 'script', 5, NULL, NULL, 86400000, NULL, 0, '{}', '[]', 0, NULL),
 (3, 'custom', 'Mine', '', 'standard', NULL, 'X', 1760000001, 86400000, NULL, 0, '{}', '[]', 2, NULL),
 (4, 'url', 'Gone script', 'https://example.com/b', 'script', 9, '  ', NULL, 86400000, NULL, 1, '{}', '[]', NULL, NULL),
 (5, 'url', 'Unused script', 'https://example.com/c', 'standard', 5, NULL, NULL, 86400000, NULL, 1, '{}', '[]', 3, NULL);
INSERT INTO scripts (id, label, last_update_time, url, "order") VALUES (5, 'Script', 1760000000, 'https://example.com/s.js', 0), (4, 'Local', 1760000001, NULL, NULL);
INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src, "order") VALUES
 (10, NULL, 'DOMAIN', 'global.example', 'MATCH', NULL, NULL, 0, 0, 'a0'),
 (11, NULL, 'IP_CIDR', '10.0.0.0/8', 'DIRECT', NULL, NULL, 1, 1, 'a1'),
 (12, NULL, 'SUB_RULE', '(NETWORK,tcp)', 'MATCH', NULL, 'sub', 0, 0, NULL),
 (20, 1, 'DOMAIN', 'own.example', ' match ', NULL, NULL, 0, 0, 'a0'),
 (21, 2, 'RULE_SET', NULL, 'REJECT', 'ads', NULL, 0, 0, 'a0'),
 (30, 3, 'MATCH', NULL, 'MATCH', NULL, NULL, 0, 0, 'a0');
INSERT INTO disabled_rules (profile_id, rule_id) VALUES (1, 11), (2, 10);
INSERT INTO proxy_groups (id, profile_id, name, type, proxies, use, url, interval, timeout, max_failed_times, lazy, disable_u_d_p, filter, exclude_filter, exclude_type, expected_status, tolerance, strategy, hash_key, default_selected, empty_fallback, include_all, include_all_proxies, include_all_providers, hidden, icon, "order") VALUES
 (1, 3, 'Auto', 'load-balance', '["HK"]', '["sub"]', 'https://cp.example', 300, 5000, 5, 0, 1, '(?i)hk|"\/', '香港	', 'ss', '204', 50, 'round-robin', 'k', 'HK', 'REJECT', 1, 0, 1, 0, 'https://example.com/i.png', 'a0'),
 (2, 3, 'Plain', 'select', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'a1');
INSERT INTO icon_records (url, last_accessed) VALUES ('https://example.com/a.png', 1760000000000), ('data:image/png;base64,AA==', 1760000000001);
INSERT INTO icon_sets (id, name, url, icons, last_update_time, "order") VALUES (1, 'Set', 'https://example.com/icons.json', '[{"name":"HK","url":"https://example.com/hk.png"}]', 1760000000, 0);
INSERT INTO clash_providers (id, kind, label, url, behavior, format, "order") VALUES
 (1, 'rule', 'Ads', 'https://example.com/ads.yaml', 'domain', 'yaml', 1), (2, 'proxy', 'Nodes', 'https://example.com/n', NULL, NULL, NULL), (3, 'rule', 'Local', '', NULL, NULL, 0);
INSERT INTO custom_proxies (id, definition, "order") VALUES (1, '{"name":"App","type":"ss","port":443}', 'a0'), (2, '{"name":"Other","type":"ssh"}', NULL);
INSERT INTO proxy_dialers (profile_id, proxy_id, target) VALUES (3, 1, 'Proxy'), (3, 2, 'DIRECT');
PRAGMA user_version = 17;

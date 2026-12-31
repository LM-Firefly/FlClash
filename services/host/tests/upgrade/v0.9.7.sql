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
CREATE TABLE "mitm_modules" ("id" INTEGER NOT NULL, "name" TEXT NOT NULL, "description" TEXT NOT NULL DEFAULT '', "url" TEXT NULL, "enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1)), "order" INTEGER NULL, "arguments" TEXT NOT NULL DEFAULT '{}', "resources" TEXT NOT NULL DEFAULT '{}', "system" TEXT NULL, "scripts" INTEGER NOT NULL DEFAULT 0, "asks_consent" INTEGER NOT NULL DEFAULT 0 CHECK ("asks_consent" IN (0, 1)), "accepted" INTEGER NULL CHECK ("accepted" IN (0, 1)), "last_update_time" INTEGER NOT NULL, PRIMARY KEY ("id"));
CREATE INDEX idx_rule_target ON rules (rule_target);
CREATE INDEX idx_rules_profile_order ON rules (profile_id, "order");
CREATE INDEX idx_proxy_groups_profile_order ON proxy_groups (profile_id, "order");
CREATE INDEX last_accessed_url ON icon_records (last_accessed, url);
INSERT INTO profiles (id, type, label, url, extend_type, script_id, match_target, last_update_date, auto_update_duration_millis, subscription_info, auto_update, selected_map, unfold_set, "order", overrides, exit_targets, age_secret_key, trust_inbounds) VALUES
 (1, 'url', 'Sub', 'https://example.com/sub', 'standard', NULL, NULL, 1760000000, 86400000, '{"upload":1,"download":2,"total":3,"expire":4}', 1, '{"Select":"HK"}', '["Select"]', 1, NULL, '{"MATCH":"HK"}', 'AGE-SECRET-KEY-1', 1),
 (2, 'file', 'File', '', 'script', 5, NULL, NULL, 86400000, NULL, 0, '{}', '[]', 0, NULL, NULL, NULL, 0),
 (3, 'custom', 'Mine', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 2, NULL, NULL, NULL, 0),
 (6, 'custom', 'Set', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 6, '{"dns":{"enable":false,"ipv6":true,"nameserver":["tls://1.1.1.1#Select"]},"dns-override-keys":["ipv6","nameserver"]}', NULL, NULL, 0),
 (7, 'custom', 'Set and on', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 7, '{"dns":{"enable":true,"ipv6":true},"dns-override-keys":["enable","ipv6"]}', NULL, NULL, 0),
 (8, 'custom', 'Set and off', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 8, '{"dns":{"enable":false,"ipv6":true},"dns-override-keys":["enable","ipv6"]}', NULL, NULL, 0),
 (9, 'custom', 'Set with a mode', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 9, '{"dns":{"enhanced-mode":"redir-host"},"dns-override-keys":["enhanced-mode"]}', NULL, NULL, 0),
 (10, 'custom', 'Nothing of DNS', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 10, '{"ntp":{"enable":true},"ntp-override-keys":["enable"]}', NULL, NULL, 0),
 (11, 'custom', 'Nothing picked', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 11, '{"dns":{"enable":false},"dns-override-keys":[]}', NULL, NULL, 0),
 (12, 'custom', 'Empty servers', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 12, '{"dns":{"nameserver":[]},"dns-override-keys":["nameserver"]}', NULL, NULL, 0),
 (13, 'custom', 'Empty finders', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 13, '{"dns":{"default-nameserver":[]},"dns-override-keys":["default-nameserver"]}', NULL, NULL, 0),
 (14, 'custom', 'Both empty', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 14, '{"dns":{"nameserver":[],"default-nameserver":[]},"dns-override-keys":["default-nameserver","nameserver"]}', NULL, NULL, 0),
 (15, 'custom', 'Empty beside another', '', 'standard', NULL, NULL, 1760000001, 86400000, NULL, 0, '{}', '[]', 15, '{"dns":{"nameserver":[],"ipv6":true},"dns-override-keys":["ipv6","nameserver"]}', NULL, NULL, 0),
 (4, 'url', 'Gone script', 'https://example.com/b', 'standard', NULL, NULL, NULL, 86400000, NULL, 1, '{}', '[]', NULL, NULL, NULL, NULL, 0),
 (5, 'url', 'Unused script', 'https://example.com/c', 'standard', NULL, NULL, NULL, 86400000, NULL, 1, '{}', '[]', 3, NULL, NULL, NULL, 0);
INSERT INTO scripts (id, label, last_update_time, url, "order") VALUES (5, 'Script', 1760000000, 'https://example.com/s.js', 0), (4, 'Local', 1760000001, NULL, NULL);
INSERT INTO rules (id, profile_id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src, "order") VALUES
 (10, NULL, 'DOMAIN', 'global.example', 'MATCH', NULL, NULL, 0, 0, 'a0'),
 (11, NULL, 'IP_CIDR', '10.0.0.0/8', 'DIRECT', NULL, NULL, 1, 1, 'a1'),
 (12, NULL, 'SUB_RULE', '(NETWORK,tcp)', 'MATCH', NULL, 'sub', 0, 0, NULL),
 (20, 1, 'DOMAIN', 'own.example', ' match ', NULL, NULL, 0, 0, 'a0'),
 (21, 2, 'RULE_SET', NULL, 'REJECT', 'ads', NULL, 0, 0, 'a0'),
 (30, 3, 'MATCH', NULL, 'MATCH', NULL, NULL, 0, 0, 'a0');
INSERT INTO disabled_rules (profile_id, rule_id) VALUES (1, 11), (2, 10);
INSERT INTO proxy_groups (id, profile_id, name, type, proxies, use, definition, "order") VALUES
 (1, 3, 'Proxy', 'select', '["App","DIRECT"]', NULL, '{}', 'a0'), (2, 3, 'Auto', 'url-test', NULL, '["Sub"]', '{"use-position":{"Sub":1},"interval":300,"lazy":false,"url":"https://cp.example"}', 'a1');
INSERT INTO icon_records (url, last_accessed) VALUES ('https://example.com/a.png', 1760000000000), ('data:image/png;base64,AA==', 1760000000001);
INSERT INTO icon_sets (id, name, url, icons, last_update_time, "order") VALUES (1, 'Set', 'https://example.com/icons.json', '[{"name":"HK","url":"https://example.com/hk.png"}]', 1760000000, 0);
INSERT INTO clash_providers (id, kind, label, url, behavior, format, "order") VALUES
 (1, 'rule', 'Ads', 'https://example.com/ads.yaml', 'domain', 'yaml', 1), (2, 'proxy', 'Nodes', 'https://example.com/n', NULL, NULL, NULL), (3, 'rule', 'Local', '', NULL, NULL, 0);
INSERT INTO custom_proxies (id, definition, "order", empty_options) VALUES (1, '{"name":"App","type":"ss","port":443}', 'a0', '["password"]'), (2, '{"name":"Other","type":"ssh"}', NULL, NULL);
INSERT INTO proxy_dialers (profile_id, proxy_id, target) VALUES (3, 1, 'Proxy'), (3, 2, 'DIRECT');
INSERT INTO ip_qualities (ip, quality, checked_at) VALUES ('192.0.2.1', '{"ip":"192.0.2.1"}', 1760000000);
INSERT INTO mitm_modules (id, name, description, url, enabled, "order", arguments, resources, system, scripts, last_update_time, asks_consent, accepted) VALUES
 (1, 'Remote', 'About', 'https://example.com/a.sgmodule', 1, 0, '{"key":"value"}', '{"https://example.com/a.js":"aa.js"}', NULL, 2, 1760000000, 1, 1),
 (2, 'Local', '', NULL, 0, NULL, '{}', '{"body.json":"bb.json","inline:1":"cc"}', 'ios', 0, 1760000001, 0, NULL);
PRAGMA user_version = 27;

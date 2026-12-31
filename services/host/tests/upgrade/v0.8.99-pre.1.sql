CREATE TABLE "profiles" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "current_group_name" TEXT NULL, "url" TEXT NOT NULL, "last_update_date" INTEGER NULL, "overwrite_type" TEXT NOT NULL, "script_id" INTEGER NULL, "match_target" TEXT NULL, "auto_update_duration_millis" INTEGER NOT NULL, "subscription_info" TEXT NULL, "auto_update" INTEGER NOT NULL CHECK ("auto_update" IN (0, 1)), "selected_map" TEXT NOT NULL, "unfold_set" TEXT NOT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "scripts" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "last_update_time" INTEGER NOT NULL, "url" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "rules" ("id" INTEGER NOT NULL, "rule_action" TEXT NOT NULL, "content" TEXT NULL, "rule_target" TEXT NULL, "rule_provider" TEXT NULL, "sub_rule" TEXT NULL, "no_resolve" INTEGER NOT NULL DEFAULT 0 CHECK ("no_resolve" IN (0, 1)), "src" INTEGER NOT NULL DEFAULT 0 CHECK ("src" IN (0, 1)), PRIMARY KEY ("id"));
CREATE TABLE "profile_rule_mapping" ("id" TEXT NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_id" INTEGER NOT NULL REFERENCES rules (id) ON DELETE CASCADE, "scene" TEXT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "proxy_groups" ("id" INTEGER NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "name" TEXT NOT NULL, "type" TEXT NOT NULL, "proxies" TEXT NULL, "use" TEXT NULL, "url" TEXT NULL, "interval" INTEGER NULL, "timeout" INTEGER NULL, "max_failed_times" INTEGER NULL, "lazy" INTEGER NULL CHECK ("lazy" IN (0, 1)), "disable_u_d_p" INTEGER NULL CHECK ("disable_u_d_p" IN (0, 1)), "filter" TEXT NULL, "exclude_filter" TEXT NULL, "exclude_type" TEXT NULL, "expected_status" TEXT NULL, "tolerance" INTEGER NULL, "strategy" TEXT NULL, "include_all" INTEGER NULL CHECK ("include_all" IN (0, 1)), "include_all_proxies" INTEGER NULL CHECK ("include_all_proxies" IN (0, 1)), "include_all_providers" INTEGER NULL CHECK ("include_all_providers" IN (0, 1)), "hidden" INTEGER NULL CHECK ("hidden" IN (0, 1)), "icon" TEXT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "icon_records" ("url" TEXT NOT NULL, "last_accessed" INTEGER NOT NULL, PRIMARY KEY ("url"));
CREATE TABLE "clash_providers" ("id" INTEGER NOT NULL, "kind" TEXT NOT NULL, "label" TEXT NOT NULL, "url" TEXT NOT NULL, "behavior" TEXT NULL, "format" TEXT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "custom_proxies" ("id" INTEGER NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "definition" TEXT NOT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE INDEX idx_rule_target ON rules (rule_target);
CREATE INDEX idx_profile_scene_order ON profile_rule_mapping (profile_id, scene, "order");
CREATE INDEX idx_profile_name_order ON proxy_groups (profile_id, name, "order");
CREATE INDEX last_accessed_url ON icon_records (last_accessed, url);
CREATE INDEX idx_custom_proxies_profile_order ON custom_proxies (profile_id, "order");
INSERT INTO profiles (id, label, url, overwrite_type, script_id, last_update_date, auto_update_duration_millis, subscription_info, auto_update, selected_map, unfold_set, "order") VALUES
 (1, 'Sub', 'https://example.com/sub', 'standard', NULL, 1760000000, 86400000, '{"upload":1,"download":2,"total":3,"expire":4}', 1, '{"Select":"HK"}', '["Select"]', 1),
 (2, 'File', '', 'script', 5, NULL, 86400000, NULL, 0, '{}', '[]', 0),
 (3, 'Gone script', 'https://example.com/b', 'script', 9, 1760000001, 3600000, NULL, 1, '{}', '[]', NULL);
INSERT INTO profiles (id, label, url, overwrite_type, auto_update_duration_millis, auto_update, selected_map, unfold_set) VALUES
 (4, 'Custom overwrite', 'https://example.com/c', 'custom', 86400000, 1, '{}', '[]');
UPDATE profiles SET match_target = ' HK ' WHERE id IN (1, 4);
INSERT INTO scripts (id, label, last_update_time) VALUES (5, 'Script', 1760000000), (4, 'Unused', 1760000001);
INSERT INTO rules (id, rule_action, content, rule_target, rule_provider, sub_rule, no_resolve, src) VALUES
 (10, 'DOMAIN_SUFFIX', 'example.com', 'DIRECT', NULL, NULL, 0, 0),
 (11, 'IP_CIDR', '10.0.0.0/8', 'REJECT', NULL, NULL, 1, 1),
 (12, 'RULE_SET', NULL, 'REJECT', 'ads', NULL, 1, 0),
 (13, 'MATCH', NULL, 'Proxy', NULL, NULL, 0, 0),
 (14, 'DOMAIN', 'placeholder.example', ' match ', NULL, NULL, 0, 0),
 (15, 'SUB_RULE', '(NETWORK,tcp)', 'MATCH', NULL, 'sub', 0, 0),
 (30, 'DOMAIN', 'added.example', 'MATCH', NULL, NULL, 0, 0),
 (31, 'DOMAIN', 'unlinked.example', 'REJECT', NULL, NULL, 0, 0),
 (40, 'MATCH', NULL, 'Custom', NULL, NULL, 0, 0);
INSERT INTO profile_rule_mapping (id, profile_id, rule_id, scene, "order") SELECT CAST(id AS TEXT), NULL, id, NULL, printf('a%03d', id) FROM rules WHERE id NOT IN (30, 31, 40);
INSERT INTO profile_rule_mapping (id, profile_id, rule_id, scene, "order") VALUES
 ('1_30_added', 1, 30, 'added', 'a0'), ('2_30_added', 2, 30, 'added', NULL),
 ('1_10_disabled', 1, 10, 'disabled', NULL), ('1_31_disabled', 1, 31, 'disabled', NULL),
 ('2_11_other', 2, 11, 'other', 'a0'),
 ('99_12_added', 99, 12, 'added', 'a0'), ('4_40_custom', 4, 40, 'custom', 'a0'), ('4_30_added', 4, 30, 'added', 'a1'), ('gone', NULL, 404, NULL, 'a0');
INSERT INTO proxy_groups (id, profile_id, name, type, proxies, use, url, interval, lazy, hidden, "order") VALUES
 (1, 4, 'Proxy', 'select', '["HK"]', NULL, NULL, NULL, NULL, 1, 'a0'), (2, NULL, 'Loose', 'url-test', NULL, '["sub"]', 'https://cp.example', 300, 0, NULL, NULL);
INSERT INTO icon_records (url, last_accessed) VALUES ('https://example.com/a.png', 1760000000000), ('data:image/png;base64,AA==', 1760000000001);
INSERT INTO clash_providers (id, kind, label, url, behavior, format, "order") VALUES
 (1, 'rule', 'Ads', 'https://example.com/ads.yaml', 'domain', 'yaml', 1), (2, 'proxy', 'Nodes', 'https://example.com/n', NULL, NULL, NULL), (3, 'rule', 'Local', '', NULL, NULL, 0);
INSERT INTO custom_proxies (id, profile_id, definition, "order") VALUES
 (1, NULL, '{"name":"App","type":"ss","port":443}', 'a0'), (2, 1, '{"name":"Profile","type":"ss"}', 'a1'), (3, 99, '{"name":"Orphan","type":"ss"}', NULL);
PRAGMA user_version = 10;

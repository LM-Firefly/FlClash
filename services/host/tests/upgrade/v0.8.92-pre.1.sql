CREATE TABLE "profiles" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "current_group_name" TEXT NULL, "url" TEXT NOT NULL, "last_update_date" INTEGER NULL, "overwrite_type" TEXT NOT NULL, "script_id" INTEGER NULL, "auto_update_duration_millis" INTEGER NOT NULL, "subscription_info" TEXT NULL, "auto_update" INTEGER NOT NULL CHECK ("auto_update" IN (0, 1)), "selected_map" TEXT NOT NULL, "unfold_set" TEXT NOT NULL, "order" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "scripts" ("id" INTEGER NOT NULL, "label" TEXT NOT NULL, "last_update_time" INTEGER NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "rules" ("id" INTEGER NOT NULL, "value" TEXT NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "profile_rule_mapping" ("id" TEXT NOT NULL, "profile_id" INTEGER NULL REFERENCES profiles (id) ON DELETE CASCADE, "rule_id" INTEGER NOT NULL REFERENCES rules (id) ON DELETE CASCADE, "scene" TEXT NULL, "order" TEXT NULL, PRIMARY KEY ("id"));
CREATE INDEX idx_profile_scene_order ON profile_rule_mapping (profile_id, scene, "order");
INSERT INTO profiles (id, label, url, overwrite_type, script_id, last_update_date, auto_update_duration_millis, subscription_info, auto_update, selected_map, unfold_set, "order") VALUES
 (1, 'Sub', 'https://example.com/sub', 'standard', NULL, 1760000000, 86400000, '{"upload":1,"download":2,"total":3,"expire":4}', 1, '{"Select":"HK"}', '["Select"]', 1),
 (2, 'File', '', 'script', 5, NULL, 86400000, NULL, 0, '{}', '[]', 0),
 (3, 'Gone script', 'https://example.com/b', 'script', 9, 1760000001, 3600000, NULL, 1, '{}', '[]', NULL);
INSERT INTO scripts (id, label, last_update_time) VALUES (5, 'Script', 1760000000), (4, 'Unused', 1760000001);
INSERT INTO rules (id, value) VALUES
 (10, 'DOMAIN-SUFFIX,example.com,DIRECT'),
 (11, ' ip-cidr , 10.0.0.0/8 , REJECT , no-resolve , src '),
 (12, 'RULE-SET,ads,REJECT,no-resolve'),
 (13, 'MATCH,Proxy'),
 (14, 'AND,((DOMAIN,a.example),(NETWORK,UDP)),REJECT'),
 (15, 'SUB-RULE,(NETWORK,tcp),sub'),
 (16, ''),
 (17, 'UNHEARD-OF,a.example,DIRECT'),
 (18, 'PROCESS-NAME,微信,代理'),
 (19, 'DOMAIN'),
 (20, 'DOMAIN,,'),
 (21, ' domain﻿,　b.example ,DIRECT '),
 (22, 'NOT,((DOMAIN,c.example))'),
 (23, 'GEOIP,CN,DIRECT,NO-RESOLVE'),
 (24, 'MATCH'),
 (25, 'AND'),
 (30, 'DOMAIN,added.example,REJECT'),
 (31, 'DOMAIN,unlinked.example,REJECT');
INSERT INTO rules (id, value) WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 130) SELECT 1000 + i, 'DOMAIN,host' || i || '.example,DIRECT' FROM n;
INSERT INTO profile_rule_mapping (id, profile_id, rule_id, scene, "order") SELECT CAST(id AS TEXT), NULL, id, NULL, printf('a%03d', id) FROM rules WHERE id NOT IN (30, 31);
INSERT INTO profile_rule_mapping (id, profile_id, rule_id, scene, "order") VALUES
 ('1_30_added', 1, 30, 'added', 'a0'), ('2_30_added', 2, 30, 'added', NULL),
 ('1_10_disabled', 1, 10, 'disabled', NULL), ('1_31_disabled', 1, 31, 'disabled', NULL),
 ('2_11_other', 2, 11, 'other', 'a0'),
 ('99_12_added', 99, 12, 'added', 'a0'), ('gone', NULL, 404, NULL, 'a0');
PRAGMA user_version = 1;

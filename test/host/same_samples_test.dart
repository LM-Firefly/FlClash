import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Object? _sample(String name) =>
    json.decode(File('services/host/tests/$name.json').readAsStringSync());

Iterable<Map<String, Object?>> _cases(String name) =>
    (_sample(name)! as List).cast<Map<String, Object?>>();

Object? _plain(Object? value) => json.decode(json.encode(value));

/// `services/host/src/tests/same.rs` reads the same samples.
void main() {
  test('settings start from the defaults of the Core', () {
    final core = _sample('core_defaults')! as Map<String, Object?>;
    // The Core leaves these unset, and the app always sends the device.
    const own = {
      'dns.cache-algorithm',
      'dns.cache-max-size',
      'tun.device',
      'tun.route-address',
      'tun.route-exclude-address',
      'tun.mtu',
      'tun.congestion-controller',
    };
    void compare(String path, Object? app, Object? core) {
      if (own.contains(path)) return;
      if (app is Map && core is Map) {
        for (final MapEntry(:key, :value) in app.entries) {
          expect(
            core.containsKey(key) || own.contains('$path.$key'),
            isTrue,
            reason: '$path.$key',
          );
          compare('$path.$key', value, core[key]);
        }
      } else if (core == null) {
        expect(app, isEmpty, reason: path);
      } else {
        expect(app, core, reason: path);
      }
    }

    final app = {
      'dns': const Dns(),
      'sniffer': const Sniffer(),
      'ntp': const Ntp(),
      'tun': const Tun(),
    };
    for (final MapEntry(:key, :value) in app.entries) {
      compare(key, _plain(value), core[key]);
    }
    expect({
      for (final MapEntry(:key, :value) in defaultGeoXUrl.entries)
        key.configKey: value,
    }, core['geox-url']);
    expect(defaultTestUrl, core['test-url']);
  });

  test('a rule is read as the host reads it', () {
    for (final sample in _cases('rule_texts')) {
      final text = sample['text']! as String;
      final rule = Rule.parse(text, id: 1);
      expect(
        {
          'action': rule.ruleAction.name,
          'content': ?rule.content,
          'target': ?rule.ruleTarget,
          'provider': ?rule.ruleProvider,
          'sub_rule': ?rule.subRule,
          if (rule.noResolve) 'no_resolve': true,
          if (rule.src) 'src': true,
        },
        sample['rule'],
        reason: text,
      );
    }
  });

  test('a rule set opens the file the host keeps it in', () {
    for (final sample in _cases('rule_set_files')) {
      final ruleSet = ClashProvider(
        id: sample['id']! as int,
        label: '',
        url: sample['url']! as String,
      );
      expect(
        p.posix.joinAll([
          providersDirectoryName,
          rulesProviderDirectoryName,
          ruleSet.fileName,
        ]),
        sample['file'],
      );
    }
  });

  test('a group shows what the host writes', () {
    for (final sample in _cases('group_definitions')) {
      final row = sample['row']! as Map<String, Object?>;
      final group = proxyGroupOf({...row, 'id': 1, 'profile_id': 1});
      expect(
        _plain(group.definition),
        sample['made'],
        reason: sample['name']! as String,
      );
    }
  });
}

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../drift/indexing.dart';
import 'state_commands.dart';

void main() {
  test('order', () {
    expectStateSample('order', [
      for (final (low, high) in const [
        (null, null),
        (null, 'a0'),
        (null, 'a0V'),
        (null, 'Zz'),
        (null, 'Y00'),
        (null, 'b00'),
        (null, 'A00000000000000000000000000V'),
        ('a0', null),
        ('az', null),
        ('Zz', null),
        ('Yzz', null),
        ('zzzzzzzzzzzzzzzzzzzzzzzzzzz', null),
        ('a0', 'a1'),
        ('a0', 'a2'),
        ('a0', 'a0V'),
        ('a0V', 'a1'),
        ('a0V', 'a0W'),
        ('a0z', 'a1'),
        ('Zz', 'a0'),
        ('Zz', 'a01'),
        ('a1', 'b00'),
      ])
        for (final count in [1, 2, 7])
          {
            'low': low,
            'high': high,
            'count': count,
            'keys': indexing.generateNKeysBetween(low, high, count),
          },
      for (final (low, high) in const [
        ('a1', 'a0'),
        ('a0', 'a0'),
        ('a00', null),
        ('', null),
        (null, 'b0'),
        (null, '-1'),
      ])
        {'low': low, 'high': high, 'count': 1, 'keys': _keysOrNull(low, high)},
    ]);
  });

  testStateCommands({
    'rule-add': (container) {
      final added = [
        ruleOf(34, 'GEOIP,cn,DIRECT'),
        ruleOf(35, 'NETWORK,udp,Auto'),
      ];
      final global = ruleOf(43, 'RULE-SET,ads,REJECT');
      container.read(profileRulesProvider(2).notifier).putAll(added);
      container.read(globalRulesProvider.notifier).put(global);
      return null;
    },
    'rule-copy': (container) {
      final copies = {
        31: ruleOf(36, 'DOMAIN-SUFFIX,example.org,Auto'),
        33: ruleOf(37, 'MATCH,Auto'),
      };
      container.read(profileRulesProvider(2).notifier).insertAfterEach(copies);
      return null;
    },
    'rule-edit': (container) {
      container
          .read(profileRulesProvider(2).notifier)
          .put(ruleOf(32, 'SUB-RULE,(NETWORK,tcp),lan'));
      return null;
    },
    'rule-move': (container) {
      container.read(profileRulesProvider(2).notifier).order(2, 0);
      container.read(globalRulesProvider.notifier).order(0, 1);
      return null;
    },
    'rule-delete': (container) {
      container.read(globalRulesProvider.notifier).delAll([41, 42]);
      return null;
    },
    'rule-replace': (container) {
      final next = [ruleOf(38, 'DOMAIN,c.example,Auto'), rules.last];
      container.read(profileRulesProvider(2).notifier).setAll(next);
      return null;
    },
    'rule-disable': (container) {
      container.read(profileDisabledRuleIdsProvider(2).notifier)
        ..put(42)
        ..del(41);
      return null;
    },
    'group-add': (container) {
      const added = ProxyGroup(
        id: 25,
        name: 'New',
        type: GroupType.Fallback,
        proxies: ['HK'],
        icon: 'https://icons.example/new.png',
      );
      container.read(proxyGroupsProvider(2).notifier).put(added);
      return null;
    },
    'group-copy': (container) {
      final copies = {
        21: auto.copyWith(id: 26, name: 'Auto(1)'),
        23: media.copyWith(id: 27, name: 'Media(1)'),
      };
      container.read(proxyGroupsProvider(2).notifier).insertAfterEach(copies);
      return null;
    },
    'group-rename': (container) {
      container
          .read(proxyGroupsProvider(2).notifier)
          .put(
            auto.copyWith(
              name: 'A, b%',
              interval: null,
              tolerance: 50,
              proxies: const ['JP'],
            ),
          );
      return null;
    },
    'group-edit': (container) {
      container
          .read(proxyGroupsProvider(2).notifier)
          .put(
            media.copyWith(
              type: GroupType.LoadBalance,
              strategy: LoadBalanceStrategy.roundRobin,
              use: null,
              icon: 'https://icons.example/media.png',
            ),
          );
      return null;
    },
    'group-move': (container) {
      container.read(proxyGroupsProvider(2).notifier).order(0, 1);
      return null;
    },
    'group-delete': (container) {
      container.read(proxyGroupsProvider(2).notifier).delAll([22, 23]);
      return null;
    },
  });
}

List<String?>? _keysOrNull(String? low, String? high) {
  try {
    return indexing.generateNKeysBetween(low, high, 1);
  } catch (_) {
    return null;
  }
}

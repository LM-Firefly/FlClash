import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/custom_profile_fakes.dart';
import '../helpers/host.dart';
import '../helpers/test_profiles.dart';

class _PendingRules extends ProfileRules {
  _PendingRules(this.rules);

  final Future<List<Rule>> rules;

  @override
  Stream<List<Rule>> build(int profileId) => Stream.fromFuture(rules);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  const profileId = 1;
  // The host reads the same samples.
  final cases = jsonDecode(
    File('services/host/tests/named_proxies.json').readAsStringSync(),
  );

  for (final sample in (cases as List).cast<Map<String, dynamic>>()) {
    test('a custom profile takes: ${sample['name']}', () async {
      final store = await useTestHost();
      await store.putProfiles([
        Profile(
          id: profileId,
          label: 'Custom',
          overrides: ProfileOverrides.fromJson({
            ...?sample['overrides'] as Map<String, dynamic>?,
            'profile-proxies': sample['profile'],
          }),
          type: .custom,
          autoUpdateDuration: Duration.zero,
        ),
      ]);
      await store.putProxies([
        for (final (i, name) in (sample['proxies'] as List).indexed)
          CustomProxy(id: i + 1, definition: {'name': name, 'type': 'ss'}),
      ]);
      await store.putGroups(profileId, [
        for (final (i, group) in (sample['groups'] as List).indexed)
          ProxyGroup.fromJson({
            'id': i + 1,
            'name': group['name'],
            'type': group['type'],
            'proxies': group['proxies'],
            ...group['definition'] as Map<String, dynamic>,
          }),
      ]);
      for (final MapEntry(:key, :value)
          in (sample['dialers'] as Map<String, dynamic>).entries) {
        await store.putDialer(profileId, int.parse(key), value as String);
      }
      await store.putRules([
        for (final (i, target) in (sample['rules'] as List? ?? []).indexed)
          Rule(id: i + 1, content: 'a.example', ruleTarget: target as String),
      ], profileId: profileId);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(customProfileIssuesProvider(profileId), (_, _) {});
      await pumpEventQueue();

      final data = container.read(customProfileDataProvider(profileId))!;
      expect(data.namedProxies, unorderedEquals(sample['named'] as List));
      final issues = container
          .read(customProfileIssuesProvider(profileId))
          .dialers;
      expect([
        for (final MapEntry(:key, :value) in issues.entries)
          if (value.any((issue) => issue is DialerLoopIssue))
            (sample['proxies'] as List)[key - 1],
      ], sample['looping']);
    });
  }

  test('nothing looks unused until the rules load', () async {
    final rules = Completer<List<Rule>>();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        clashProvidersProvider.overrideWith(EmptyClashProviders.new),
        profileRulesProvider.overrideWith2((_) => _PendingRules(rules.future)),
        noOverrideNames,
        customProxiesProvider.overrideWith(
          () => FixedCustomProxies(const [
            CustomProxy(id: 1, definition: {'name': 'Ruled', 'type': 'ss'}),
          ]),
        ),
        proxyDialersProvider.overrideWith2((_) => EmptyProxyDialers()),
        proxyGroupsProvider.overrideWith2((_) => EmptyProxyGroups()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(customProfileDataProvider(profileId), (_, _) {});
    await pumpEventQueue();
    expect(container.read(customProfileDataProvider(profileId)), isNull);

    rules.complete(const [Rule(id: 1, content: 'x', ruleTarget: 'Ruled')]);
    await pumpEventQueue();
    final data = container.read(customProfileDataProvider(profileId))!;
    expect(data.usedProxies, {'Ruled'});
  });

  test('an import lists the proxies it brings, reused ones too, until the next '
      'one', () async {
    loadAppLocalizations(const Locale('en'));
    final store = await useTestHost();
    await store.putProfiles([
      const Profile(
        id: profileId,
        label: 'Custom',
        type: .custom,
        autoUpdateDuration: Duration.zero,
      ),
    ]);
    await store.putProxies([
      const CustomProxy(
        id: 5,
        definition: {'name': 'HK', 'type': 'ss', 'server': 'hk.example.com'},
      ),
    ]);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(customProfileDataProvider(profileId), (_, _) {});
    await pumpEventQueue();
    final action = container.read(profilesActionProvider.notifier);
    Future<void> bring(List<String> proxies) async {
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxies:
${proxies.join('\n')}
proxy-groups:
  - {name: All, type: select, include-all-proxies: true}
rules:
  - MATCH,New
'''),
      );
      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();
    }

    String node(String name, String server) =>
        '  - {name: $name, type: ss, server: $server, port: 1, '
        'cipher: none, password: p}';
    Set<String> named() =>
        container.read(customProfileDataProvider(profileId))!.namedProxies;

    await bring([
      '  - {name: HK, type: ss, server: hk.example.com}',
      node('New', 'new.example.com'),
    ]);
    expect(named(), {'HK', 'New'});

    final added = (await host.client.customProxies()).singleWhere(
      (proxy) => proxy.name == 'New',
    );
    await host.client.tell('proxies.update', {
      'id': added.id,
      'set': {'definition/name': 'Renamed'},
    });
    await pumpEventQueue();
    expect(named(), {'HK', 'Renamed'});

    await host.client.tell('proxies.delete', {
      'ids': [added.id],
    });
    await pumpEventQueue();
    expect(named(), {'HK'});

    await bring([node('New', 'other.example.com')]);
    expect(named(), {'New'});

    final onlyKept = await action.readCustomImport(
      profileId,
      utf8.encode('proxies:\n  - {name: HK, type: ss, server: hk.example.com}'),
    );
    await action.importCustomProfile(profileId, onlyKept);
    await pumpEventQueue();
    expect(
      container.read(profileProvider(profileId))!.overrides.profileProxies,
      [5],
    );
  });
}

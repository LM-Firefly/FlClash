import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

import '../drift/database.dart' show Database;
import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import 'state_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an earlier build reads what the host wrote', () async {
    final store = await useSeededHost();
    await store.putProfiles([airport.copyWith(id: 5, label: 'New', order: 4)]);
    await store.putScripts([localScript.copyWith(id: 9, label: 'New')]);
    await store.putRuleSets([lan.copyWith(id: 63, label: 'new')]);
    await store.putModules([localModule.copyWith(id: 73, name: 'New')]);
    await store.putIconSets([icons.first.copyWith(id: 83, name: 'New')]);
    await store.putRules([ruleOf(48, 'DOMAIN,new.example,HK')], profileId: 2);
    await store.putGroups(2, [auto.copyWith(id: 29, name: 'New')]);
    await store.putProxies([
      const CustomProxy(id: 53, definition: {'name': 'SG', 'type': 'direct'}),
    ]);
    await store.putDialer(2, 53, 'New');
    final copy = join(store.home.path, 'copy');
    store.sql('VACUUM INTO ?', [copy]);

    final database = Database.onFile(File(copy));
    addTearDown(database.close);
    final read = await database.readSnapshot(includeIconSets: true);

    expect(read.complete, isTrue);
    expect(read.profiles, unorderedEquals(store.profiles));
    expect(read.scripts, await host.client.scripts());
    expect(read.clashProviders, await host.client.ruleSets());
    expect(read.mitmModules, await host.client.mitmModules());
    expect(read.iconSets, await host.client.iconSets());
    expect(read.customProxies, await host.client.customProxies());
    for (final id in [null, 2, 3, 4]) {
      expect(
        read.rules.where((rule) => rule.profileId == id),
        id == null
            ? await host.client.globalRules()
            : await host.client.profileRules(id),
      );
    }
    for (final id in [2, 3]) {
      expect(
        read.proxyGroups.where((group) => group.profileId == id),
        await host.client.proxyGroups(id),
      );
      expect({
        for (final dialer in read.proxyDialers)
          if (dialer.profileId == id) dialer.proxyId: dialer.target,
      }, await host.client.dialers(id));
    }
    expect([
      for (final rule in read.disabledRules)
        if (rule.profileId == 2) rule.ruleId,
    ], await host.client.disabledRuleIds(2));
  });

  group('an install from before there was a database', () {
    Map<String, Object?> config() => {
      'proxiesStyle': <String, Object?>{},
      'scripts': [
        {'id': 's1', 'label': 'Script', 'content': 'body'},
      ],
      'rules': [
        {'id': 'g1', 'value': 'DOMAIN,global.example,DIRECT'},
      ],
      'profiles': [
        {
          'id': 'p1',
          'label': 'Old',
          'url': 'https://example.com/sub',
          'autoUpdateDuration': 0,
          'overwrite': {
            'type': 'standard',
            'standardOverwrite': {
              'addedRules': [
                {'id': 'r1', 'value': 'DOMAIN,own.example,DIRECT'},
              ],
              'disabledRuleIds': ['g1'],
            },
          },
        },
      ],
    };

    setUp(() async {
      final home = await Directory.systemTemp.createTemp('earlier_build');
      addTearDown(() => home.delete(recursive: true));
      await useAppPaths(home);
      File(await appPath.getProfilePath('p1'))
        ..createSync(recursive: true)
        ..writeAsStringSync('proxies: []');
    });

    test('keeps its profiles, rules and scripts', () async {
      final store = await useTestHost({'config': json.encode(config())});

      final migrated = store.profiles.single;
      expect(
        (migrated.label, migrated.url),
        ('Old', 'https://example.com/sub'),
      );
      expect(await (await migrated.file).readAsString(), 'proxies: []');
      final script = (await host.client.scripts()).single;
      expect((script.label, await script.content), ('Script', 'body'));
      final global = (await host.client.globalRules()).single;
      expect(global.content, 'global.example');
      expect(
        (await host.client.profileRules(migrated.id)).single.content,
        'own.example',
      );
      expect(await host.client.disabledRuleIds(migrated.id), [global.id]);
      expect(store.stored['version'], 1);
      expect(store.storedConfig, isNot(contains('profiles')));
    });
  });
}

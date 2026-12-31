import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const profileId = 1;
  const standardProfileId = 2;
  const otherCustomId = 4;
  const rules = ClashProvider(
    id: 11,
    label: 'Ad block',
    behavior: RuleProviderBehavior.domain,
    format: RuleProviderFormat.text,
  );

  late Directory home;
  late TestState store;
  late ProviderContainer container;

  setUpAll(() async {
    home = Directory.systemTemp.createTempSync('flclash-providers-action-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() async {
    store = await useTestHost();
    const profile = Profile(
      id: profileId,
      label: 'Custom',
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
    );
    const standardProfile = Profile(
      id: standardProfileId,
      label: 'Standard',
      autoUpdateDuration: Duration.zero,
    );
    const otherCustom = Profile(
      id: otherCustomId,
      label: 'Other custom',
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
    );
    for (final item in [profile, standardProfile, otherCustom]) {
      await store.putProfiles([item]);
    }
    final cacheRoot = Directory(await appPath.providerCacheRootPath);
    if (cacheRoot.existsSync()) cacheRoot.deleteSync(recursive: true);
    final mocks = coreMocks();
    container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.listen(currentProfileProvider, (_, _) {});
    container.read(currentProfileIdProvider.notifier).value = profileId;
    container.listen(clashProvidersProvider, (_, _) {});
    await pumpEventQueue();
  });

  ClashProvidersAction action() =>
      container.read(clashProvidersActionProvider.notifier);

  Future<void> useIn(int owner, String name, {required int id}) async {
    await store.putGroups(owner, [
      ProxyGroup(
        id: id,
        name: 'Auto $id',
        type: GroupType.URLTest,
        use: [name],
      ),
    ]);
  }

  Future<void> ruleSetIn(int owner, String name, {required int id}) async {
    await store.putRules([
      Rule(
        id: id,
        ruleAction: RuleAction.RULE_SET,
        ruleProvider: name,
        ruleTarget: 'DIRECT',
      ),
    ], profileId: owner);
  }

  Future<String?> ruleSetOf(int owner) async =>
      (await host.client.profileRules(owner)).single.ruleProvider;

  test('a rule set a rule still references is deleted', () async {
    await ruleSetIn(profileId, 'Ad block', id: 30);
    await store.putRuleSets([rules]);
    await pumpEventQueue();

    action().delProvider(rules);
    await pumpEventQueue();

    expect(await host.client.ruleSets(), isEmpty);
  });

  test('a rule set names every custom profile whose rules use it', () async {
    await ruleSetIn(profileId, 'Ad block', id: 30);
    await ruleSetIn(standardProfileId, 'Ad block', id: 31);
    await ruleSetIn(otherCustomId, 'Ad block', id: 32);

    expect((await action().profilesUsing(rules)).map((profile) => profile.id), [
      profileId,
      otherCustomId,
    ]);
  });

  test('a rule set only a custom profile\'s DNS names is in use', () async {
    container
        .read(profilesProvider.notifier)
        .updateProfile(
          profileId,
          (profile) => profile.copyWith(
            overrides: const ProfileOverrides(
              dns: Dns(
                nameserverPolicy: ServerPolicy({
                  'rule-set:Ad block': '223.5.5.5',
                }),
              ),
              dnsOverrideKeys: {DnsOverrideKey.nameserverPolicy},
            ),
          ),
        );

    expect((await action().profilesUsing(rules)).map((profile) => profile.id), [
      profileId,
    ]);
  });

  test('renaming a rule set renames it in every custom profile', () async {
    await ruleSetIn(profileId, 'Ad block', id: 30);
    await ruleSetIn(otherCustomId, 'Ad block', id: 31);
    await ruleSetIn(standardProfileId, 'Ad block', id: 32);
    container
        .read(profilesProvider.notifier)
        .updateProfile(
          otherCustomId,
          (profile) => profile.copyWith(
            overrides: const ProfileOverrides(
              sniffer: Sniffer(forceDomain: ['rule-set:Ad block']),
              snifferOverrideKeys: {SnifferOverrideKey.forceDomain},
            ),
          ),
        );
    await store.putRuleSets([rules]);
    await pumpEventQueue();

    await action().change(rules.copyWith(label: 'Renamed'), previous: rules);
    await pumpEventQueue();

    expect(await ruleSetOf(profileId), 'Renamed');
    expect(await ruleSetOf(otherCustomId), 'Renamed');
    expect(await ruleSetOf(standardProfileId), 'Ad block');
    expect(
      container
          .read(profilesProvider)
          .getProfile(otherCustomId)!
          .overrides
          .sniffer
          .forceDomain,
      ['rule-set:Renamed'],
    );
  });

  group('what a delete names', () {
    ProfilesAction profiles() =>
        container.read(profilesActionProvider.notifier);

    Future<void> targetIn(int owner, String target, {required int id}) =>
        store.putRules([
          Rule(id: id, content: 'x', ruleTarget: target),
        ], profileId: owner);

    test('a local proxy is used by the custom profiles naming it where no '
        'group of theirs takes the name', () async {
      await targetIn(profileId, 'HK', id: 30);
      await targetIn(standardProfileId, 'HK', id: 31);
      await targetIn(otherCustomId, 'HK', id: 32);
      await store.putGroups(otherCustomId, [
        const ProxyGroup(
          id: 40,
          name: 'HK',
          type: GroupType.Selector,
          proxies: ['DIRECT'],
        ),
      ]);

      expect(
        (await profiles().proxyUsers({'HK'})).map((profile) => profile.id),
        [profileId],
      );
      expect(await profiles().proxyUsers({'US'}), isEmpty);
    });
  });

  test('a rename follows the custom profiles and leaves a standard extension '
      'naming its own set', () async {
    await store.putRuleSets([rules]);
    await ruleSetIn(profileId, 'Ad block', id: 30);
    await ruleSetIn(standardProfileId, 'Ad block', id: 31);
    await pumpEventQueue();

    await action().change(
      rules.copyWith(label: 'Renamed "rules"'),
      previous: rules,
    );
    await pumpEventQueue();

    expect((await host.client.ruleSets()).single.label, 'Renamed "rules"');
    expect(await ruleSetOf(profileId), 'Renamed "rules"');
    expect(await ruleSetOf(standardProfileId), 'Ad block');
  });

  test(
    'the host reads what a set holds, and a rename alone is an edit',
    () async {
      final asked = <(String, JsonMap, String?)>[];
      for (final method in ['add', 'move', 'rewrite_rule_set']) {
        store.run.answers['resources.$method'] = (params) async {
          final file = params.remove('file') as String?;
          final text = file == null
              ? null
              : File(join(await appPath.homeDirPath, file)).readAsStringSync();
          asked.add((method, params, text));
          return null;
        };
      }
      const remote = ClashProvider(
        id: 41,
        label: 'Remote',
        url: 'https://a.test/r',
      );
      await store.putRuleSets([rules]);
      await pumpEventQueue();

      await action().add(remote);
      await action().add(rules, content: 'a.test'.codeUnits);
      final moved = remote.copyWith(url: 'https://b.test/r');
      await action().change(moved, previous: remote);
      await action().change(moved.copyWith(label: 'New'), previous: remote);
      await action().change(
        rules,
        previous: rules,
        content: 'b.test'.codeUnits,
      );
      await action().change(rules.copyWith(label: 'New'), previous: rules);
      await pumpEventQueue();

      const item = {'kind': 'rule_set', 'id': 41};
      expect(
        asked,
        [
          ('add', {'kind': 'rule_set', 'row': ruleSetRow(remote)}, null),
          ('add', {'kind': 'rule_set', 'row': ruleSetRow(rules)}, 'a.test'),
          ('move', {'item': item, 'url': moved.url}, null),
          ('move', {'item': item, 'url': moved.url, 'name': 'New'}, null),
          ('rewrite_rule_set', {'id': rules.id}, 'b.test'),
        ].map((call) => (call.$1, equals(call.$2), call.$3)).map(_callIs),
      );
      expect((await host.client.ruleSets()).single.label, 'New');
    },
  );

  test('only an app-level remote set is found by the file it loads', () async {
    const remote = ClashProvider(
      id: 44,
      label: 'Remote',
      url: 'https://example.com/r.list',
      behavior: RuleProviderBehavior.domain,
      format: RuleProviderFormat.text,
    );
    await store.putRuleSets([remote, rules]);

    Future<ExternalProvider> loaded(
      Future<String> path, {
      String type = 'Rule',
      String vehicleType = 'File',
    }) async => ExternalProvider(
      name: 'Remote',
      type: type,
      path: await path,
      count: 1,
      vehicleType: vehicleType,
      updateAt: DateTime(2026),
    );

    expect(await action().remoteProviderOf(await loaded(remote.path)), remote);
    expect(
      await action().remoteProviderOf(
        await loaded(remote.path.then((path) => '$path.mrs')),
      ),
      isNull,
    );
    expect(await action().remoteProviderOf(await loaded(rules.path)), isNull);
    expect(
      await action().remoteProviderOf(
        await loaded(remote.path, vehicleType: 'HTTP'),
      ),
      isNull,
    );
  });

  group('a profile as a provider', () {
    const home = Profile(
      id: 3,
      label: 'Home',
      autoUpdateDuration: Duration.zero,
    );

    setUp(() async {
      await container.read(profilesProvider.notifier).put(home);
      await useIn(profileId, 'Home', id: 20);
      await useIn(otherCustomId, 'Home', id: 21);
    });

    ProfilesAction profiles() =>
        container.read(profilesActionProvider.notifier);

    test('is used by the custom profiles its label reaches', () async {
      expect(
        (await profiles().providerUsers(home)).map((profile) => profile.id),
        [profileId, otherCustomId],
      );
    });

    test('a custom profile is never one, even under a label in use', () async {
      final custom = container
          .read(profilesProvider)
          .singleWhere((profile) => profile.id == profileId);
      await useIn(otherCustomId, custom.realLabel, id: 22);

      expect(await profiles().providerUsers(custom), isEmpty);
    });
  });
}

Matcher _callIs((String, Matcher, String?) call) =>
    isA<(String, JsonMap, String?)>()
        .having((it) => it.$1, 'method', call.$1)
        .having((it) => it.$2, 'params', call.$2)
        .having((it) => it.$3, 'file', call.$3);

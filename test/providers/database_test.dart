import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

/// The notifiers of `lib/providers/database.dart` over the real host: what they
/// show before it answers, what they show after, and what is left of a change
/// it refuses.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const profileId = 1;

  late TestState store;
  late ProviderContainer container;

  Profile profile(int id, {String label = '', int? order}) => Profile(
    id: id,
    label: label,
    autoUpdateDuration: Duration.zero,
    order: order,
  );

  useTemporaryAppPaths();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    store = await useTestHost();
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  /// Subscribes to [provider] so it survives auto-dispose for the whole test,
  /// then waits for the backing drift stream to deliver its first row set.
  Future<void> keepAlive(ProviderListenable<Object?> provider) async {
    container.listen(provider, (_, _) {});
    await pumpEventQueue();
  }

  /// Most call sites wrap the persist step in `unawaited(...)`, so the failure
  /// never reaches the caller: the notifier logs it, and only after the
  /// rollback has already restored the snapshot.
  Future<void> captureWriteFailure(void Function() body) {
    final reported = Completer<void>();
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message?.contains('Optimistic database write failed') ?? false) {
        if (!reported.isCompleted) reported.complete();
      }
    };
    addTearDown(() => debugPrint = print);
    body();
    return reported.future.timeout(const Duration(seconds: 5));
  }

  /// The host does not notice, so the notifiers keep their last good rows,
  /// which lets a test see the rolled-back state rather than an error.
  Future<void> breakTable(String table) async => store.sql('DROP TABLE $table');

  group('Profiles', () {
    late Profiles notifier;

    setUp(() async {
      await keepAlive(profilesProvider);
      notifier = container.read(profilesProvider.notifier);
    });

    List<Profile> read() => container.read(profilesProvider);

    test('a saved profile shows once the save completes', () async {
      await notifier.save(profile(1, label: 'First'));

      final rows = store.profiles;
      expect(rows.single.label, 'First');
      expect(read().single.label, 'First');
    });

    test(
      'put de-duplicates a label already taken by another profile',
      () async {
        await notifier.put(profile(1, label: 'Shared'));
        await pumpEventQueue();

        await notifier.put(profile(2, label: 'Shared'));
        await pumpEventQueue();

        final labels = read().map((item) => item.label).toSet();
        expect(labels, {'Shared', 'Shared(1)'});
      },
    );

    test('put falls back to the id when the profile has no label', () async {
      // Profile.normal() leaves the label empty when the download exposed no
      // filename, and only the host names it.
      await notifier.put(profile(42));
      await pumpEventQueue();

      expect(read().single.label, '42');
      final rows = store.profiles;
      expect(rows.single.label, '42');
    });

    test(
      'put keeps the label when the same profile is written again',
      () async {
        await notifier.put(profile(1, label: 'Stable'));
        await pumpEventQueue();

        await notifier.put(profile(1, label: 'Stable'));
        await pumpEventQueue();

        expect(read().single.label, 'Stable');
      },
    );

    Profile custom(int id) =>
        profile(id, label: 'Custom $id').copyWith(type: ProfileType.custom);

    test(
      'a new label follows into the groups of every custom profile',
      () async {
        await notifier.put(profile(1, label: 'Home'));
        for (final id in [2, 3]) {
          await notifier.put(custom(id));
        }
        await pumpEventQueue();
        for (final id in [2, 3]) {
          await store.putGroups(id, [
            ProxyGroup(
              id: id,
              name: 'Group',
              type: GroupType.Selector,
              use: const ['Home', 'Other'],
            ),
          ]);
        }

        await notifier.put(profile(1, label: 'Away'));
        await pumpEventQueue();

        Future<List<String>?> use(int id) async =>
            (await host.client.proxyGroups(id)).single.use;
        expect(await use(2), ['Away', 'Other']);
        expect(await use(3), ['Away', 'Other']);
      },
    );

    test('a new label follows into the provider options of every custom '
        'profile', () async {
      const options = ProxyProviderOptions(filter: 'HK');
      await notifier.put(profile(1, label: 'Home'));
      for (final id in [2, 3]) {
        await notifier.put(
          custom(id).copyWith(
            overrides: const ProfileOverrides(
              proxyProviders: {'Home': options},
            ),
          ),
        );
      }
      await pumpEventQueue();

      await notifier.put(profile(1, label: 'Away'));
      await pumpEventQueue();

      Map<String, ProxyProviderOptions> optionsOf(int id) =>
          read().firstWhere((item) => item.id == id).overrides.proxyProviders;
      expect(optionsOf(2), {'Away': options});
      expect(optionsOf(3), {'Away': options});
      final rows = store.profiles;
      expect(rows.firstWhere((item) => item.id == 3).overrides.proxyProviders, {
        'Away': options,
      });
    });

    test('a custom profile is never a provider, so its label renames '
        'nothing', () async {
      await notifier.put(custom(2));
      await pumpEventQueue();
      await store.putGroups(2, [
        const ProxyGroup(
          id: 9,
          name: 'Group',
          type: GroupType.Selector,
          use: ['Custom 2'],
        ),
      ]);

      await notifier.put(custom(2).copyWith(label: 'Renamed'));
      await pumpEventQueue();

      final group = (await host.client.proxyGroups(2)).single;
      expect(group.use, ['Custom 2']);
    });

    test('a profile the host refuses never shows', () async {
      await notifier.put(profile(1, label: 'Kept'));
      await pumpEventQueue();
      await breakTable('profiles');

      final failure = captureWriteFailure(
        () => notifier.put(profile(2, label: 'Lost')),
      );

      await failure;
      expect(read().map((item) => item.id), [1]);
    });

    test('a new name shows with the names that follow it', () async {
      const options = ProxyProviderOptions(filter: 'HK');
      await notifier.put(profile(1, label: 'Home'));
      await notifier.put(
        custom(2).copyWith(
          overrides: const ProfileOverrides(proxyProviders: {'Home': options}),
        ),
      );
      await pumpEventQueue();
      final shown = <(String, String)>[];
      container.listen(profilesProvider, (_, next) {
        shown.add((
          next.first.label,
          next.last.overrides.proxyProviders.keys.single,
        ));
      });

      await notifier.save(profile(1, label: 'Away'));

      expect(shown, [('Away', 'Away')]);
    });

    test('del awaits the write and rethrows after rolling back', () async {
      await notifier.put(profile(1, label: 'Kept'));
      await pumpEventQueue();
      await breakTable('profiles');

      await expectLater(notifier.del(1), throwsA(isA<Exception>()));
      expect(read().map((item) => item.id), [1]);
    });

    test('del removes the row when the write succeeds', () async {
      await notifier.put(profile(1, label: 'Gone'));
      await pumpEventQueue();

      await notifier.del(1);
      await pumpEventQueue();

      expect(read(), isEmpty);
      expect(store.profiles, isEmpty);
    });

    test('updateProfile ignores an id that is not in state', () async {
      await notifier.put(profile(1, label: 'Only'));
      await pumpEventQueue();

      notifier.updateProfile(404, (item) => item.copyWith(label: 'Never'));
      await pumpEventQueue();

      expect(read().single.label, 'Only');
    });

    test('updateProfile applies the builder and persists it', () async {
      await notifier.put(profile(1, label: 'Before'));
      await pumpEventQueue();

      notifier.updateProfile(1, (item) => item.copyWith(label: 'After'));
      expect(read().single.label, 'After');
      await pumpEventQueue();

      final rows = store.profiles;
      expect(rows.single.label, 'After');
    });

    test(
      'updateProfile restores the previous list when the write fails',
      () async {
        await notifier.put(profile(1, label: 'Before'));
        await pumpEventQueue();
        await breakTable('profiles');

        final failure = captureWriteFailure(
          () => notifier.updateProfile(
            1,
            (item) => item.copyWith(label: 'After'),
          ),
        );
        expect(read().single.label, 'After', reason: 'optimistic');

        await failure;
        expect(read().single.label, 'Before', reason: 'rolled back');
      },
    );

    test('reorder only writes the rows whose order actually changed', () async {
      await notifier.put(profile(1, label: 'One', order: 0));
      await notifier.put(profile(2, label: 'Two', order: 1));
      await pumpEventQueue();

      notifier.reorder([
        profile(2, label: 'Two', order: 1),
        profile(1, label: 'One', order: 0),
      ]);
      await pumpEventQueue();

      final rows = store.profiles;
      expect(rows.map((item) => item.id), [2, 1]);
      expect(rows.map((item) => item.order), [0, 1]);
    });

    test('reorder restores the previous order when the write fails', () async {
      await notifier.put(profile(1, label: 'One', order: 0));
      await notifier.put(profile(2, label: 'Two', order: 1));
      await pumpEventQueue();
      await breakTable('profiles');

      final failure = captureWriteFailure(
        () => notifier.reorder([
          profile(2, label: 'Two', order: 1),
          profile(1, label: 'One', order: 0),
        ]),
      );
      expect(read().map((item) => item.id), [2, 1], reason: 'optimistic');

      await failure;
      expect(read().map((item) => item.id), [1, 2], reason: 'rolled back');
    });
  });

  group('Scripts', () {
    late Scripts notifier;

    Script script(int id, String label) =>
        Script(id: id, label: label, lastUpdateTime: DateTime(2026));

    setUp(() async {
      await keepAlive(scriptsProvider);
      notifier = container.read(scriptsProvider.notifier);
    });

    List<Script> read() => notifier.value;

    test('order persists the new positions and lists by them', () async {
      await store.putScripts([script(1, 'First')]);
      await pumpEventQueue();
      await store.putScripts([script(2, 'Second')]);
      await pumpEventQueue();
      await store.putScripts([script(3, 'Third')]);
      await pumpEventQueue();

      notifier.order(2, 0);
      await pumpEventQueue();

      expect(read().map((item) => item.label), ['Third', 'First', 'Second']);
      final rows = await host.client.scripts();
      expect(rows.map((item) => item.label), ['Third', 'First', 'Second']);
      expect(rows.map((item) => item.order), [0, 1, 2]);
    });

    test('a failed reorder restores the previous order', () async {
      await store.putScripts([script(1, 'One'), script(2, 'Two')]);
      await pumpEventQueue();
      await breakTable('scripts');
      final failure = captureWriteFailure(() => notifier.order(0, 1));
      expect(read().map((item) => item.id), [2, 1]);
      await failure;
      expect(read().map((item) => item.id), [1, 2]);
    });

    test('without an answer the rows are asked for again', () async {
      await store.putScripts([script(1, 'One'), script(2, 'Two')]);
      await pumpEventQueue();
      store.run.answers['scripts.reorder'] = (_) =>
          throw const CoreMethodException(
            code: 'transport_disconnected',
            message: '',
          );
      int asked() =>
          store.calls.where((call) => call.$1 == 'scripts.list').length;
      final before = asked();

      await captureWriteFailure(() => notifier.order(0, 1));
      await pumpEventQueue();

      expect(read().map((item) => item.id), [1, 2]);
      expect(asked(), before + 1);
    });
  });

  group('GlobalRules', () {
    late GlobalRules notifier;

    setUp(() async {
      await keepAlive(globalRulesProvider);
      notifier = container.read(globalRulesProvider.notifier);
    });

    List<Rule> read() => notifier.value;

    test('put keeps the place of a rule it changes', () async {
      notifier.putAll(const [
        Rule(id: 1, content: 'first'),
        Rule(id: 2, content: 'second'),
      ]);
      await pumpEventQueue();
      notifier.put(read().last.copyWith(content: 'changed'));
      expect(read().map((item) => item.content), ['first', 'changed']);
      await pumpEventQueue();

      expect(read().map((item) => item.content), ['first', 'changed']);
    });

    test('put prepends so the newest rule sorts first', () async {
      notifier.put(const Rule(id: 1, content: 'first'));
      await pumpEventQueue();
      notifier.put(const Rule(id: 2, content: 'second'));
      await pumpEventQueue();

      final rows = await host.client.globalRules();
      expect(rows.map((item) => item.id), [2, 1]);
    });

    test(
      'putAll puts the batch ahead of existing rules in its order',
      () async {
        notifier.put(const Rule(id: 1, content: 'existing'));
        await pumpEventQueue();

        notifier.putAll(const [
          Rule(id: 2, content: 'second'),
          Rule(id: 3, content: 'third'),
        ]);
        expect(read().map((item) => item.id), [2, 3, 1], reason: 'optimistic');
        await pumpEventQueue();

        final rows = await host.client.globalRules();
        expect(rows.map((item) => item.id), [2, 3, 1]);
      },
    );

    test('delAll removes every listed rule', () async {
      notifier.put(const Rule(id: 1, content: 'first'));
      await pumpEventQueue();
      notifier.put(const Rule(id: 2, content: 'second'));
      await pumpEventQueue();

      notifier.delAll([1, 2]);
      await pumpEventQueue();

      expect(read(), isEmpty);
      expect(await host.client.globalRules(), isEmpty);
    });

    test('delAll restores the previous list when the write fails', () async {
      notifier.put(const Rule(id: 1, content: 'first'));
      await pumpEventQueue();
      await breakTable('rules');

      final failure = captureWriteFailure(() => notifier.delAll([1]));
      expect(read(), isEmpty, reason: 'optimistic');

      await failure;
      expect(read().map((item) => item.id), [1], reason: 'rolled back');
    });

    test('order moves a rule and rewrites only its order key', () async {
      notifier.put(const Rule(id: 1, content: 'first'));
      await pumpEventQueue();
      notifier.put(const Rule(id: 2, content: 'second'));
      await pumpEventQueue();

      final before = read().map((item) => item.id).toList();
      notifier.order(0, 1);
      await pumpEventQueue();

      final rows = await host.client.globalRules();
      expect(rows.map((item) => item.id), before.reversed);
    });
  });

  group('ProfileRules', () {
    late ProfileRules notifier;

    setUp(() async {
      await store.putProfiles([profile(profileId)]);
      await keepAlive(profileRulesProvider(profileId));
      notifier = container.read(profileRulesProvider(profileId).notifier);
    });

    List<Rule> read() => notifier.value;

    test('put scopes the rule to its profile', () async {
      notifier.put(const Rule(id: 1, content: 'own'));
      await pumpEventQueue();

      expect(read().single.id, 1);
      final scoped = await host.client.profileRules(profileId);
      expect(scoped.single.id, 1);
      expect(
        await host.client.globalRules(),
        isEmpty,
        reason: 'a profile rule must not leak into the global rules',
      );
    });

    test('delAll and order round-trip through the profile rules', () async {
      notifier.put(const Rule(id: 1, content: 'one'));
      await pumpEventQueue();
      notifier.put(const Rule(id: 2, content: 'two'));
      await pumpEventQueue();

      final before = read().map((item) => item.id).toList();
      notifier.order(0, 1);
      await pumpEventQueue();
      expect(
        (await host.client.profileRules(profileId)).map((item) => item.id),
        before.reversed,
      );

      notifier.delAll([1]);
      await pumpEventQueue();
      expect(read().map((item) => item.id), [2]);
    });

    test('put restores the previous list when the write fails', () async {
      notifier.put(const Rule(id: 1, content: 'one'));
      await pumpEventQueue();
      await breakTable('rules');

      final failure = captureWriteFailure(
        () => notifier.put(const Rule(id: 2, content: 'two')),
      );
      expect(read(), hasLength(2), reason: 'optimistic');

      await failure;
      expect(read().map((item) => item.id), [1], reason: 'rolled back');
    });

    test('setAll replaces the list in the order given', () async {
      notifier.put(const Rule(id: 1, content: 'one'));
      await pumpEventQueue();
      notifier.put(const Rule(id: 2, content: 'two'));
      await pumpEventQueue();

      notifier.setAll(const [
        Rule(id: 3, content: 'three'),
        Rule(id: 1, content: 'one'),
      ]);
      expect(read().map((item) => item.id), [3, 1], reason: 'optimistic');
      await pumpEventQueue();

      final rows = await host.client.profileRules(profileId);
      expect(rows.map((item) => item.id), [3, 1]);
    });

    test('delAll restores the previous list when the write fails', () async {
      notifier.put(const Rule(id: 1, content: 'one'));
      await pumpEventQueue();
      await breakTable('rules');

      final failure = captureWriteFailure(() => notifier.delAll([1]));
      expect(read(), isEmpty, reason: 'optimistic');

      await failure;
      expect(read().map((item) => item.id), [1], reason: 'rolled back');
    });
  });

  group('CustomProxies', () {
    late CustomProxies notifier;

    setUp(() async {
      await keepAlive(customProxiesProvider);
      notifier = container.read(customProxiesProvider.notifier);
    });

    CustomProxy proxy(int id) => CustomProxy(
      id: id,
      definition: {'name': 'Proxy $id', 'type': 'socks5'},
    );

    test('setAll keeps the dialers of the proxies it keeps', () async {
      await store.putProfiles([profile(profileId)]);
      await notifier.put(proxy(1));
      await pumpEventQueue();
      await notifier.put(proxy(2));
      await pumpEventQueue();
      await store.putDialer(profileId, 1, 'Relay');
      await store.putDialer(profileId, 2, 'Relay');

      notifier.setAll([proxy(3), proxy(1)]);
      expect(notifier.value.map((item) => item.id), [
        3,
        1,
      ], reason: 'optimistic');
      await pumpEventQueue();

      final rows = await host.client.customProxies();
      expect(rows.map((item) => item.id), [3, 1]);
      final dialers = await host.client.dialers(profileId);
      expect(dialers.keys, [1]);
    });

    test('renaming a proxy rewrites what custom profiles name it by', () async {
      const standardId = 2;
      const overrides = ProfileOverrides(
        dns: Dns(
          nameserver: [
            'https://dns.example/dns-query#Proxy 1',
            'tls://1.1.1.1#Proxy 2',
          ],
          nameserverPolicy: ServerPolicy({
            '+.example.com': '1.1.1.1#Proxy%201, 8.8.8.8',
            '+.other.com': '8.8.8.8;9.9.9.9',
          }),
        ),
        ntp: Ntp(dialerProxy: 'Proxy 1'),
      );
      await store.putProfiles([
        profile(
          profileId,
        ).copyWith(type: ProfileType.custom, overrides: overrides),
        profile(standardId).copyWith(overrides: overrides),
      ]);
      await notifier.put(proxy(1));
      await pumpEventQueue();
      await notifier.put(proxy(2));
      await pumpEventQueue();
      await store.putGroups(profileId, [
        const ProxyGroup(
          id: 7,
          name: 'Landing',
          type: GroupType.Selector,
          proxies: ['Proxy 1', 'Proxy 2'],
          defaultSelected: 'Proxy 1',
        ),
      ]);
      for (final (id, owner) in [(8, profileId), (9, standardId)]) {
        await store.putRules([
          Rule(id: id, content: 'x', ruleTarget: 'Proxy 1'),
        ], profileId: owner);
      }
      await store.putDialer(profileId, 2, 'Proxy 1');

      await notifier.put(
        proxy(1).copyWith(definition: {'name': 'Renamed', 'type': 'socks5'}),
      );
      await pumpEventQueue();

      final group = (await host.client.proxyGroups(profileId)).single;
      expect(group.proxies, ['Renamed', 'Proxy 2']);
      expect(group.defaultSelected, 'Renamed');
      Future<String?> ruleTarget(int owner) async =>
          (await host.client.profileRules(owner)).single.ruleTarget;
      expect(await ruleTarget(profileId), 'Renamed');
      expect(await ruleTarget(standardId), 'Proxy 1');
      final dialers = await host.client.dialers(profileId);
      expect(dialers.values.single, 'Renamed');
      final [custom, standard] = store.profiles;
      expect(custom.overrides.dns.nameserver, [
        'https://dns.example/dns-query#Renamed',
        'tls://1.1.1.1#Proxy 2',
      ]);
      expect(custom.overrides.dns.nameserverPolicy.servers, {
        '+.example.com': '1.1.1.1#Renamed, 8.8.8.8',
        '+.other.com': '8.8.8.8;9.9.9.9',
      });
      expect(custom.overrides.ntp.dialerProxy, 'Renamed');
      expect(standard.overrides, overrides);
    });

    Profile custom(int id, {ProfileOverrides? overrides}) =>
        profile(id, label: 'Custom $id').copyWith(
          type: ProfileType.custom,
          overrides: overrides ?? const ProfileOverrides(),
        );

    Future<void> putGroup(int owner, ProxyGroup group) =>
        store.putGroups(owner, [group]);

    test('renaming a proxy leaves the profiles where a group takes either '
        'name', () async {
      const ntp = ProfileOverrides(
        ntp: Ntp(dialerProxy: 'Proxy 1'),
        ntpOverrideKeys: {NtpOverrideKey.dialerProxy},
      );
      await store.putProfiles([
        for (final id in [1, 2, 3]) custom(id, overrides: ntp),
      ]);
      await notifier.put(proxy(1));
      await pumpEventQueue();
      await putGroup(
        1,
        const ProxyGroup(
          id: 11,
          name: 'Landing',
          type: GroupType.Selector,
          proxies: ['Proxy 1'],
        ),
      );
      await putGroup(
        2,
        const ProxyGroup(
          id: 21,
          name: 'Proxy 1',
          type: GroupType.Selector,
          proxies: ['DIRECT'],
        ),
      );
      await putGroup(
        3,
        const ProxyGroup(
          id: 31,
          name: 'Renamed',
          type: GroupType.Selector,
          proxies: ['DIRECT'],
        ),
      );
      for (final owner in [1, 2, 3]) {
        await store.putRules([
          Rule(id: 100 + owner, content: 'x', ruleTarget: 'Proxy 1'),
        ], profileId: owner);
      }

      await notifier.put(
        proxy(1).copyWith(definition: {'name': 'Renamed', 'type': 'socks5'}),
      );
      await pumpEventQueue();

      Future<String?> ruleTarget(int owner) async =>
          (await host.client.profileRules(owner)).single.ruleTarget;
      final rows = {for (final row in store.profiles) row.id: row};
      expect(await ruleTarget(1), 'Renamed');
      expect(rows[1]!.overrides.ntp.dialerProxy, 'Renamed');
      for (final owner in [2, 3]) {
        expect(await ruleTarget(owner), 'Proxy 1', reason: '$owner');
        expect(rows[owner]!.overrides, ntp, reason: '$owner');
      }
    });

    test('renaming a proxy moves the picks of the groups listing it', () async {
      await keepAlive(profilesProvider);
      await container
          .read(profilesProvider.notifier)
          .put(
            custom(1).copyWith(
              selectedMap: const {'Landing': 'Proxy 1', 'Pool': 'Proxy 1'},
            ),
          );
      await pumpEventQueue();
      await notifier.put(proxy(1));
      await pumpEventQueue();
      await putGroup(
        1,
        const ProxyGroup(
          id: 11,
          name: 'Landing',
          type: GroupType.Selector,
          proxies: ['Proxy 1'],
        ),
      );
      await putGroup(
        1,
        const ProxyGroup(
          id: 12,
          name: 'Pool',
          type: GroupType.Selector,
          use: ['Subscription'],
        ),
      );

      await notifier.put(
        proxy(1).copyWith(definition: {'name': 'Renamed', 'type': 'socks5'}),
      );
      await pumpEventQueue();

      const picks = {'Landing': 'Renamed', 'Pool': 'Proxy 1'};
      expect(container.read(profilesProvider).single.selectedMap, picks);
      expect(store.profiles.single.selectedMap, picks);
    });

    test(
      'a profile written as a proxy is renamed keeps both changes',
      () async {
        const dns = ProfileOverrides(
          dns: Dns(nameserver: ['1.1.1.1#Proxy 1']),
          dnsOverrideKeys: {DnsOverrideKey.nameserver},
        );
        await keepAlive(profilesProvider);
        final profiles = container.read(profilesProvider.notifier);
        await profiles.put(custom(1, overrides: dns));
        await pumpEventQueue();
        await notifier.put(proxy(1));
        await pumpEventQueue();

        await notifier.put(
          proxy(1).copyWith(definition: {'name': 'Renamed', 'type': 'socks5'}),
        );
        await profiles.put(
          container
              .read(profilesProvider)
              .single
              .copyWith(currentGroupName: 'Landing'),
        );
        await pumpEventQueue();

        final row = store.profiles.single;
        expect(row.overrides.dns.nameserver, ['1.1.1.1#Renamed']);
        expect(row.currentGroupName, 'Landing');
        expect(container.read(profilesProvider).single, row);
      },
    );
  });

  group('ClashProviders', () {
    test(
      'renaming a set renames it wherever a custom profile names it',
      () async {
        const overrides = ProfileOverrides(
          dns: Dns(
            nameserverPolicy: ServerPolicy({'rule-set:ads,cn': '223.5.5.5'}),
            fakeIpFilter: ['rule-set:ads'],
          ),
          dnsOverrideKeys: {
            DnsOverrideKey.nameserverPolicy,
            DnsOverrideKey.fakeIpFilter,
          },
          sniffer: Sniffer(skipDomain: ['rule-set:ads']),
          snifferOverrideKeys: {SnifferOverrideKey.skipDomain},
        );
        await keepAlive(profilesProvider);
        await keepAlive(clashProvidersProvider);
        await container
            .read(profilesProvider.notifier)
            .put(
              profile(
                profileId,
                label: 'Custom',
              ).copyWith(type: ProfileType.custom, overrides: overrides),
            );
        final providers = container.read(clashProvidersProvider.notifier);
        providers.put(const ClashProvider(id: 5, label: 'ads'));
        await pumpEventQueue();
        await store.putRules([
          const Rule(
            id: 9,
            ruleAction: RuleAction.RULE_SET,
            ruleProvider: 'ads',
            ruleTarget: 'REJECT',
          ),
        ], profileId: profileId);

        providers.put(const ClashProvider(id: 5, label: 'block'));
        await pumpEventQueue();
        final rule = (await host.client.profileRules(profileId)).single;
        expect(rule.ruleProvider, 'block');
        final row = store.profiles.single;
        final dns = row.overrides.dns;
        expect(dns.nameserverPolicy.servers.keys, ['rule-set:block,cn']);
        expect(dns.fakeIpFilter, ['rule-set:block']);
        expect(row.overrides.sniffer.skipDomain, ['rule-set:block']);
        expect(container.read(profilesProvider).single, row);
      },
    );
  });

  group('ProfileDisabledRuleIds', () {
    late ProfileDisabledRuleIds notifier;

    setUp(() async {
      await store.putProfiles([profile(profileId)]);
      await store.putRules([const Rule(id: 7, content: 'toggled')]);
      await keepAlive(profileDisabledRuleIdsProvider(profileId));
      notifier = container.read(
        profileDisabledRuleIdsProvider(profileId).notifier,
      );
    });

    List<int> read() => notifier.value;

    test('put disables the rule and del enables it again', () async {
      notifier.put(7);
      expect(read(), [7]);
      await pumpEventQueue();

      expect(await host.client.disabledRuleIds(profileId), [7]);

      notifier.del(7);
      await pumpEventQueue();
      expect(read(), isEmpty);
      expect(await host.client.disabledRuleIds(profileId), isEmpty);
    });

    test('put is idempotent for an id that is already disabled', () async {
      notifier.put(7);
      await pumpEventQueue();
      notifier.put(7);
      await pumpEventQueue();

      expect(read(), [7]);
    });

    test('put restores the previous ids when the write fails', () async {
      await breakTable('disabled_rules');

      final failure = captureWriteFailure(() => notifier.put(7));
      expect(read(), [7], reason: 'optimistic');

      await failure;
      expect(read(), isEmpty, reason: 'rolled back');
    });
  });

  group('ProxyGroups', () {
    late ProxyGroups notifier;

    ProxyGroup group(int id, String name, {List<String>? proxies}) =>
        ProxyGroup(
          id: id,
          name: name,
          type: GroupType.Selector,
          proxies: proxies,
        );

    setUp(() async {
      await store.putProfiles([profile(profileId)]);
      await keepAlive(proxyGroupsProvider(profileId));
      notifier = container.read(proxyGroupsProvider(profileId).notifier);
    });

    List<ProxyGroup> read() => notifier.value;

    test('a new group goes last, before and after it is written', () async {
      await notifier.put(group(1, 'One'));
      await pumpEventQueue();
      await notifier.put(group(2, 'Two'));
      expect(read().map((item) => item.id), [1, 2]);
      await pumpEventQueue();

      final rows = await host.client.proxyGroups(profileId);
      expect(rows.map((item) => item.id), [1, 2]);
    });

    test('the host refuses a group that reuses an existing name', () async {
      await notifier.put(group(1, 'Taken'));
      await pumpEventQueue();

      expect(notifier.isNameTaken(group(2, 'Taken')), isTrue);
      await captureWriteFailure(() => notifier.put(group(2, 'Taken')));

      expect(read(), hasLength(1));
    });

    test('renaming a group rewrites the rules that target it', () async {
      await notifier.put(group(1, 'Old'));
      await pumpEventQueue();
      await store.putRules([
        const Rule(id: 9, content: 'x', ruleTarget: 'Old'),
      ], profileId: profileId);

      await notifier.put(group(1, 'New'));
      await pumpEventQueue();

      final rules = await host.client.profileRules(profileId);
      expect(rules.single.ruleTarget, 'New');
    });

    test('renaming a group rewrites references from sibling groups', () async {
      await notifier.put(group(1, 'Old'));
      await pumpEventQueue();
      await notifier.put(group(2, 'Parent', proxies: ['Old']));
      await pumpEventQueue();

      await notifier.put(group(1, 'New'));
      await pumpEventQueue();

      final rows = await host.client.proxyGroups(profileId);
      final parent = rows.firstWhere((item) => item.id == 2);
      expect(parent.proxies, ['New']);
    });

    test('a new name shows with the groups that list it', () async {
      await notifier.put(group(1, 'Old'));
      await notifier.put(group(2, 'Parent', proxies: ['Old']));
      await pumpEventQueue();
      final shown = <(String, String)>[];
      container.listen(proxyGroupsProvider(profileId), (_, next) {
        final [renamed, parent] = next.requireValue;
        shown.add((renamed.name, parent.proxies!.single));
      });

      await notifier.put(group(1, 'New'));

      expect(shown, [('New', 'New')]);
      expect(read().first.name, 'New');
    });

    test('a new name the host refuses never shows', () async {
      await notifier.put(group(1, 'Kept'));
      await pumpEventQueue();
      await breakTable('proxy_groups');

      await expectLater(
        notifier.put(group(1, 'Lost')),
        throwsA(isA<CoreMethodException>()),
      );
      expect(read().single.name, 'Kept');
    });

    test('renaming a group keeps every member list readable', () async {
      await notifier.put(group(1, ','));
      await notifier.put(group(2, 'Old'));
      await notifier.put(group(3, 'Parent', proxies: ['x', 'Old', 'y']));
      await pumpEventQueue();

      await notifier.put(group(1, 'Comma'));
      await notifier.put(group(2, 'Say "hi" \\o/'));
      await pumpEventQueue();

      final rows = await host.client.proxyGroups(profileId);
      expect(rows.firstWhere((item) => item.id == 3).proxies, [
        'x',
        'Say "hi" \\o/',
        'y',
      ]);
    });

    test('renaming a group moves its picks, tab and unfolding', () async {
      await store.putProfiles([
        profile(profileId).copyWith(
          type: ProfileType.custom,
          selectedMap: const {'Old': 'DIRECT', 'Parent': 'Old'},
          currentGroupName: 'Old',
          unfoldSet: const {'Old', 'Parent'},
        ),
      ]);
      await notifier.put(group(1, 'Old'));
      await notifier.put(group(2, 'Parent', proxies: ['Old']));
      await pumpEventQueue();

      await notifier.put(group(1, 'New'));
      await pumpEventQueue();

      final row = store.profiles.single;
      expect(row.selectedMap, {'New': 'DIRECT', 'Parent': 'New'});
      expect(row.currentGroupName, 'New');
      expect(row.unfoldSet, {'New', 'Parent'});
    });

    test('put records the icon so it can be reused later', () async {
      await notifier.put(
        group(1, 'Iconic').copyWith(icon: 'https://icon.example'),
      );
      await pumpEventQueue();

      expect(await host.client.usedIcons(''), ['https://icon.example']);
    });

    test('delAll removes every listed group', () async {
      await notifier.put(group(1, 'Gone'));
      await pumpEventQueue();
      await notifier.put(group(2, 'AlsoGone'));
      await pumpEventQueue();
      await notifier.put(group(3, 'Kept'));
      await pumpEventQueue();

      notifier.delAll([1, 2]);
      await pumpEventQueue();

      expect(read().map((item) => item.id), [3]);
      final rows = await host.client.proxyGroups(profileId);
      expect(rows.map((item) => item.id), [3]);
    });

    test('order moves a group and persists the new key', () async {
      await notifier.put(group(1, 'One'));
      await pumpEventQueue();
      await notifier.put(group(2, 'Two'));
      await pumpEventQueue();

      final before = read().map((item) => item.id).toList();
      notifier.order(0, 1);
      await pumpEventQueue();

      final rows = await host.client.proxyGroups(profileId);
      expect(rows.map((item) => item.id), before.reversed);
    });

    test('delAll restores the previous list when the write fails', () async {
      await notifier.put(group(1, 'Kept'));
      await pumpEventQueue();
      await breakTable('proxy_groups');

      final failure = captureWriteFailure(() => notifier.delAll([1]));
      expect(read(), isEmpty, reason: 'optimistic');

      await failure;
      expect(read().map((item) => item.name), ['Kept'], reason: 'rolled back');
    });
  });
}

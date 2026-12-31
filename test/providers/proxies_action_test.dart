import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'http://delay.test';

Group _group(String name, List<Proxy> all) =>
    Group(type: GroupType.Selector, name: name, all: all);

const _proxy = Proxy(name: 'HK-01', type: 'ss');

class _ThrowingGroupsDto extends ProxyGroupsDto {
  const _ThrowingGroupsDto();

  @override
  List<GroupInfo> get groups => throw const FormatException('bad groups dto');
}

List<Proxy> _nodes(String prefix, int count) =>
    List.generate(count, (index) => Proxy(name: '$prefix-$index', type: 'ss'));

ProviderContainer _delayContainer(ProviderContainer Function() build) {
  final container = build();
  container.read(patchClashConfigProvider.notifier).value =
      const PatchClashConfig(testUrl: _testUrl);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;

  useTemporaryAppPaths();

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
  });

  setUp(() => mocks = coreMocks());

  ProviderContainer buildContainer({Profile? profile}) {
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(() => TestProfiles([?profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile?.id),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  ProxiesAction actionOf(ProviderContainer container) =>
      container.read(proxiesActionProvider.notifier);

  const proxyListing = ProxyGroupsDto(
    order: ['Proxy', 'Direct'],
    groups: [
      GroupInfo(
        name: 'Proxy',
        type: 'Selector',
        now: 'HK-01',
        all: ['HK-01'],
        testUrl: '',
        hidden: false,
        icon: '',
      ),
      GroupInfo(
        name: 'Direct',
        type: 'Direct',
        testUrl: '',
        hidden: false,
        icon: '',
      ),
    ],
    nodes: [NodeInfo(name: 'HK-01', type: 'ss')],
  );

  group('updateGroups', () {
    void told(ProviderContainer container, ProxyGroupsDto listing) =>
        container.read(proxyWorkerProvider).apply(DecodedProxiesReset(listing));

    ProxyGroupsDto listingOf(
      String group,
      List<String> members, {
      String type = 'Selector',
    }) => ProxyGroupsDto(
      order: [group],
      groups: [
        GroupInfo(
          name: group,
          type: type,
          now: members.first,
          all: members,
          testUrl: '',
          hidden: false,
          icon: '',
        ),
      ],
      nodes: [for (final name in members) NodeInfo(name: name, type: 'ss')],
    );

    List<String> namesIn(ProviderContainer container) => [
      for (final group in container.read(groupsProvider)) group.name,
    ];

    test('publishes the groups of the listing the watch holds', () async {
      final container = buildContainer();
      told(container, proxyListing);

      await actionOf(container).updateGroups();

      expect(namesIn(container), ['Proxy']);
      expect(
        container.read(groupsProvider).single.all.map((proxy) => proxy.name),
        ['HK-01'],
      );
    });

    test(
      'a restarted Core with no config yet leaves the groups shown',
      () async {
        final container = buildContainer();
        told(container, proxyListing);
        await actionOf(container).updateGroups();

        told(container, const ProxyGroupsDto());
        await actionOf(container).updateGroups();

        expect(namesIn(container), ['Proxy']);
      },
    );

    test('keeps a smart group', () async {
      final container = buildContainer();
      told(container, listingOf('S', ['a'], type: 'Smart'));

      await actionOf(container).updateGroups();

      expect(container.read(groupsProvider).single.type, GroupType.Smart);
    });

    test('sorts by the delays measured when it sorts by delay', () async {
      final container = buildContainer();
      told(container, listingOf('Proxy', ['Slow', 'Fast']));
      container
          .read(proxiesStyleSettingProvider.notifier)
          .update((state) => state.copyWith(sortType: ProxiesSortType.delay));
      final testUrl = container.read(patchClashConfigProvider).testUrl;
      container.read(delayDataSourceProvider.notifier)
        ..setDelays([Delay(url: testUrl, name: 'Slow', value: 300)])
        ..setDelays([Delay(url: testUrl, name: 'Fast', value: 40)]);

      await actionOf(container).updateGroups();

      expect(container.read(groupsProvider).single.all.map((p) => p.name), [
        'Fast',
        'Slow',
      ]);
    });

    test('an older listing never lands on a newer one', () async {
      final container = buildContainer();
      final action = actionOf(container);
      told(
        container,
        listingOf('Older', [for (var i = 0; i < 100000; i++) 'node-$i']),
      );
      final older = action.updateGroups();
      told(container, listingOf('Newer', ['a']));

      await Future.wait([older, action.updateGroups()]);

      expect(namesIn(container), ['Newer']);
    });

    test(
      'a call ends with its build while more keep being asked for',
      () async {
        final container = buildContainer();
        final action = actionOf(container);
        var churning = true;
        var published = 0;
        container.listen(groupsProvider, (_, _) {
          published++;
          if (churning) {
            told(container, listingOf('Round$published', ['a']));
            unawaited(action.updateGroups());
          }
        });
        told(container, listingOf('First', ['a']));
        final first = action.updateGroups();
        final second = action.updateGroups();

        await first.timeout(const Duration(seconds: 5));
        expect(published, 1);
        await second.timeout(const Duration(seconds: 5));
        expect(published, 2);

        churning = false;
        await action.updateGroups();
      },
    );

    test('the requests made during a build share the next one', () async {
      final container = buildContainer();
      final action = actionOf(container);
      final published = <List<String>>[];
      container.listen(
        groupsProvider,
        (_, groups) => published.add([for (final group in groups) group.name]),
      );
      told(container, listingOf('First', ['a']));
      final first = action.updateGroups();
      told(container, listingOf('Second', ['a']));
      final second = action.updateGroups();
      told(container, listingOf('Third', ['a']));

      await Future.wait([first, second, action.updateGroups()]);

      expect(published, [
        ['First'],
        ['Third'],
      ]);
    });

    test('a core status change alone does not clear the groups', () {
      final container = buildContainer();
      actionOf(container);
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      container.read(groupsProvider.notifier).value = [
        _group('Stale', const []),
      ];

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;

      expect(container.read(groupsProvider).map((group) => group.name), [
        'Stale',
      ]);
    });

    test(
      'an apply error does not hang updateGroups and recovers on the next reset',
      () async {
        final container = buildContainer();
        final action = actionOf(container);
        told(container, listingOf('Initial', ['a']));
        await action.updateGroups();
        expect(namesIn(container), ['Initial']);

        told(container, const _ThrowingGroupsDto());
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Initial']);

        container
            .read(proxyWorkerProvider)
            .apply(
              const ProxiesChanged(
                ProxyDelta(
                  order: ['Partial'],
                  groups: [
                    GroupInfo(
                      name: 'Partial',
                      type: 'Selector',
                      now: 'p',
                      all: ['p'],
                      testUrl: '',
                      hidden: false,
                      icon: '',
                    ),
                  ],
                  nodes: [NodeInfo(name: 'p', type: 'ss')],
                ),
              ),
            );
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Initial']);

        told(container, listingOf('Recovered', ['r']));
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Recovered']);
      },
    );
  });

  group('the groups feed', () {
    late List<StreamController<ProxyUpdate>> watches;
    late ProviderContainer container;
    late ProxiesAction action;

    setUp(() {
      watches = [];
      when(() => mocks.api.watchProxies()).thenAnswer((_) {
        final watch = StreamController<ProxyUpdate>.broadcast();
        addTearDown(watch.close);
        watches.add(watch);
        return watch.stream;
      });
      container = buildContainer();
      action = actionOf(container);
    });

    void list(String group) => watches.last.add(
      DecodedProxiesReset(
        ProxyGroupsDto(
          order: [group],
          groups: [
            GroupInfo(
              name: group,
              type: 'Selector',
              all: const ['HK-01'],
              testUrl: '',
              hidden: false,
              icon: '',
            ),
          ],
          nodes: const [NodeInfo(name: 'HK-01', type: 'ss')],
        ),
      ),
    );

    List<String> shown() => [
      for (final group in container.read(groupsProvider)) group.name,
    ];

    /// Reloads after the first listing, up to where only the next ends it.
    Future<({Future<void> done, bool Function() isDone})> reload() async {
      action.openGroupsFeed();
      list('Old');
      await action.groupsListed();
      expect(shown(), ['Old']);
      var isDone = false;
      final done = action.reloadGroups().whenComplete(() => isDone = true);
      await pumpEventQueue();
      expect(watches, hasLength(2));
      expect(watches.first.hasListener, isFalse);
      expect(isDone, isFalse);
      return (done: done, isDone: () => isDone);
    }

    test('a reload ends with the new listing, never passing through '
        'none', () async {
      final reloading = await reload();
      final seen = <List<Group>>[];
      container.listen(groupsProvider, (_, next) => seen.add(next));
      list('New');
      await reloading.done;

      expect(shown(), ['New']);
      expect(seen, everyElement(isNotEmpty));
    });

    test('losing the Core ends the reload', () async {
      final reloading = await reload();
      container.dispose();

      await reloading.done;
    });

    test('a watch reopened meanwhile ends the reload', () async {
      final reloading = await reload();
      container.read(proxyWorkerProvider).onFailed!(StateError('worker died'));
      await pumpEventQueue();
      expect(watches, hasLength(3));
      expect(reloading.isDone(), isFalse);
      list('New');
      await reloading.done;

      expect(shown(), ['New']);
    });

    test('a reload without a feed opens none', () async {
      await action.reloadGroups();

      expect(watches, isEmpty);
    });
  });

  group('delay tests', () {
    late TestState store;

    setUp(() async => store = await useTestHost());

    DelayTestPhase? phaseOf(ProviderContainer container, String name) =>
        container.read(pendingDelayTestsProvider)[delayTestKey(_testUrl, name)];

    test('a tapped node waits for no other and shows what it does', () async {
      final container = _delayContainer(buildContainer);

      final run = actionOf(container).proxyDelayTest(_proxy);
      await pumpEventQueue();
      expect(store.run.delayTests.single.queued, isFalse);
      expect(phaseOf(container, 'HK-01'), DelayTestPhase.running);
      store.run.delayTests.single.end(128);
      await run;
      await pumpEventQueue();

      expect(container.read(delayDataSourceProvider)[_testUrl]?['HK-01'], 128);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('keeps the last measurement when the Core does not answer', () async {
      store.run.delayOf = (_) => null;
      final container = _delayContainer(buildContainer);
      container.read(delayDataSourceProvider.notifier).setDelays([
        const Delay(name: 'HK-01', url: _testUrl, value: 42),
      ]);

      await actionOf(container).proxyDelayTest(_proxy);
      await pumpEventQueue();

      expect(container.read(delayDataSourceProvider)[_testUrl]?['HK-01'], 42);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('does nothing when the resolved proxy name is empty', () async {
      final container = buildContainer();

      await actionOf(container).proxyDelayTest(const Proxy(name: '', type: ''));

      expect(container.read(delayDataSourceProvider), isEmpty);
      expect(store.run.delayTests, isEmpty);
    });

    test('measures every proxy and bumps the sort counter', () async {
      store.run.delayOf = (test) => test.name == 'HK-01' ? -2 : 10;
      final container = _delayContainer(buildContainer);
      final before = container.read(sortNumProvider);

      await actionOf(
        container,
      ).delayTest(const [_proxy, Proxy(name: 'HK-02', type: 'ss'), _proxy]);
      await pumpEventQueue();
      expect(store.run.delayTests, hasLength(2));
      expect(store.run.delayTests.every((test) => test.queued), isTrue);
      expect(container.read(delayDataSourceProvider)[_testUrl], {
        'HK-01': -2,
        'HK-02': 10,
      });
      expect(container.read(sortNumProvider), before + 1);
    });

    test('shows each result as it arrives, on no timer', () async {
      final container = _delayContainer(buildContainer);
      final run = actionOf(container).delayTest(_nodes('HK', 2));
      await pumpEventQueue();

      store.run.delayTests.first.end(10);
      await pumpEventQueue();

      expect(container.read(delayDataSourceProvider)[_testUrl], {'HK-0': 10});
      expect(phaseOf(container, 'HK-0'), isNull);
      expect(phaseOf(container, 'HK-1'), DelayTestPhase.running);
      store.run.delayTests.last.end(10);
      await run;
    });

    test(
      'testing a page group probes the nodes the timeout filter hides',
      () async {
        store.run.delayOf = (_) => 10;
        final container = _delayContainer(buildContainer);
        container
            .read(groupsProvider.notifier)
            .update(
              (_) => [
                _group('Proxy', const [
                  _proxy,
                  Proxy(name: 'HK-02', type: 'ss'),
                  Proxy(name: 'JP-01', type: 'ss'),
                ]),
              ],
            );
        container.read(delayDataSourceProvider.notifier).setDelays([
          const Delay(url: _testUrl, name: 'HK-02', value: -1),
        ]);
        container
            .read(proxiesStyleSettingProvider.notifier)
            .update((state) => state.copyWith(hideTimeoutProxies: true));
        container.read(queryProvider(QueryTag.proxies).notifier).value = 'HK';

        await actionOf(container).delayTestPageGroup('Proxy');

        expect(
          [for (final test in store.run.delayTests) test.name],
          ['HK-01', 'HK-02'],
        );
      },
    );

    test(
      'a group tested away from the proxies page ignores its search',
      () async {
        store.run.delayOf = (_) => 10;
        final container = _delayContainer(buildContainer);
        container
            .read(groupsProvider.notifier)
            .update(
              (_) => [
                _group('Proxy', const [
                  _proxy,
                  Proxy(name: 'JP-01', type: 'ss'),
                ]),
              ],
            );
        container.listen(queryProvider(QueryTag.proxies), (_, _) {});
        container.read(queryProvider(QueryTag.proxies).notifier).value = 'HK';

        await actionOf(
          container,
        ).delayTestPageGroup('Proxy', matchSearch: false);

        expect(
          [for (final test in store.run.delayTests) test.name],
          ['HK-01', 'JP-01'],
        );
      },
    );

    test('a page group holds its testing mark until the run settles', () async {
      final container = _delayContainer(buildContainer);
      container
          .read(groupsProvider.notifier)
          .update(
            (_) => [
              _group('Proxy', const [_proxy]),
            ],
          );

      final run = actionOf(container).delayTestPageGroup('Proxy');
      await actionOf(container).delayTestPageGroup('Proxy');
      await pumpEventQueue();

      expect(container.read(delayTestingGroupsProvider), {'Proxy'});
      store.run.delayTests.single.end(null);
      await run;

      expect(container.read(delayTestingGroupsProvider), isEmpty);
    });

    test('drops every spinner when the host gives them up', () async {
      final container = _delayContainer(buildContainer);
      final run = actionOf(container).delayTest(_nodes('HK', 2));
      await pumpEventQueue();
      expect(container.read(pendingDelayTestsProvider), isNotEmpty);

      store.run.showDelayTests({'state': 'cleared'});
      await pumpEventQueue();
      expect(container.read(pendingDelayTestsProvider), isEmpty);

      for (final test in store.run.delayTests) {
        test.end(null);
      }
      await run;
      expect(container.read(delayDataSourceProvider), isEmpty);
    });
  });

  group('addToLocalProxies', () {
    const hongKong = CustomProxy(
      id: 5,
      definition: {'name': 'HK', 'type': 'ss', 'server': 'hk.example.com'},
    );

    setUp(() async => (await useTestHost()).putProxies([hongKong]));

    test(
      'adds the running proxy after the app proxies, without its dialer',
      () async {
        when(() => mocks.api.proxyDefinition('SG')).thenAnswer(
          (_) async => {
            'name': 'SG',
            'type': 'ss',
            'server': 'sg.example.com',
            'dialer-proxy': 'Relay',
          },
        );

        await actionOf(buildContainer()).addToLocalProxies('SG');

        final proxies = await host.client.customProxies();
        expect([for (final proxy in proxies) proxy.name], ['HK', 'SG']);
        expect(proxies.last.definition, {
          'name': 'SG',
          'type': 'ss',
          'server': 'sg.example.com',
        });
      },
    );

    test('adds nothing for a proxy an app proxy already holds', () async {
      when(
        () => mocks.api.proxyDefinition('Hong Kong'),
      ).thenAnswer((_) async => {...hongKong.definition, 'name': 'Hong Kong'});

      await actionOf(buildContainer()).addToLocalProxies('Hong Kong');

      expect(await host.client.customProxies(), [hongKong]);
    });

    test('names a proxy the running config does not define', () async {
      when(
        () => mocks.api.proxyDefinition('Gone'),
      ).thenAnswer((_) async => null);

      await expectLater(
        actionOf(buildContainer()).addToLocalProxies('Gone'),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.customIssueMissingProxies('Gone'),
          ),
        ),
      );
    });
  });

  test('a pick that was refused is taken back', () async {
    final store = await useTestHost();
    final profile = Profile.normal(label: 'p');
    await store.putProfiles([profile]);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
      ],
    );
    addTearDown(container.dispose);
    Map<String, String> picked() =>
        container.read(profilesProvider).single.selectedMap;
    for (final taken in [false, true]) {
      store.run.answers['run.pick'] = (_) {
        expect(picked(), {'Proxy': 'HK-01'});
        return taken
            ? null
            : throw const CoreMethodException(code: 'rejected', message: '');
      };
      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');
      if (!taken) {
        expect(picked(), isEmpty);
      }
    }
  });

  group('current profile mutations', () {
    test('updateCurrentGroupName writes the new group onto the profile', () {
      final profile = Profile.normal(label: 'p');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentGroupName('Proxy');

      expect(container.read(profilesProvider).single.currentGroupName, 'Proxy');
    });

    test('updateCurrentGroupName is a no-op for the same group', () {
      final profile = Profile.normal(
        label: 'p',
      ).copyWith(currentGroupName: 'Proxy');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentGroupName('Proxy');

      expect(container.read(profilesProvider).single, same(profile));
    });

    test('updateCurrentUnfoldSet is a no-op without a current profile', () {
      final container = buildContainer();

      expect(
        () => actionOf(container).updateCurrentUnfoldSet({'Proxy'}),
        returnsNormally,
      );
      expect(container.read(profilesProvider), isEmpty);
    });

    test('updateCurrentUnfoldSet stores the set on the current profile', () {
      final profile = Profile.normal(label: 'p');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentUnfoldSet({'Proxy', 'Auto'});

      expect(container.read(profilesProvider).single.unfoldSet, {
        'Proxy',
        'Auto',
      });
    });
  });
}

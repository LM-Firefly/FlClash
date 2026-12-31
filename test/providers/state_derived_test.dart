import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freezed_annotation/freezed_annotation.dart'
    show EqualUnmodifiableListView;
import 'package:prism_ui/prism_ui.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
  });

  tearDown(() {
    container.dispose();
  });

  test('group derivation sanitizes runtime state and respects clash mode', () {
    final groups = [
      const Group(
        name: 'Visible',
        type: GroupType.Selector,
        now: 'Selected',
        hidden: false,
        all: [Proxy(name: 'Selected', type: 'Direct', now: 'runtime')],
      ),
      const Group(name: 'Hidden', type: GroupType.Selector, hidden: true),
      Group(
        name: GroupName.GLOBAL.name,
        type: GroupType.Selector,
        hidden: true,
      ),
    ];
    container.read(groupsProvider.notifier).update((_) => groups);
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));

    final ruleGroups = container.read(currentGroupsStateProvider).value;
    expect(ruleGroups.map((group) => group.name), ['Visible']);
    expect(ruleGroups.single.now, isEmpty);
    expect(ruleGroups.single.all.single.now, isEmpty);

    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.global));
    expect(container.read(currentGroupsStateProvider).value, hasLength(3));

    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.direct));
    expect(container.read(currentGroupsStateProvider).value, isEmpty);
  });

  test('a GLOBAL group of the profile\'s own shows in rule mode', () {
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => [
            Group(
              name: GroupName.GLOBAL.name,
              type: GroupType.Selector,
              hidden: false,
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));

    expect(
      container
          .read(currentGroupsStateProvider)
          .value
          .map((group) => group.name),
      [GroupName.GLOBAL.name],
    );
  });

  test('group derivation ignores a change of selection only', () {
    Group group(String now, String nestedNow) => Group(
      name: 'Visible',
      type: GroupType.Selector,
      now: now,
      hidden: false,
      all: [
        const Proxy(name: 'Node', type: 'Direct'),
        Proxy(name: 'Auto', type: 'URLTest', now: nestedNow),
      ],
    );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container.read(groupsProvider.notifier).update((_) => [group('Node', 'a')]);
    var notified = 0;
    container.listen(currentGroupsStateProvider, (_, _) => notified++);

    container.read(groupsProvider.notifier).update((_) => [group('Auto', 'b')]);
    container.read(currentGroupsStateProvider);

    expect(notified, 0);
  });

  test('hiding timed-out nodes leaves the rest of the group alone', () {
    const testUrl = 'https://default.test';
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => [
            const Group(
              name: 'Visible',
              type: GroupType.Selector,
              hidden: false,
              all: [
                Proxy(name: 'fast', type: 'ss'),
                Proxy(name: 'slow', type: 'ss'),
              ],
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(testUrl: testUrl));
    container.read(delayDataSourceProvider.notifier).setDelays([
      const Delay(url: testUrl, name: 'slow', value: -1),
    ]);

    expect(
      container.read(visibleGroupsStateProvider).value.single.all,
      hasLength(2),
    );

    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(hideTimeoutProxies: true));
    expect(
      container
          .read(visibleGroupsStateProvider)
          .value
          .single
          .all
          .map((proxy) => proxy.name),
      ['fast'],
    );
  });

  test('hidden timed-out nodes follow test batches and cleared delays', () {
    const testUrl = 'https://default.test';
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(testUrl: testUrl));
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(hideTimeoutProxies: true));
    void setGroup(String now) {
      container
          .read(groupsProvider.notifier)
          .update(
            (_) => [
              Group(
                name: 'Visible',
                type: GroupType.Selector,
                now: now,
                hidden: false,
                all: const [
                  Proxy(name: 'a', type: 'ss'),
                  Proxy(name: 'b', type: 'ss'),
                  Proxy(name: 'c', type: 'ss'),
                ],
              ),
            ],
          );
    }

    Iterable<String> visibleNames() => container
        .read(visibleGroupsStateProvider)
        .value
        .single
        .all
        .map((proxy) => proxy.name);

    setGroup('a');
    expect(visibleNames(), ['a', 'b', 'c']);

    container.read(delayDataSourceProvider.notifier).setDelays([
      const Delay(url: testUrl, name: 'b', value: -1),
    ]);
    setGroup('c');
    expect(visibleNames(), ['a', 'b', 'c']);

    container.read(sortNumProvider.notifier).add();
    expect(visibleNames(), ['a', 'c']);

    container.read(delayDataSourceProvider.notifier).setDelays([
      const Delay(url: testUrl, name: 'c', value: -1),
    ]);
    setGroup('a');
    expect(visibleNames(), ['a', 'c']);

    container.read(delayDataSourceProvider.notifier).value = {};
    expect(visibleNames(), ['a', 'b', 'c']);
  });

  test('hiding timed-out nodes keeps the core pick, never empties a group', () {
    const testUrl = 'https://default.test';
    const nodes = [Proxy(name: 'a', type: 'ss'), Proxy(name: 'b', type: 'ss')];
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => [
            const Group(
              name: 'Auto',
              type: GroupType.URLTest,
              now: 'b',
              hidden: false,
              all: nodes,
            ),
            const Group(
              name: 'Balance',
              type: GroupType.LoadBalance,
              hidden: false,
              all: nodes,
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(testUrl: testUrl));
    for (final node in nodes) {
      container.read(delayDataSourceProvider.notifier).setDelays([
        Delay(url: testUrl, name: node.name, value: -1),
      ]);
    }
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(hideTimeoutProxies: true));

    final groups = container.read(visibleGroupsStateProvider).value;
    expect(groups.first.all.map((proxy) => proxy.name), ['b']);
    expect(groups.last.all.map((proxy) => proxy.name), ['a', 'b']);
  });

  test('hiding timed-out nodes keeps a group listed in another', () {
    const testUrl = 'https://default.test';
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(
              name: 'Proxy',
              type: GroupType.Selector,
              now: 'a',
              hidden: false,
              all: [
                Proxy(name: 'a', type: 'ss'),
                Proxy(name: 'HK', type: 'Selector'),
              ],
            ),
            Group(
              name: 'HK',
              type: GroupType.Selector,
              now: 'b',
              hidden: true,
              all: [Proxy(name: 'b', type: 'ss')],
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(testUrl: testUrl));
    container.read(delayDataSourceProvider.notifier).setDelays([
      const Delay(url: testUrl, name: 'b', value: -1),
    ]);
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(hideTimeoutProxies: true));

    expect(
      container
          .read(visibleGroupsStateProvider)
          .value
          .single
          .all
          .map((proxy) => proxy.name),
      ['a', 'HK'],
    );
  });

  test('a search whose matches all timed out keeps them and their group', () {
    const testUrl = 'https://default.test';
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(
              name: 'Proxy',
              type: GroupType.Selector,
              now: 'JP',
              hidden: false,
              all: [
                Proxy(name: 'HK 01', type: 'ss'),
                Proxy(name: 'HK 02', type: 'ss'),
                Proxy(name: 'JP', type: 'ss'),
              ],
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(testUrl: testUrl));
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(hideTimeoutProxies: true));
    final delays = container.read(delayDataSourceProvider.notifier);
    delays.setDelays([const Delay(url: testUrl, name: 'HK 01', value: -1)]);
    delays.setDelays([const Delay(url: testUrl, name: 'HK 02', value: -1)]);

    List<String> names(String query) => [
      for (final proxy
          in container.read(filterGroupsStateProvider(query)).value.single.all)
        proxy.name,
    ];

    expect(names(''), ['JP']);
    expect(names('hk'), ['HK 01', 'HK 02']);

    delays.setDelays([const Delay(url: testUrl, name: 'HK 02', value: 80)]);
    container.read(sortNumProvider.notifier).add();
    expect(names('hk'), ['HK 02']);
  });

  test('search narrows, widens, and refreshes when groups change', () {
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(
              name: 'Proxy',
              type: GroupType.Selector,
              hidden: false,
              all: [
                Proxy(name: 'HK 01', type: 'ss'),
                Proxy(name: 'HK 02', type: 'vmess'),
                Proxy(name: 'JP', type: 'ss'),
              ],
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));

    List<String> names(String query) => [
      for (final proxy
          in container.read(filterGroupsStateProvider(query)).value.single.all)
        proxy.name,
    ];

    expect(names('h'), ['HK 01', 'HK 02']);
    expect(names('HK'), ['HK 01', 'HK 02']);
    expect(names('hk vmess'), ['HK 02']);
    expect(names('hk'), ['HK 01', 'HK 02']);

    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(
              name: 'Proxy',
              type: GroupType.Selector,
              hidden: false,
              all: [Proxy(name: 'HK 09', type: 'ss')],
            ),
          ],
        );
    expect(names('hk'), ['HK 09']);
  });

  test('currentGroupsState preserves stable list identity across reads', () {
    final shared = EqualUnmodifiableListView<Proxy>(const [
      Proxy(name: 'Leaf A', type: 'ss'),
      Proxy(name: 'Leaf B', type: 'ss'),
    ]);
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => [
            Group(
              name: 'Proxy',
              type: GroupType.Selector,
              hidden: false,
              now: 'Leaf A',
              all: shared,
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));

    final state = container.read(currentGroupsStateProvider);
    expect(identical(state.value, state.value), isTrue);
    expect(identical(state.value.single.all, shared), isTrue);
  });

  test('the navigation learns of proxies without keeping the groups shown', () {
    container.read(initProvider.notifier).value = true;
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(name: 'Hidden', type: GroupType.Selector, hidden: true),
          ],
        );
    final subscription = container.listen(
      navigationItemsStateProvider,
      (_, _) {},
    );
    addTearDown(subscription.close);
    bool listsProxies() => subscription.read().value.any(
      (item) => item.label == PageLabel.proxies && item.modes.isNotEmpty,
    );

    expect(listsProxies(), isFalse);
    container
        .read(groupsProvider.notifier)
        .update(
          (groups) => [
            ...groups,
            const Group(name: 'Shown', type: GroupType.Selector, hidden: false),
          ],
        );
    expect(listsProxies(), isTrue);
    expect(container.read(currentGroupsStateProvider.exists), isFalse);
  });

  group('the dock while the app starts', () {
    Group group(String name, {bool hidden = false}) =>
        Group(name: name, type: GroupType.Selector, hidden: hidden);

    ({ProviderContainer container, List<List<PageLabel>> dock}) startUp({
      Mode mode = Mode.rule,
    }) {
      final started = ProviderContainer(
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(openLogs: true),
          ),
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => defaultClashConfig.copyWith(mode: mode),
          ),
          profilesProvider.overrideWith(
            () => TestProfiles([Profile.normal(label: 'saved')]),
          ),
        ],
      );
      addTearDown(started.dispose);
      started.read(viewSizeProvider.notifier).value = const Size(400, 800);
      final dock = <List<PageLabel>>[];
      started.listen(currentNavigationItemsStateProvider, (_, next) {
        dock.add([for (final item in next.value) item.label]);
      }, fireImmediately: true);
      return (container: started, dock: dock);
    }

    test('keeps the proxies item from the saved profile until init ends, by '
        'which time the groups are in', () async {
      final run = startUp();
      expect(run.dock.single, contains(PageLabel.proxies));

      await pumpEventQueue();
      run.container.read(groupsProvider.notifier).value = [group('Proxy')];
      await pumpEventQueue();
      run.container.read(initProvider.notifier).value = true;
      await pumpEventQueue();

      expect(
        run.dock.every((items) => items.contains(PageLabel.proxies)),
        isTrue,
      );
      expect(run.dock.last, run.dock.first);
    });

    test('keeps the proxies item where no group could be listed', () async {
      final run = startUp();
      run.container.read(initProvider.notifier).value = true;
      await pumpEventQueue();
      run.container.read(groupsFailureProvider.notifier).value = 'refused';
      await pumpEventQueue();

      expect(
        run.dock.every((items) => items.contains(PageLabel.proxies)),
        isTrue,
      );
    });

    test('never shows the proxies item in direct mode', () async {
      final run = startUp(mode: Mode.direct);

      await pumpEventQueue();
      run.container.read(initProvider.notifier).value = true;
      await pumpEventQueue();
      run.container.read(groupsProvider.notifier).value = [group('Proxy')];
      await pumpEventQueue();

      expect(
        run.dock.any((items) => items.contains(PageLabel.proxies)),
        isFalse,
      );
    });

    test('a rejected config, for which the core reports only the hidden '
        'GLOBAL, hides the proxies item in rule mode once init ends', () async {
      final run = startUp();

      await pumpEventQueue();
      run.container.read(groupsProvider.notifier).value = [
        group('GLOBAL', hidden: true),
      ];
      await pumpEventQueue();
      expect(run.dock.last, contains(PageLabel.proxies));
      run.container.read(initProvider.notifier).value = true;
      await pumpEventQueue();

      expect(run.dock.map((items) => items.contains(PageLabel.proxies)), [
        true,
        false,
      ]);
    });

    for (final (mode, kept) in [(Mode.rule, false), (Mode.global, true)]) {
      test('switching to a config without groups, for which the core reports '
          'only GLOBAL, ${kept ? 'keeps' : 'drops'} the proxies item in '
          '${mode.name} mode', () async {
        final run = startUp(mode: mode);
        run.container.read(initProvider.notifier).value = true;
        run.container.read(groupsProvider.notifier).value = [group('Proxy')];
        await pumpEventQueue();
        expect(run.dock.last, contains(PageLabel.proxies));
        run.dock.clear();

        run.container.read(groupsProvider.notifier).value = [
          group('GLOBAL', hidden: true),
        ];
        await pumpEventQueue();

        expect(
          run.dock.map((items) => items.contains(PageLabel.proxies)),
          kept ? isEmpty : [false],
        );
        expect(
          run.container
              .read(currentNavigationItemsStateProvider)
              .value
              .any((item) => item.label == PageLabel.proxies),
          kept,
        );
      });
    }
  });

  test('navigation providers select items for width and current page', () {
    container
        .read(viewSizeProvider.notifier)
        .update((_) => Size(maxMobileWidth.toDouble(), 800));
    final mobile = container.read(currentNavigationItemsStateProvider).value;
    expect(
      mobile.map((item) => item.label),
      containsAll([PageLabel.dashboard, PageLabel.profiles, PageLabel.tools]),
    );
    expect(
      mobile.map((item) => item.label),
      isNot(contains(PageLabel.requests)),
    );

    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 800));
    container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.requests);
    final desktop = container.read(navigationStateProvider);
    expect(desktop.viewMode, ViewMode.desktop);
    expect(desktop.currentIndex, greaterThan(0));
    expect(
      desktop.navigationItems[desktop.currentIndex].label,
      PageLabel.requests,
    );

    container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.resources);
    expect(container.read(navigationStateProvider).currentIndex, 0);
  });

  test('home pages keep desktop stacks only while the destination exists', () {
    container.listen(homePagesProvider, (_, _) {});
    final stacks = container.read(stackedDestinationsProvider.notifier);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    stacks.setStacked(PageLabel.logs, true);
    stacks.setStacked(PageLabel.tools, true);
    container.read(viewSizeProvider.notifier).value = const Size(500, 800);
    List<PageLabel> pages() => [
      for (final item in container.read(homePagesProvider).value) item.label,
    ];
    expect(pages(), contains(PageLabel.logs));
    expect(pages().where((label) => label == PageLabel.tools), hasLength(1));
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: false));
    expect(pages(), isNot(contains(PageLabel.logs)));
    expect(container.read(stackedDestinationsProvider), {PageLabel.tools});
  });

  test('requests joins the mobile bar only while HTTP is captured, and '
      'stays in the desktop sidebar either way', () {
    container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.requests);
    List<PageLabel> bar() => [
      for (final item
          in container.read(currentNavigationItemsStateProvider).value)
        item.label,
    ];
    List<PageLabel> tools() => [
      for (final item
          in container.read(moreToolsSelectorStateProvider).navigationItems)
        item.label,
    ];

    for (final enable in [false, true]) {
      for (final capture in [false, true]) {
        container
            .read(patchClashConfigProvider.notifier)
            .update(
              (state) => state.copyWith(
                mitm: state.mitm.copyWith(enable: enable, capture: capture),
              ),
            );
        final reason = 'decrypting: $enable, capturing: $capture';
        final joinsBar = enable && capture;

        container
            .read(viewSizeProvider.notifier)
            .update((_) => Size(maxMobileWidth.toDouble(), 800));
        expect(bar().contains(PageLabel.requests), joinsBar, reason: reason);
        expect(tools().contains(PageLabel.requests), !joinsBar, reason: reason);
        expect(
          container.read(shownPageLabelProvider),
          joinsBar ? PageLabel.requests : bar().first,
          reason: reason,
        );

        container
            .read(viewSizeProvider.notifier)
            .update((_) => const Size(1200, 800));
        expect(bar(), contains(PageLabel.requests), reason: reason);
        expect(
          container.read(shownPageLabelProvider),
          PageLabel.requests,
          reason: reason,
        );
      }
    }
  });

  test('usage leaves the desktop sidebar for the tools list while traffic '
      'statistics are off', () {
    final subscription = container.listen(
      currentNavigationItemsStateProvider,
      (_, _) {},
    );
    addTearDown(subscription.close);
    List<PageLabel> bar() => [
      for (final item in subscription.read().value) item.label,
    ];
    List<PageLabel> tools() => [
      for (final item
          in container.read(moreToolsSelectorStateProvider).navigationItems)
        item.label,
    ];
    container.read(currentPageLabelProvider.notifier).toPage(PageLabel.usage);

    for (final recording in [true, false, true]) {
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(trafficStatistics: recording));
      final reason = 'recording: $recording';

      container
          .read(viewSizeProvider.notifier)
          .update((_) => const Size(1200, 800));
      expect(bar().contains(PageLabel.usage), recording, reason: reason);
      expect(tools().contains(PageLabel.usage), !recording, reason: reason);
      expect(
        container.read(shownPageLabelProvider),
        recording ? PageLabel.usage : PageLabel.dashboard,
        reason: reason,
      );

      container
          .read(viewSizeProvider.notifier)
          .update((_) => Size(maxMobileWidth.toDouble(), 800));
      expect(bar(), isNot(contains(PageLabel.usage)), reason: reason);
      expect(tools(), contains(PageLabel.usage), reason: reason);
    }
  });

  test(
    'proxy list and tab providers filter groups and preserve selections',
    () {
      final profile = Profile.normal().copyWith(
        currentGroupName: 'Group B',
        unfoldSet: {'Group A'},
      );
      final groups = [
        const Group(
          name: 'Group A',
          type: GroupType.Selector,
          hidden: false,
          all: [
            Proxy(name: 'Alpha', type: 'Direct'),
            Proxy(name: 'Beta', type: 'Direct'),
          ],
        ),
        const Group(
          name: 'Group B',
          type: GroupType.URLTest,
          hidden: false,
          testUrl: 'https://group.test',
          all: [Proxy(name: 'Gamma', type: 'Direct')],
        ),
      ];
      _profiles(container).replace([profile]);
      container
          .read(currentProfileIdProvider.notifier)
          .update((_) => profile.id);
      container.read(groupsProvider.notifier).update((_) => groups);
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(mode: Mode.rule));
      container
          .read(viewSizeProvider.notifier)
          .update((_) => const Size(900, 800));

      expect(container.read(filterGroupsStateProvider('')).value, hasLength(2));
      final filtered = container.read(filterGroupsStateProvider('ALP')).value;
      expect(filtered, hasLength(1));
      expect(filtered.single.all.single.name, 'Alpha');

      container
          .read(queryProvider(QueryTag.proxies).notifier)
          .update((_) => 'ga');
      final list = container.read(proxiesListStateProvider);
      expect(list.groups.single.name, 'Group B');
      expect(list.currentUnfoldSet, {'Group A'});

      final tab = container.read(proxiesTabStateProvider);
      expect(tab.currentGroupName, 'Group B');
      expect(tab.groups.single.all.single.name, 'Gamma');
    },
  );

  test('proxy search matches the proxy type and needs every term', () {
    container
        .read(groupsProvider.notifier)
        .update(
          (_) => const [
            Group(
              name: 'Group A',
              type: GroupType.Selector,
              hidden: false,
              all: [
                Proxy(name: 'HK 01', type: 'Vmess'),
                Proxy(name: 'HK 02', type: 'Trojan'),
                Proxy(name: 'JP 01', type: 'Trojan'),
              ],
            ),
          ],
        );
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.rule));

    List<String> names(String query) => [
      for (final proxy
          in container.read(filterGroupsStateProvider(query)).value.single.all)
        proxy.name,
    ];

    expect(names('trojan'), ['HK 02', 'JP 01']);
    expect(names('hk TROJAN'), ['HK 02']);
    expect(container.read(filterGroupsStateProvider('hk jp')).value, isEmpty);
  });

  test('selection and delay providers resolve groups and profile state', () {
    final profile = Profile.normal().copyWith(
      selectedMap: {'Selector': 'Leaf'},
      unfoldSet: {'Selector'},
    );
    const groups = [
      Group(
        name: 'Selector',
        type: GroupType.Selector,
        all: [Proxy(name: 'Leaf', type: 'Direct')],
      ),
    ];
    _profiles(container).replace([profile]);
    container.read(currentProfileIdProvider.notifier).update((_) => profile.id);
    container.read(groupsProvider.notifier).update((_) => groups);
    container.read(delayDataSourceProvider.notifier).setDelays([
      const Delay(
        name: 'Leaf',
        url: 'https://www.gstatic.com/generate_204',
        value: 42,
      ),
    ]);

    expect(container.read(selectedMapProvider), {'Selector': 'Leaf'});
    expect(container.read(unfoldSetProvider), {'Selector'});
    expect(container.read(proxyNameProvider('Selector')), 'Leaf');
    expect(container.read(selectedProxyNameProvider('Selector')), 'Leaf');
    expect(
      container.read(realSelectedProxyStateProvider('Selector')).proxyName,
      'Leaf',
    );
    expect(container.read(delayProvider(proxyName: 'Selector')), 42);
  });

  test('theme and simple derived providers cover fallback branches', () {
    expect(container.read(currentBrightnessProvider), Brightness.dark);
    container
        .read(systemBrightnessProvider.notifier)
        .update((_) => Brightness.light);
    container
        .read(themeSettingProvider.notifier)
        .update((state) => state.copyWith(themeMode: ThemeMode.system));
    expect(container.read(currentBrightnessProvider), Brightness.light);

    final fallback = container.read(
      genColorSchemeProvider(Brightness.light, ignoreConfig: true),
    );
    expect(fallback.brightness, Brightness.light);
    final explicit = container.read(
      genColorSchemeProvider(Brightness.dark, color: const Color(0xFF9C27B0)),
    );
    expect(explicit.brightness, Brightness.dark);

    expect(
      container.read(realTestUrlProvider('https://custom.test')),
      'https://custom.test',
    );
  });

  test('a color scheme outlives the provider that generated it', () {
    final provider = genColorSchemeProvider(
      Brightness.dark,
      color: const Color(0xFF009688),
    );
    final first = container.read(provider);
    container.invalidate(provider);

    expect(container.read(provider), same(first));

    container
        .read(themeSettingProvider.notifier)
        .update((state) => state.copyWith(colorStyle: ColorStyle.soft));
    expect(container.read(provider), isNot(same(first)));
  });

  test('hotkey, profile, and extend providers expose defaults', () {
    const action = HotKeyAction(
      action: HotAction.start,
      key: 1,
      modifiers: {KeyboardModifier.control},
    );
    container.read(hotKeyActionsProvider.notifier).update((_) => [action]);
    expect(container.read(getHotKeyActionProvider(HotAction.start)), action);
    expect(
      container.read(getHotKeyActionProvider(HotAction.tun)).action,
      HotAction.tun,
    );

    final profile = Profile.normal();
    _profiles(container).replace([profile]);
    expect(container.read(profileProvider(profile.id)), profile);

    expect(
      container.read(accessControlStateProvider),
      const AccessControlProps(),
    );
  });

  test(
    'a custom profile is no proxy provider and has no config file',
    () async {
      final subscription = Profile.normal(label: 'Sub');
      final file = Profile.normal(label: 'File');
      final custom = Profile.custom(label: 'Mine');
      _profiles(container).replace([subscription, file, custom]);

      expect(container.read(profileProvidersProvider), {
        'Sub': subscription,
        'File': file,
      });
      expect(
        await container.read(sourcePreviewProvider(custom.id).future),
        isNull,
      );
    },
  );
}

TestProfiles _profiles(ProviderContainer container) {
  return container.read(profilesProvider.notifier) as TestProfiles;
}

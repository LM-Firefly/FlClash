import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/group_tabs.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/views/proxies/tab.dart';
import 'package:fl_clash/widgets/widgets.dart' show TabBarView;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/shown_run.dart';
import '../helpers/switched_page.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

Group _group(String name, List<int> members, {String? now}) => Group(
  type: GroupType.Selector,
  name: name,
  hidden: false,
  now: now,
  all: [for (final i in members) Proxy(name: '$name-$i', type: 'ss')],
);

void main() {
  late ProviderContainer container;
  late PageTabs tabs;
  late Profile other;

  Future<void> pump(WidgetTester tester, Widget view) async {
    const size = Size(500, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final profile = Profile.normal().copyWith(
      currentGroupName: 'A',
      unfoldSet: {'A'},
    );
    other = Profile.normal().copyWith(
      id: profile.id + 1,
      currentGroupName: 'A',
    );
    container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        runStateProvider.overrideWith(ShownRun.new),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        profilesProvider.overrideWith(() => TestProfiles([profile, other])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    container.read(groupsProvider.notifier).value = [
      _group('A', [0, 1, 2, 3]),
      _group('B', [0, 1]),
      _group('C', [0, 1]),
    ];
    tabs = PageTabs();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          homeBuilder: (child) => HostScaffold(body: child),
          child: tabs.wrap(view),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void land(List<Group> groups) =>
      container.read(groupsProvider.notifier).value = groups;

  List<Group> groupsWith(Group changed) => [
    for (final group in container.read(groupsProvider))
      group.name == changed.name ? changed : group,
  ];

  Finder card(String name) => find.byWidgetPredicate(
    (widget) => widget is ProxyCard && widget.proxy.name == name,
  );

  for (final (name, view) in const [
    ('list', ProxiesListView()),
    ('tab', ProxiesTabView()),
  ]) {
    group('the $name view', () {
      testWidgets('stays where it is as a Core takes over, which only then '
          'has a node in use and can test', (tester) async {
        await pump(tester, view);
        Group auto({String? now}) => Group(
          type: GroupType.URLTest,
          name: 'A',
          hidden: false,
          now: now,
          all: [for (var i = 0; i < 80; i++) Proxy(name: 'A-$i', type: 'ss')],
        );
        land(groupsWith(auto()));
        await tester.pumpAndSettle();
        final scrolled = find
            .ancestor(
              of: find.byType(ProxyCard),
              matching: find.byType(Scrollable),
            )
            .first;
        ScrollPosition position() =>
            tester.state<ScrollableState>(scrolled).position;
        position().jumpTo(200);
        await tester.pumpAndSettle();
        Finder bolts(bool canTest) => find.byWidgetPredicate(
          (widget) =>
              widget is GlyphIcon &&
              widget.glyph == AppGlyphs.bolt &&
              (widget.color == null) == canTest,
        );
        final inCards = find.descendant(
          of: find.byType(ProxyCard),
          matching: bolts(false),
        );
        expect(inCards, findsWidgets);
        expect(find.text('A-5', findRichText: true), findsOneWidget);

        container.shownRun.showCore(CoreStatus.connected, {
          'applied': {'state': 'unknown'},
        });
        land(groupsWith(auto(now: 'A-5')));
        await tester.pumpAndSettle();
        expect(position().pixels, 200);
        expect(container.read(unfoldSetProvider), {'A'});
        expect(inCards, findsNothing);
        expect(
          find.text('A-5', findRichText: true),
          view is ProxiesListView ? findsNWidgets(2) : findsOneWidget,
        );
      });

      testWidgets('leaves a group as built when another one changes', (
        tester,
      ) async {
        await pump(tester, view);
        final rebuilds = await rebuildsDuring(() async {
          land(groupsWith(_group('C', [0, 1, 2])));
          await tester.pump();
        });
        expect(rebuilds[ListHeader], view is ProxiesListView ? 1 : isNull);
        expect(rebuilds[ProxyGroupView], isNull);
        expect(rebuilds[ProxyCard], isNull);

        await tester.tap(find.text('C', findRichText: true).first);
        await tester.pumpAndSettle();
        expect(card('C-2'), findsOneWidget);
      });

      testWidgets('takes the last of the groups that land mid-switch once the '
          'page is still', (tester) async {
        await pump(tester, view);
        tabs.switching.value = true;
        final moving = await rebuildsDuring(() async {
          land(groupsWith(_group('A', [3, 2, 1, 0])));
          await tester.pump();
          land([
            _group('A', [9, 0]),
            _group('C', [0, 1]),
          ]);
          await tester.pump();
        });
        expect(moving[ProxyCard], isNull);
        expect(moving[ProxyGroupView], isNull);
        expect(moving[ListHeader], isNull);

        tabs.switching.value = false;
        await tester.pumpAndSettle();
        expect(card('A-9'), findsOneWidget);
        expect(card('A-3'), findsNothing);
        expect(find.text('B', findRichText: true), findsNothing);
        expect(find.text('C', findRichText: true), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('rests while hidden and returns with the latest groups', (
        tester,
      ) async {
        await pump(tester, view);
        tabs.shown.value = false;
        await tester.pump();
        final hidden = await rebuildsDuring(() async {
          land(groupsWith(_group('A', [8, 0])));
          await tester.pump();
        });
        expect(hidden[ProxyCard], isNull);
        expect(hidden[ProxyGroupView], isNull);
        expect(hidden[ListHeader], isNull);

        tabs.switching.value = true;
        tabs.shown.value = true;
        await tester.pump();
        expect(card('A-8'), findsOneWidget);
      });
    });
  }

  testWidgets('the bar following the current group leaves the page built', (
    tester,
  ) async {
    await pump(tester, const ProxiesView());
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(type: ProxiesType.tab));
    await tester.pumpAndSettle();
    final groupTabs = tester.widget(find.byType(GroupTabs));
    final testing = container.listen(
      currentGroupDelayTestingProvider,
      (_, _) {},
    );

    container.read(delayTestingGroupsProvider.notifier).start('C');
    await tester.pump();
    expect(testing.read(), isFalse);
    container.read(proxiesActionProvider.notifier).updateCurrentGroupName('C');
    await tester.pump();

    expect(testing.read(), isTrue);
    expect(tester.widget(find.byType(GroupTabs)), same(groupTabs));
  });

  testWidgets('the tab view returns with a tab for each group that changed '
      'while it was hidden', (tester) async {
    await pump(tester, const ProxiesTabView());
    tabs.shown.value = false;
    await tester.pump();
    land([
      _group('A', [0, 1]),
      _group('D', [0, 1]),
    ]);
    await tester.pump();

    tabs.shown.value = true;
    await tester.pump();
    final groupTabs = tester.widget<GroupTabs>(find.byType(GroupTabs));
    expect([for (final group in groupTabs.groups) group.name], ['A', 'D']);
    expect(groupTabs.controller.length, 2);
    expect(
      tester.widget<TabBarView>(find.byType(TabBarView)).children,
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('another profile with the same groups keeps scroll positions of '
      'its own', (tester) async {
    await pump(tester, const ProxiesTabView());
    land(groupsWith(_group('A', [for (var i = 0; i < 80; i++) i])));
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ProxyGroupView),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;
    await tester.drag(find.byType(ProxyGroupView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final scrolled = offset();
    expect(scrolled, greaterThan(0));

    final id = container.read(currentProfileIdProvider);
    container.read(currentProfileIdProvider.notifier).value = other.id;
    await tester.pumpAndSettle();
    expect(offset(), 0);

    container.read(currentProfileIdProvider.notifier).value = id;
    await tester.pumpAndSettle();
    expect(offset(), scrolled);
  });

  test('a group that did not change stays the same object without its '
      'selection', () {
    final container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        profilesProvider.overrideWith(TestProfiles.new),
      ],
    );
    addTearDown(container.dispose);
    List<Group> shown() => container.read(currentGroupsStateProvider).value;
    final kept = _group('A', [0, 1], now: 'A-1').copyWith(
      all: const [Proxy(name: 'Auto', type: 'URLTest', now: 'A-0')],
    );
    container.listen(currentGroupsStateProvider, (_, _) {});
    container.read(groupsProvider.notifier).value = [
      kept,
      _group('B', [0], now: 'B-0'),
    ];
    final before = shown();
    expect(before.first.now, '');
    expect(before.first.all.single.now, '');

    container.read(groupsProvider.notifier).value = [
      kept,
      _group('B', [0, 1], now: 'B-1'),
    ];
    expect(shown().first, same(before.first));
    expect(shown().last.all, hasLength(2));
  });
}

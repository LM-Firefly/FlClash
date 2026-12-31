import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/landing_dialog.dart';
import 'package:fl_clash/views/proxies/landing_path.dart';
import 'package:fl_clash/views/proxies/path_mark.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/landings.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';

const _home = LinkedProxy(proxy: 1, name: 'Home');
const _nodes = [
  Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'near'),
  _near,
];
const _near = Proxy(name: 'near', type: 'Shadowsocks');

class _RecordingProxiesAction extends ProxiesAction {
  static final picks = <String>[];

  @override
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async => picks.add(proxyName);
}

PathHop _hop(String name, {bool isExit = false, LandingFault? fault}) =>
    (name: name, tests: name, type: 'ss', isExit: isExit, fault: fault);

TextButton _testButton(WidgetTester tester) => tester.widget<TextButton>(
  find.widgetWithText(TextButton, currentAppLocalizations.landingTest),
);

/// The frames asked for within [time].
Future<int> _framesOf(WidgetTester tester, Duration time) async {
  const step = Duration(milliseconds: 16);
  var frames = 0;
  for (var past = Duration.zero; past < time; past += step) {
    await tester.binding.delayed(step);
    if (tester.binding.hasScheduledFrame) {
      frames++;
      await tester.pump();
    }
  }
  return frames;
}

void main() {
  setUpAll(() => loadAppLocalizations(const Locale('en')));

  final straight = [
    landingGroup('G', const [_near]),
    landingGroup('H', const [_near]),
  ];

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(500, 900),
    ProfileOverrides overrides = const ProfileOverrides(),
    List<Landing> Function()? landings,
    bool isRunning = false,
    List<Group>? groups,
    ProfileType profileType = ProfileType.url,
    ProxiesType type = ProxiesType.tab,
  }) async {
    setTestView(tester, size);
    final container = landingContainer(
      overrides: overrides,
      groups: groups ?? [landingGroup('G', _nodes), landingGroup('H', _nodes)],
      type: profileType,
      landings: landings,
      size: size,
      others: [
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        if (isRunning) isStartProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(type: type));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: page),
      ),
    );
    return container;
  }

  Finder plane() => find.descendant(
    of: find.byType(AppBar),
    matching: find.byGlyph(AppGlyphs.send),
  );

  for (final (name, size) in const [
    ('a phone', Size(500, 900)),
    ('a desktop', Size(1200, 800)),
  ]) {
    testWidgets('the bar on $name shows whether the group on show exits by a '
        'proxy, in no menu', (tester) async {
      final l = currentAppLocalizations;
      Future<void> show(Map<String, LinkedProxy> links, Landing? made) async {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          const ProxiesView(),
          size: size,
          groups: straight,
          overrides: ProfileOverrides(landingProxies: links),
          landings: () => [?made],
        );
        await tester.pumpAndSettle();
      }

      IconButton button() => tester.widget<IconButton>(
        find.ancestor(of: plane(), matching: find.byType(IconButton)),
      );
      Color? color() => tester.widget<GlyphIcon>(plane()).color;

      await show(const {}, null);
      expect(plane(), findsNothing);

      await show(const {'G': _home}, landing('G', 'Home'));
      expect(button().tooltip, '${l.landingViewPath}, G');
      expect(button().onPressed, isNotNull);
      final whole = color();

      await show(const {
        'G': _home,
      }, landing('G', 'Home', exitFault: LandingFault.deleted));
      expect(button().tooltip, contains(l.disconnected));
      expect(color(), isNot(whole));

      await show(const {'H': _home}, landing('H', 'Home'));
      expect(button().tooltip, l.landingNoneFor('G'));
      expect(button().onPressed, isNull);
      expect(color(), isNot(whole));

      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byGlyph(AppGlyphs.more),
        ),
      );
      await tester.pumpAndSettle();
      expect(plane(), findsOneWidget);
      expect(find.textContaining(l.landingViewPath), findsNothing);
    });
  }

  testWidgets(
    'the bar has a plane only where a group has an exit of its own, '
    'grey for one that picked a chained proxy, and none for picking a proxy',
    (tester) async {
      Future<void> show(
        ProfileType profileType, {
        Map<String, LinkedProxy> links = const {},
        bool isPicker = false,
      }) async {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          ProxiesView(picker: isPicker),
          profileType: profileType,
          overrides: ProfileOverrides(landingProxies: links),
          landings: () => [if (links.isNotEmpty) landing('H', 'Home')],
        );
        await tester.pumpAndSettle();
      }

      for (final profileType in [ProfileType.url, ProfileType.custom]) {
        await show(profileType);
        expect(find.byType(PathMark), findsOneWidget, reason: '$profileType');
        expect(plane(), findsNothing, reason: '$profileType');

        await show(profileType, links: const {'H': _home});
        final button = tester.widget<IconButton>(
          find.ancestor(of: plane(), matching: find.byType(IconButton)),
        );
        expect(button.onPressed, isNull, reason: '$profileType');
      }

      await show(ProfileType.url, links: const {'H': _home}, isPicker: true);
      expect(plane(), findsNothing);
    },
  );

  final nested = [
    landingGroup('All', const [
      Proxy(name: 'G', type: 'Selector'),
      Proxy(name: 'H', type: 'Selector'),
      ..._nodes,
    ]),
    landingGroup('G', _nodes),
    landingGroup('H', const [_near]),
  ];

  testWidgets('of the folded groups of the list only the one with an exit of '
      'its own is marked', (tester) async {
    await pump(
      tester,
      const ProxiesView(),
      type: ProxiesType.list,
      groups: nested,
      overrides: const ProfileOverrides(landingProxies: {'H': _home}),
      landings: () => [landing('H', 'Home')],
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byGlyph(AppGlyphs.send));
    await tester.pumpAndSettle();
    final dialog = tester.widget<LandingDialog>(find.byType(LandingDialog));
    expect((dialog.name, dialog.isGroup), ('H', true));
  });

  testWidgets('a group among the cards is marked only for an exit of its own', (
    tester,
  ) async {
    await pump(
      tester,
      const ProxiesView(),
      groups: nested,
      overrides: const ProfileOverrides(landingProxies: {'H': _home}),
      landings: () => [landing('H', 'Home')],
    );
    await tester.pumpAndSettle();

    expect(
      {
        for (final mark in tester.widgetList<PathMark>(find.byType(PathMark)))
          (mark.name, mark.isGroup),
      },
      {('H', true), ('exit', false)},
    );
  });

  testWidgets('the plane of a card opens the path and picks nothing', (
    tester,
  ) async {
    _RecordingProxiesAction.picks.clear();
    await pump(tester, const ProxiesView());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PathMark));
    await tester.pumpAndSettle();

    expect(
      tester.widget<LandingDialog>(find.byType(LandingDialog)).name,
      'exit',
    );
    expect(_RecordingProxiesAction.picks, isEmpty);
  });

  testWidgets('a path says the one thing that matters most, and is tested only '
      'where the Core runs it', (tester) async {
    final l = currentAppLocalizations;
    final notes = [
      l.landingRefused,
      l.readFailed,
      l.notRunning,
      l.landingGlobalMode,
      l.landingNoUdp('near'),
    ];
    List<Landing> made({LandingFault? fault, bool hasUdp = false}) => [
      landing(
        'G',
        'Home',
        exitFault: fault,
        withoutUdp: hasUdp ? const [] : const ['near'],
      ),
    ];
    Future<ProviderContainer> show(
      List<Landing> Function() landings, {
      required String? note,
      required bool canTest,
      bool isRunning = false,
      bool isGlobal = true,
    }) async {
      final container = await pump(
        tester,
        const LandingDialog('G', isGroup: true),
        overrides: const ProfileOverrides(landingProxies: {'G': _home}),
        landings: landings,
        isRunning: isRunning,
      );
      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith(mode: isGlobal ? Mode.global : Mode.rule),
          );
      await tester.pump(const Duration(seconds: 1));
      expect(
        [
          for (final text in notes)
            if (find.text(text).evaluate().isNotEmpty) text,
        ],
        [?note],
      );
      expect(_testButton(tester).onPressed != null, canTest, reason: note);
      return container;
    }

    Future<void> close() => tester.pumpWidget(const SizedBox());

    await show(
      () => made(fault: LandingFault.deleted),
      note: l.landingRefused,
      canTest: false,
    );
    await close();
    await show(
      () => throw StateError('unread'),
      note: l.readFailed,
      canTest: false,
    );
    await close();
    await show(made, note: l.notRunning, canTest: false);
    await close();
    await show(made, note: l.landingGlobalMode, canTest: true, isRunning: true);
    await close();
    await show(
      made,
      note: l.landingNoUdp('near'),
      canTest: true,
      isRunning: true,
      isGlobal: false,
    );
    await close();
    final container = await show(
      () => made(hasUdp: true),
      note: null,
      canTest: true,
      isRunning: true,
      isGlobal: false,
    );

    container.shownRun.showCore(CoreStatus.connected, {'unapplied': true});
    await tester.pump();
    expect(_testButton(tester).onPressed, isNull);
    await close();
  });

  testWidgets('a path shows no delay measured while a group on its way stood '
      'for another proxy', (tester) async {
    const far = Proxy(name: 'far', type: 'Vmess');
    const exit = Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'H');
    List<Group> groups(String now) => [
      landingGroup('G', const [exit]),
      landingGroup('H', const [_near, far], now: now),
    ];
    final container = await pump(
      tester,
      const LandingDialog('exit', isGroup: false),
      groups: groups('near'),
      isRunning: true,
    );
    Future<Map<String, int?>> delays() async {
      await tester.pump(const Duration(seconds: 1));
      final path = tester.widget<LandingPath>(find.byType(LandingPath));
      return {
        for (final (index, hop) in path.hops.indexed)
          hop.name: path.delays[index],
      };
    }

    final url = container.read(realTestUrlProvider(null));
    container.read(proxiesActionProvider.notifier).setDelays([
      Delay(name: 'near', url: url, value: 50),
      Delay(name: 'far', url: url, value: 70),
      Delay(name: 'exit', url: url, value: 120),
    ]);
    expect(await delays(), {'near': 50, 'exit': 120});

    container.read(groupsProvider.notifier).value = groups('far');
    expect(await delays(), {'far': 70, 'exit': null});

    container.read(groupsProvider.notifier).value = groups('near');
    expect(await delays(), {'near': 50, 'exit': 120});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a path opened from a card is tested with the address of its '
      'group', (tester) async {
    const own = 'http://own.example/204';
    final container = await pump(
      tester,
      const ProxiesView(),
      groups: [landingGroup('G', _nodes).copyWith(testUrl: own)],
    );
    container.read(proxiesActionProvider.notifier).setDelays(const [
      Delay(name: 'near', url: own, value: 50),
      Delay(name: 'exit', url: own, value: 120),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PathMark));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.widget<LandingPath>(find.byType(LandingPath)).delays, [
      50,
      120,
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing moves on once the dialog is closed', (tester) async {
    await pump(tester, const ProxiesView(), isRunning: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PathMark));
    await tester.pump();
    expect(await _framesOf(tester, const Duration(seconds: 4)), isPositive);

    await tester.tap(find.text(currentAppLocalizations.close));
    await tester.pumpAndSettle();

    expect(find.byType(LandingDialog), findsNothing);
    expect(await _framesOf(tester, const Duration(seconds: 4)), 0);
  });

  group('the drawn path', () {
    Future<void> draw(
      WidgetTester tester,
      List<PathHop> hops, {
      bool isRunning = true,
      bool isStill = false,
      List<int?>? delays,
      List<bool>? pending,
    }) => tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        overrides: [noProfiles],
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
            child: HostScaffold(
              body: LandingPath(
                hops: hops,
                delays: delays ?? [for (final _ in hops) null],
                pending: pending ?? [for (final _ in hops) false],
                isRunning: isRunning,
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('rebuilds nothing as it moves', (tester) async {
      await draw(tester, [_hop('near'), _hop('exit', isExit: true)]);
      await tester.pump(const Duration(seconds: 2));
      final rebuilt = <String>[];
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add('${element.widget.runtimeType}');
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      final frames = await _framesOf(tester, const Duration(seconds: 2));
      debugOnRebuildDirtyWidget = null;

      expect(frames, isPositive);
      expect(rebuilt, isEmpty);
    });

    testWidgets('asks for no frame where it is cut or not run, with reduced '
        'motion, and after a minute', (tester) async {
      final whole = [_hop('near'), _hop('exit', isExit: true)];
      Future<int> framesAfter(Future<void> Function() open) async {
        await tester.pumpWidget(const SizedBox());
        await open();
        await _framesOf(tester, const Duration(seconds: 3));
        return _framesOf(tester, const Duration(seconds: 4));
      }

      expect(
        await framesAfter(
          () => draw(tester, [
            _hop('near'),
            _hop('exit', isExit: true, fault: LandingFault.gone),
          ]),
        ),
        0,
      );

      expect(await framesAfter(() => draw(tester, whole, isRunning: false)), 0);

      expect(await framesAfter(() => draw(tester, whole, isStill: true)), 0);

      expect(
        await framesAfter(
          () => draw(
            tester,
            whole,
            isStill: true,
            delays: [50, 120],
            pending: [true, true],
          ),
        ),
        0,
      );

      expect(
        await framesAfter(
          () => draw(tester, [
            for (final name in ['a', 'b', 'c']) _hop(name),
            _hop('exit', isExit: true),
          ]),
        ),
        isPositive,
      );
      await tester.pump(const Duration(milliseconds: 55500));
      expect(await _framesOf(tester, const Duration(seconds: 10)), 0);
    });

    testWidgets('takes the answers of a test in the order of the path', (
      tester,
    ) async {
      final hops = [_hop('near'), _hop('exit', isExit: true)];
      Finder shown(String text) =>
          find.textContaining(text, findRichText: true);

      await draw(tester, hops, delays: [50, 120]);
      await tester.pump(const Duration(seconds: 2));
      expect(shown('+70 ms'), findsOneWidget);

      await draw(tester, hops, delays: [50, 120], pending: [true, true]);
      await draw(tester, hops, delays: [50, 200], pending: [true, false]);
      await tester.pump(const Duration(seconds: 1));
      expect(shown('+70 ms'), findsOneWidget);
      expect(shown('200 ms'), findsNothing);

      await draw(tester, hops, delays: [60, 200]);
      await tester.pump(const Duration(seconds: 1));
      expect(shown('60 ms'), findsOneWidget);
      expect(shown('+140 ms'), findsOneWidget);
      expect(shown('200 ms'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a hop that timed out says so, and the path has no whole '
        'delay', (tester) async {
      final l = currentAppLocalizations;
      final hops = [_hop('near'), _hop('exit', isExit: true)];
      for (final delays in [
        [delayTimedOutValue, 180],
        [60, delayTimedOutValue],
      ]) {
        await draw(tester, hops, delays: delays);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(l.timeout), findsOneWidget);
        expect(
          find.textContaining(l.landingWholePath, findRichText: true),
          findsNothing,
        );
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leaves nothing listening however often it changes', (
      tester,
    ) async {
      var curves = 0;
      void count(ObjectEvent event) {
        if (event.object is CurvedAnimation) {
          curves += switch (event) {
            ObjectCreated() => 1,
            ObjectDisposed() => -1,
            _ => 0,
          };
        }
      }

      await draw(tester, [_hop('first'), _hop('exit', isExit: true)]);
      await tester.pump(const Duration(seconds: 2));
      FlutterMemoryAllocations.instance.addListener(count);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(count),
      );
      for (var change = 0; change < 10; change++) {
        await draw(tester, [_hop('front $change'), _hop('exit', isExit: true)]);
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(curves, 0);
      expect(tester.takeException(), isNull);
    });
  });
}

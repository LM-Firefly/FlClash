import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailnet_hero.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/config_warnings_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_builtin.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_card.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_deck.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_focus.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_route.dart';
import 'package:fl_clash/views/dashboard/widgets/run_live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/glyph_finders.dart';
import '../../helpers/host.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/module_reads.dart';
import '../../helpers/shown_run.dart';
import '../../helpers/shown_update.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

final _profile = Profile.normal(label: 'My subscription');

const _downloading = AppUpdateStateDownloading(
  tag: 'v0.9.4',
  received: 29,
  total: 100,
);
const _ready = AppUpdateStateReady(tag: 'v0.9.4');

AppUpdateState _received(int bytes, {int? of}) =>
    AppUpdateStateDownloading(tag: 'v0.9.4', received: bytes, total: of);

void main() {
  late ProviderContainer container;
  var separate = false;
  var toAgree = <MitmModule>[];

  setUp(() {
    separate = false;
    toAgree = [];
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([_profile])),
        mitmModulesToAgreeProvider.overrideWith((ref) => toAgree),
        separateCoreProvider.overrideWith((_) => separate),
        coreHostingProvider.overrideWithValue(const ChildProcessHosting()),
      ],
    );
    addTearDown(() => container.dispose());
    container.listen(appSettingProvider, (_, _) {});
    globalState.container = container;
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '0.9.3',
      buildNumber: '1',
    );
    container.showRunTime(1, core: CoreStatus.connected);
  });

  // A starting core spins, so the deck never settles on its own.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// A running core's card counts its connections for as long as it is shown.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> pumpButton(
    WidgetTester tester, {
    bool separateCore = false,
    bool glass = false,
    Size size = const Size(800, 900),
  }) async {
    separate = separateCore;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: HostScaffold(
            body: Padding(
              padding: const EdgeInsets.only(left: 400, top: 40),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  height: 44,
                  child: TonalButtonTheme(
                    glass: glass,
                    child: const LiveStatusButton(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);
  }

  Future<void> openByKey(
    WidgetTester tester, [
    LogicalKeyboardKey key = LogicalKeyboardKey.select,
  ]) async {
    final inner = find.descendant(
      of: find.byType(LiveStatusButton),
      matching: find.byType(Row),
    );
    Focus.of(tester.element(inner.first)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  Finder front(String text) => find.text(text).hitTestable();

  Finder badge(String label) => find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  );

  testWidgets(
    'shows a running core only when separateCoreProvider says it is separate',
    (tester) async {
      Future<void> pumpDefault({required bool separate}) async {
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([_profile])),
            mitmModulesToAgreeProvider.overrideWith((ref) => const []),
            separateCoreProvider.overrideWithValue(separate),
          ],
        );
        addTearDown(scoped.dispose);
        scoped.showRunTime(1, core: CoreStatus.connected);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: scoped,
            child: const TestApp(
              locale: Locale('en'),
              child: HostScaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(height: 44, child: LiveStatusButton()),
                ),
              ),
            ),
          ),
        );
        await settle(tester);
      }

      await pumpDefault(separate: false);
      expect(find.byTooltip('Live status'), findsNothing);

      await pumpDefault(separate: true);
      expect(find.byTooltip('Live status'), findsOneWidget);
    },
  );

  group('a card with a list', () {
    Future<void> openList(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      container.read(viewSizeProvider.notifier).value = size;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            locale: const Locale('en'),
            child: HostScaffold(
              body: Builder(
                builder: (context) => GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    LiveStatusRoute(
                      anchor: Rect.fromLTWH(size.width - 60, 8, 44, 44),
                      barrierColor: const Color(0x80000000),
                      barrierLabel: 'Close',
                      watch: (_) => const [_ListStatus(30)],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await settle(tester);
    }

    Rect cardRect(WidgetTester tester) =>
        tester.getRect(find.byKey(const ValueKey<Object>(_ListStatus)).last);

    testWidgets(
      'grows down from under the bar on a desktop, scrolls by key and shrinks '
      'back',
      (tester) async {
        await openList(tester, const Size(1200, 900));
        final rest = cardRect(tester);
        expect(rest.height, 300);

        await tester.tap(front('All'));
        await settle(tester);
        final open = cardRect(tester);
        expect(open.top, rest.top);
        expect(open.height, liveStatusMaxCardHeight);
        expect(front('Less'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester);
        expect(Focus.of(tester.element(front('Less'))).hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester);
        final list = tester.state<ScrollableState>(
          find.byType(Scrollable).last,
        );
        expect(list.position.pixels, greaterThan(0));

        await tester.tap(front('Less'));
        await settle(tester);
        expect(cardRect(tester), rest);
      },
    );

    testWidgets('grows about its center on a phone', (tester) async {
      await openList(tester, const Size(390, 844));
      final rest = cardRect(tester);

      await tester.tap(front('All'));
      await settle(tester);
      final open = cardRect(tester);
      expect(open.height, greaterThan(rest.height));
      expect(open.center.dy, closeTo(rest.center.dy, 0.5));
    });
  });

  Future<void> openDeck(
    WidgetTester tester,
    List<LiveStatus>? statuses, {
    bool separateCore = false,
    bool remote = true,
    bool byTouch = false,
  }) async {
    separate = separateCore;
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = const Size(960, 540);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          remoteFocus: remote,
          child: HostScaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  LiveStatusRoute(
                    anchor: const Rect.fromLTWH(900, 8, 44, 44),
                    barrierColor: const Color(0x80000000),
                    barrierLabel: 'Close',
                    watch: statuses == null
                        ? watchLiveStatuses
                        : (_) => statuses,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    if (byTouch) {
      await tester.tap(find.text('Open'));
    } else {
      Focus.of(tester.element(find.text('Open'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
    }
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  bool focused(WidgetTester tester, Finder finder) =>
      Focus.of(tester.element(finder)).hasPrimaryFocus;

  const ready = UpdateStatus('v0.9.4');
  const running = CoreRunStatus(CorePhase.running);

  group('by a TV remote', () {
    final discard = find.descendant(
      of: find.byType(DashboardIconButton),
      matching: find.byType(GlyphIcon),
    );

    testWidgets('lands on the action and reaches the close button', (
      tester,
    ) async {
      await openDeck(tester, const [ready]);
      expect(focused(tester, front('Install update')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, discard), isTrue);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Install update')), isTrue);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(focused(tester, find.text('Open')), isTrue);
    });

    testWidgets('leaves focus alone while the cards move', (tester) async {
      await openDeck(tester, const [ready, running]);
      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is LandOnArrival) rebuilt++;
      };
      try {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }

      // Once for the card that leaves the front and once for the one taking it.
      expect(rebuilt, 2);
      await close(tester);
    });

    testWidgets('lands on the question past a card with no control', (
      tester,
    ) async {
      await openDeck(tester, const [
        CoreRunStatus(CorePhase.starting),
        UpdateStatus('v0.9.4', _downloading),
      ]);
      await press(tester, LogicalKeyboardKey.arrowDown);

      await press(tester, LogicalKeyboardKey.select);
      expect(focused(tester, front('Cancel')), isTrue);
      expect(find.text('Stop').hitTestable(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(focused(tester, front('Cancel')), isTrue);
      await settle(tester);
      expect(find.text('Stop').hitTestable(), findsNothing);
      expect(focused(tester, front('Cancel')), isTrue);
    });

    testWidgets('keeps the arrows when the control leaves', (tester) async {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      container.shownUpdate = _ready;
      await openDeck(tester, null, separateCore: true);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Force restart')), isTrue);

      container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
      await settle(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);

      expect(focused(tester, front('Install update')), isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('lands on a control the front card gains', (tester) async {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
      await openDeck(tester, null, separateCore: true);

      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await settle(tester);

      expect(focused(tester, front('Force restart')), isTrue);
      await close(tester);
    });

    testWidgets('flips once the front card has nothing further that way', (
      tester,
    ) async {
      await openDeck(tester, const [ready, running]);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Force restart')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, front('Install update')), isTrue);
      await close(tester);
    });

    testWidgets('keeps stepping past a card with no control', (tester) async {
      await openDeck(tester, const [CoreRunStatus(CorePhase.starting), ready]);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Install update')), isTrue);
    });

    testWidgets('lands on the question and back on the action', (tester) async {
      await openDeck(tester, const [running]);

      await press(tester, LogicalKeyboardKey.select);
      expect(focused(tester, front('Cancel')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, front('Restart')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.select);
      expect(focused(tester, front('Force restart')), isTrue);
      await close(tester);
    });
  });

  group('by keys on any device', () {
    Future<void> pumpTwoCards(WidgetTester tester) async {
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      container.shownUpdate = _downloading;
      await pumpButton(tester);
    }

    Future<void> openTwoByKey(
      WidgetTester tester, [
      LogicalKeyboardKey key = LogicalKeyboardKey.select,
    ]) async {
      await pumpTwoCards(tester);
      await openByKey(tester, key);
    }

    testWidgets('lands on the action and reaches the next card by arrows', (
      tester,
    ) async {
      await openTwoByKey(tester);
      expect(focused(tester, front('Restart core')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Cancel')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, front('Restart core')), isTrue);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(focused(tester, find.byType(GlyphIcon).first), isTrue);
    });

    testWidgets('waits for a key when the deck opens by touch', (tester) async {
      await pumpTwoCards(tester);
      await open(tester);
      expect(focused(tester, front('Restart core')), isFalse);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Restart core')), isTrue);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Cancel')), isTrue);
    });

    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowDown,
    ]) {
      testWidgets('lands on the only card opened by touch at the first '
          '${key.keyLabel}', (tester) async {
        await openDeck(
          tester,
          const [CoreRunStatus(CorePhase.stopped)],
          remote: false,
          byTouch: true,
        );
        expect(focused(tester, front('Restart core')), isFalse);

        await press(tester, key);
        expect(focused(tester, front('Restart core')), isTrue);
      });
    }

    testWidgets('lands on a question asked by touch at the first arrow', (
      tester,
    ) async {
      await openDeck(tester, const [running], remote: false, byTouch: true);
      await tester.tap(front('Force restart'));
      await settle(tester);
      expect(focused(tester, front('Cancel')), isFalse);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Cancel')), isTrue);
      await close(tester);
    });

    testWidgets('flips past a card with no control opened by touch', (
      tester,
    ) async {
      await openDeck(
        tester,
        const [CoreRunStatus(CorePhase.starting), ready],
        remote: false,
        byTouch: true,
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, front('Install update')), isTrue);
    });

    testWidgets('waits for the first arrow on a TV opened by pointer', (
      tester,
    ) async {
      await openDeck(tester, const [ready], byTouch: true);
      expect(focused(tester, front('Install update')), isFalse);

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(tester, front('Install update')), isTrue);
    });

    for (final remote in [false, true]) {
      testWidgets('keeps every arrow inside the deck beside the sidebar'
          '${remote ? ' on a TV' : ''}', (tester) async {
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.connected;
        container.shownUpdate = _ready;
        separate = true;
        tester.view.physicalSize = const Size(960, 540);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: TestApp(
              locale: const Locale('en'),
              remoteFocus: remote,
              child: Row(
                children: [
                  TextButton(onPressed: () {}, child: const Text('Side')),
                  Expanded(
                    child: FocusTraversalGroup(
                      policy: PageTraversalPolicy(),
                      child: Navigator(
                        onGenerateRoute: (_) => PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => const HostScaffold(
                            body: Padding(
                              padding: EdgeInsets.only(left: 400, top: 40),
                              child: SizedBox(
                                height: 44,
                                child: LiveStatusButton(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await settle(tester);
        bool inDeck() =>
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<LiveStatusDeck>() !=
            null;
        Focus.of(tester.element(find.byType(GlyphIcon).first)).requestFocus();
        await tester.pump();
        await press(tester, LogicalKeyboardKey.select);
        expect(focused(tester, front('Install update')), isTrue);

        for (final key in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
        ]) {
          await press(tester, key);
          expect(focused(tester, front('Install update')), isTrue);
        }

        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.select);
        expect(focused(tester, front('Cancel')), isTrue);
        for (final key in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
        ]) {
          await press(tester, key);
          expect(inDeck(), isTrue, reason: '$key');
        }
        await close(tester);
      });
    }

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets(
        'takes a desktop keyboard opening by ${key.debugName} through the '
        'controls first',
        variant: TargetPlatformVariant.only(TargetPlatform.macOS),
        (tester) async {
          await openTwoByKey(tester, key);
          expect(focused(tester, front('Restart core')), isTrue);

          await press(tester, LogicalKeyboardKey.arrowDown);
          expect(focused(tester, front('Cancel')), isTrue);
        },
      );
    }

    for (final remote in [false, true]) {
      testWidgets('keeps Tab on the only control'
          '${remote ? ' on a TV' : ''}', (tester) async {
        await openDeck(tester, const [
          CoreRunStatus(CorePhase.stopped),
        ], remote: remote);
        expect(focused(tester, front('Restart core')), isTrue);

        await press(tester, LogicalKeyboardKey.tab);
        expect(focused(tester, front('Restart core')), isTrue);
      });
    }
  });

  testWidgets('is gone while nothing is happening', (tester) async {
    await pumpButton(tester);

    expect(find.byTooltip('Live status'), findsNothing);
  });

  testWidgets('wears the most important status and counts the rest', (
    tester,
  ) async {
    container.shownUpdate = _downloading;
    await pumpButton(tester);

    expect(badge('Downloading update, 29%'), findsOneWidget);

    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await settle(tester);

    expect(badge('Core stopped, 2'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('shows an update in progress and a finished one as full', (
    tester,
  ) async {
    container.shownUpdate = _downloading;
    await pumpButton(tester);

    expect(find.text('29%'), findsOneWidget);

    container.shownUpdate = _ready;
    await settle(tester);

    expect(badge('Update ready, 100%'), findsOneWidget);
  });

  group('the status button', () {
    Size button(WidgetTester tester) =>
        tester.getSize(find.byType(FilledButton));

    Finder paintedIcon(Finder parent) => find.descendant(
      of: parent,
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null,
      ),
    );

    testWidgets('paints a 24 check and a 20 error in the same circle', (
      tester,
    ) async {
      await pumpButton(tester, separateCore: true);
      expect(button(tester), const Size.square(44));
      expect(
        tester.getSize(paintedIcon(find.byGlyph(AppGlyphs.check))),
        const Size.square(24),
      );
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(button(tester), const Size.square(44));
      await settle(tester);
      expect(button(tester), const Size.square(44));
      expect(
        tester.getSize(paintedIcon(find.byGlyph(AppGlyphs.error))),
        const Size.square(20),
      );
    });

    testWidgets(
      'uses primary glass only once the download shows a percentage',
      (tester) async {
        container.shownUpdate = _received(25);
        await pumpButton(tester, glass: true);
        final pane = find.descendant(
          of: find.byType(FilledButton),
          matching: find.byType(LiquidGlass),
        );
        final scheme = tester.element(pane).colorScheme;
        expect(
          tester.widget<LiquidGlass>(pane).style,
          LiquidGlassStyle.regular(scheme),
        );
        expect(
          tester
              .widget<ActivityIndicator>(find.byType(ActivityIndicator))
              .color,
          scheme.onSurface,
        );

        container.shownUpdate = _downloading;
        await settle(tester);
        expect(
          tester.widget<LiquidGlass>(pane).style,
          LiquidGlassStyle.tinted(scheme, scheme.primary),
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('29%'))).style.color,
          scheme.onPrimary,
        );
      },
    );

    testWidgets(
      'interpolates one glass pane even when a tint changes mid-flight',
      (tester) async {
        container.shownUpdate = _downloading;
        await pumpButton(tester, glass: true, separateCore: true);
        final pane = find.descendant(
          of: find.byType(FilledButton),
          matching: find.byType(LiquidGlass),
        );
        final element = tester.element(pane);
        final scheme = element.colorScheme;
        final regular = LiquidGlassStyle.regular(scheme);
        final primary = LiquidGlassStyle.tinted(scheme, scheme.primary);
        final ready = LiquidGlassStyle.tinted(scheme, scheme.successFill);
        final stopped = LiquidGlassStyle.tinted(scheme, scheme.errorFill);
        const motion = PressSurface.lookMotion;
        final half = motion.duration ~/ 2;
        final progress = motion.curve.transform(0.5);

        LiquidGlassStyle style() {
          expect(pane, findsOneWidget);
          expect(tester.element(pane), same(element));
          return tester.widget<LiquidGlass>(pane).style;
        }

        expect(style(), primary);
        container.shownUpdate = _ready;
        await tester.pump();
        await tester.pump(half);
        final middle = LiquidGlassStyle.lerp(primary, ready, progress);
        expect(style(), middle);
        expect(middle.tint, isNot(ready.tint));
        expect(middle.tint, isNot(primary.tint));

        final core = container.read(coreStatusProvider.notifier);
        core.value = CoreStatus.disconnected;
        await tester.pump();
        expect(style(), middle);
        await tester.pump(half);
        expect(style(), LiquidGlassStyle.lerp(middle, stopped, progress));
        await tester.pump(half);
        expect(style(), stopped);

        core.value = CoreStatus.connecting;
        await tester.pump();
        await tester.pump(half);
        expect(style(), LiquidGlassStyle.lerp(stopped, primary, progress));
        await tester.pump(half);
        expect(style(), primary);

        container.shownUpdate = const AppUpdateStateIdle();
        await tester.pump();
        await tester.pump(half);
        expect(style(), LiquidGlassStyle.lerp(primary, regular, progress));
        await tester.pump(half);
        expect(style(), regular);
        await tester.pump(HeldCoreStatus.minimumStart);
      },
    );

    for (final glass in [false, true]) {
      testWidgets('uses primary while starting with a count (glass $glass)', (
        tester,
      ) async {
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.connecting;
        container.shownUpdate = _ready;
        await pumpButton(tester, separateCore: true, glass: glass);

        final button = find.byType(FilledButton);
        final scheme = tester.element(button).colorScheme;
        if (glass) {
          final pane = find.descendant(
            of: button,
            matching: find.byType(LiquidGlass),
          );
          expect(
            tester.widget<LiquidGlass>(pane).style,
            LiquidGlassStyle.tinted(scheme, scheme.primary),
          );
        } else {
          final surface = find.descendant(
            of: button,
            matching: find.byType(PressSurface),
          );
          expect(tester.widget<PressSurface>(surface).fill, scheme.primary);
        }
        expect(
          tester
              .widget<ActivityIndicator>(find.byType(ActivityIndicator))
              .color,
          scheme.onPrimary,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('2'))).style.color,
          scheme.onPrimary,
        );
      });
    }

    final rings = <String, ({CoreStatus core, bool update, bool primary})>{
      'stopped': (core: CoreStatus.disconnected, update: false, primary: false),
      'running': (core: CoreStatus.connected, update: false, primary: false),
      'starting alone': (
        core: CoreStatus.connecting,
        update: false,
        primary: false,
      ),
      'starting with a count': (
        core: CoreStatus.connecting,
        update: true,
        primary: true,
      ),
    };
    for (final glass in [false, true]) {
      for (final MapEntry(key: name, value: pill) in rings.entries) {
        final ring = pill.primary ? 'onSurface' : 'primary';
        testWidgets('rings the $name button in $ring (glass $glass)', (
          tester,
        ) async {
          container.read(coreStatusProvider.notifier).value = pill.core;
          if (pill.update) {
            container.shownUpdate = _ready;
          }
          await pumpButton(tester, separateCore: true, glass: glass);

          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await settle(tester);

          final surface = tester.widget<CardSurface>(
            find.descendant(
              of: find.byType(FilledButton),
              matching: find.byType(CardSurface),
            ),
          );
          final scheme = tester.element(find.byType(FilledButton)).colorScheme;
          expect(surface.side.width, 2);
          expect(
            surface.side.color,
            pill.primary ? scheme.onSurface : scheme.primary,
          );
          await tester.pump(HeldCoreStatus.minimumStart);
        });
      }
    }

    testWidgets('uses the bar icon colors while starting', (tester) async {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
      await pumpButton(tester, separateCore: true);
      final spinner = find.byType(ActivityIndicator);
      final context = tester.element(spinner);
      final scheme = context.colorScheme;
      expect(tester.widget<ActivityIndicator>(spinner).color, scheme.onSurface);
      final surface = find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(PressSurface),
      );
      expect(
        tester.widget<PressSurface>(surface).fill,
        context.raisedSurfaceLevel.colorOf(scheme),
      );
      expect(tester.getSize(spinner), const Size.square(20));
      expect(button(tester), const Size.square(44));
    });

    testWidgets(
      'keeps its width from the first percentage to a finished update',
      (tester) async {
        container.shownUpdate = _received(0, of: 100);
        await pumpButton(tester);
        final left = tester.getTopLeft(find.byType(FilledButton));
        final width = button(tester).width;

        for (final state in <AppUpdateState>[
          _received(5, of: 100),
          _received(10, of: 100),
          _received(100, of: 100),
          _ready,
        ]) {
          container.shownUpdate = state;
          await settle(tester);

          expect(button(tester).width, width, reason: '$state');
          expect(tester.getTopLeft(find.byType(FilledButton)), left);
        }
      },
    );

    testWidgets('spins in a circle until the progress ring has a total', (
      tester,
    ) async {
      container.shownUpdate = _received(5000);
      await pumpButton(tester);

      expect(badge('Downloading update'), findsOneWidget);
      expect(button(tester), const Size.square(44));
      expect(
        tester.getSize(find.byType(ActivityIndicator)),
        const Size.square(20),
      );
      final element = tester.element(find.byType(FilledButton));
      container.shownUpdate = _received(5000, of: 20000);
      await settle(tester);
      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(find.byType(ActivityIndicator), findsNothing);
      expect(find.text('25%'), findsOneWidget);
      expect(button(tester).width, greaterThan(44));
      final row = find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(Row),
      );
      expect(tester.getSize(paintedIcon(row)), const Size.square(20));
    });

    testWidgets('is the running core button too, in place', (tester) async {
      await pumpButton(tester, separateCore: true);
      final element = tester.element(find.byType(FilledButton));
      final running = button(tester);

      expect(badge('Core running'), findsOneWidget);

      container.shownUpdate = _downloading;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(find.byType(FilledButton), findsOneWidget);

      await settle(tester);

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(badge('Downloading update, 29%'), findsOneWidget);
      expect(button(tester).width, greaterThan(running.width));

      container.shownUpdate = const AppUpdateStateIdle();
      await settle(tester);

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(badge('Core running'), findsOneWidget);
      expect(button(tester), running);
    });

    testWidgets('keeps one button when the tailnet badge comes and goes', (
      tester,
    ) async {
      final phase = NotifierProvider<_PhaseHolder, TailnetPhase>(
        _PhaseHolder.new,
      );
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([_profile])),
          mitmModulesToAgreeProvider.overrideWith((ref) => const []),
          tailnetPhaseProvider.overrideWith((ref) => ref.watch(phase)),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.listen(appSettingProvider, (_, _) {});
      scoped.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      scoped.read(phase.notifier).value = TailnetPhase.connecting;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scoped,
          child: const TestApp(
            locale: Locale('en'),
            child: HostScaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: TonalButtonTheme(
                  child: SizedBox(height: 44, child: LiveStatusButton()),
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      final element = tester.element(find.byType(FilledButton));
      expect(find.byType(TailnetBadge), findsOneWidget);
      final rect = tester.getRect(find.byType(FilledButton));
      final disc = tester.getRect(
        find
            .descendant(
              of: find.byType(TailnetBadge),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(disc.bottomRight.dx, closeTo(rect.right, 0.01));
      expect(disc.bottomRight.dy, closeTo(rect.bottom, 0.01));
      expect(disc.left, greaterThan(rect.center.dx));
      expect(disc.top, greaterThan(rect.center.dy));

      scoped.shownUpdate = _downloading;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(TailnetBadge), findsOneWidget);
      await settle(tester);

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(find.byType(TailnetBadge), findsNothing);

      scoped.shownUpdate = const AppUpdateStateIdle();
      await settle(tester);

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(find.byType(TailnetBadge), findsOneWidget);
    });

    testWidgets('turns into the finished button in place', (tester) async {
      container.shownUpdate = _received(99, of: 100);
      await pumpButton(tester);
      final element = tester.element(find.byType(FilledButton));

      container.shownUpdate = _ready;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(find.byType(FilledButton), findsOneWidget);

      await settle(tester);

      expect(tester.element(find.byType(FilledButton)), same(element));
      expect(badge('Update ready, 100%'), findsOneWidget);
    });
  });

  testWidgets('opens the deck from a screen reader tap on the button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await pumpButton(tester);

    tester.semantics.tap(find.semantics.byLabel(RegExp('^Core stopped')));
    await settle(tester);

    expect(front('Restart core'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('opens the deck on the top status and steps', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await openByKey(tester);

    expect(front('Restart core'), findsOneWidget);
    expect(front('Cancel'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);

    expect(front('Cancel'), findsOneWidget);
    expect(front('Restart core'), findsNothing);
    expect(find.text('29%'), findsWidgets);
    expect(find.text('28%'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);

    expect(front('Restart core'), findsOneWidget);
  });

  testWidgets('steps round from either end of the deck', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await openByKey(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);

    expect(front('Cancel'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);

    expect(front('Cancel'), findsOneWidget);
    expect(front('Restart core'), findsNothing);
  });

  testWidgets('a card stepped past drops into the rear from behind it', (
    tester,
  ) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await openByKey(tester);
    final card = find.byKey(const ValueKey<Object>(CoreRunStatus)).last;
    Offset topOf() => tester.getTopLeft(find.text('Stopped').last);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final arriving = topOf();
    await settle(tester);

    expect(card, findsOneWidget);
    expect(arriving.dy, lessThan(topOf().dy));
  });

  testWidgets('a drag down brings the next card forward', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);

    await tester.drag(find.text('Stopped').last, const Offset(0, 120));
    await settle(tester);

    expect(front('Cancel'), findsOneWidget);
  });

  testWidgets('keeps the shown card as the statuses change under it', (
    tester,
  ) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await settle(tester);

    expect(front('Cancel'), findsOneWidget);

    container.shownUpdate = _ready;
    await settle(tester);

    expect(front('Install update'), findsOneWidget);
    expect(find.text('0.9.3'), findsOneWidget);
  });

  testWidgets('cancels a download from its card', (tester) async {
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);

    expect(
      find.text('${29.traffic.show} / ${100.traffic.show}'),
      findsOneWidget,
    );
    await tester.tap(front('Cancel'));
    await settle(tester);

    expect(find.text('Stop downloading the update?'), findsOneWidget);
    expect(front('Stop'), findsOneWidget);

    await tester.tap(front('Cancel'));
    await settle(tester);

    expect(front('Stop downloading the update?'), findsNothing);
    expect(front('Cancel'), findsOneWidget);
    expect(front('Stop'), findsNothing);
  });

  testWidgets('names the modules an update turned off', (tester) async {
    MitmModule module(int id, String name) => MitmModule(
      id: id,
      name: name,
      enabled: false,
      lastUpdateTime: DateTime(2026, 11, 17),
    );
    toAgree = [module(1, 'Ads')];
    await pumpButton(tester);

    expect(badge('Modules turned off'), findsOneWidget);
    await open(tester);

    expect(front('Ads'), findsOneWidget);
    expect(
      find.text(
        'An update to Ads brought scripts or network changes you have not '
        'agreed to',
      ),
      findsOneWidget,
    );
    expect(front('View'), findsOneWidget);

    toAgree = [module(1, 'Ads'), module(2, 'Tracker'), module(3, 'Video')];
    container.invalidate(mitmModulesToAgreeProvider);
    await settle(tester);

    expect(front('+1'), findsOneWidget);
    expect(
      find.text(
        '3 modules got updates with scripts or network changes you have not '
        'agreed to',
      ),
      findsOneWidget,
    );
  });

  group('with modules stored', () {
    setUp(() async {
      // The modules provider holds a query open until its container goes.
      addTearDown(() => container.dispose());
    });

    hostWidgets('the module card asks about each module in turn', (
      tester,
    ) async {
      MitmModule module(int id, String name) => MitmModule(
        id: id,
        name: name,
        enabled: false,
        scripts: 1,
        order: id,
        lastUpdateTime: DateTime(2026, 11, 17),
      );
      await widgetStore.putModules([module(1, 'Ads'), module(2, 'Tracker')]);
      container.dispose();
      container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([_profile])),
          for (final id in [1, 2])
            mitmModuleContentProvider(id).overrideWithBuild(
              (ref, _) async =>
                  moduleDetails('', moduleRead(declaredScripts: const [1])),
            ),
        ],
      );
      globalState.container = container;
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await pumpButton(tester);
      await open(tester);

      await tester.tap(front('View'));
      for (final _ in [1, 2]) {
        await settle(tester);
        expect(
          find.text(currentAppLocalizations.mitmScriptRiskTitle),
          findsOneWidget,
        );
        await tester.tap(front(currentAppLocalizations.cancel));
      }
      await settle(tester);

      final stored = await host.client.mitmModules();
      expect([for (final item in stored) item.accepted], [false, false]);
      expect(container.read(mitmModulesToAgreeProvider), isEmpty);
      expect(
        find.text(currentAppLocalizations.mitmScriptRiskTitle),
        findsNothing,
      );
      expect(badge('Modules turned off'), findsNothing);
    });
  });

  testWidgets('leaves updating resources out', (tester) async {
    container.read(updatingKeysProvider.notifier)
      ..start(_profile.updatingKey)
      ..start(GeoResource.GEOSITE.updatingKey);
    await pumpButton(tester);

    expect(find.byTooltip('Live status'), findsNothing);
  });

  testWidgets('fades in a card that arrives behind the shown one', (
    tester,
  ) async {
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);
    final card = find.byKey(const ValueKey<Object>(CoreRunStatus)).last;
    final raster = find.byType(LiveStatusLeaningRaster);
    double opacityOf() => tester
        .widget<LiveStatusLeaningRaster>(
          find.ancestor(of: card, matching: raster),
        )
        .opacity;

    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final arriving = opacityOf();
    await settle(tester);

    expect(arriving, greaterThan(0));
    expect(arriving, lessThan(opacityOf()));
    expect(front('Cancel'), findsOneWidget);
  });

  testWidgets('a card behind the shown one takes the ground of what it turns '
      'into', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);
    final deck = find.byType(LiveStatusDeck);
    final colorScheme = Theme.of(tester.element(deck)).colorScheme;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.ancestor(of: deck, matching: find.byType(RepaintBoundary)).first,
    );
    Future<int> countOf(Color color) async => (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final pixels = (await image.toByteData())!;
      image.dispose();
      final argb = color.toARGB32();
      final rgba = ((argb << 8) | (argb >> 24)) & 0xFFFFFFFF;
      var count = 0;
      for (var i = 0; i < pixels.lengthInBytes; i += 4) {
        if (pixels.getUint32(i) == rgba) count++;
      }
      return count;
    }))!;
    expect(await countOf(colorScheme.primaryContainer), greaterThan(500));

    container.shownUpdate = _ready;
    await settle(tester);

    expect(await countOf(colorScheme.successContainer), greaterThan(500));
    expect(await countOf(colorScheme.primaryContainer), 0);
  });

  testWidgets('brings the next card up as the shown one goes', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.shownUpdate = _downloading;
    await pumpButton(tester);
    await open(tester);
    final core = find.byKey(const ValueKey<Object>(CoreRunStatus));
    Offset topOf() => tester.getTopLeft(
      find.byKey(const ValueKey<Object>(UpdateStatus)).last,
    );

    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final rising = topOf();

    expect(core, findsWidgets);

    await settle(tester);

    expect(core, findsNothing);
    expect(rising.dy, lessThan(topOf().dy));
    expect(front('Cancel'), findsOneWidget);
  });

  testWidgets('drops a desktop deck under the bar at the right edge', (
    tester,
  ) async {
    container.read(viewSizeProvider.notifier).value = const Size(1200, 900);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await pumpButton(tester, size: const Size(1200, 900));
    final anchor = tester.getRect(find.byType(LiveStatusButton));
    await open(tester);

    final card = tester.getRect(
      find.byKey(const ValueKey<Object>(CoreRunStatus)).last,
    );
    expect(card.right, 1200 - 16 - 24);
    expect(card.top, anchor.bottom + 56);
  });

  testWidgets('closes once nothing is left', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await pumpButton(tester);
    await open(tester);

    expect(find.text('The app lost its connection to the core'), findsOne);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await settle(tester);

    expect(find.text('The app lost its connection to the core'), findsNothing);
  });

  group('a focused button that leaves', () {
    Finder neighbor() => find.text('Neighbor');
    Finder earlier() => find.text('Earlier');

    bool holdsFocus(WidgetTester tester, Finder finder) =>
        Focus.of(tester.element(finder)).hasPrimaryFocus;

    Future<void> pumpBar(WidgetTester tester, {required bool remote}) async {
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            locale: const Locale('en'),
            remoteFocus: remote,
            child: HostScaffold(
              body: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 44, child: LiveStatusButton()),
                      TextButton(
                        onPressed: () {},
                        child: const Text('Neighbor'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 300),
                  TextButton(onPressed: () {}, child: const Text('Earlier')),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      Focus.of(tester.element(earlier())).requestFocus();
      await tester.pump();
    }

    Future<void> clear(WidgetTester tester) async {
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await settle(tester);
      expect(find.byType(LiveStatusDeck), findsNothing);
      expect(find.byTooltip('Live status'), findsNothing);
    }

    for (final remote in [false, true]) {
      final device = remote ? ' on a TV' : '';

      testWidgets(
        'for its closing deck hands focus to the next control$device',
        (tester) async {
          await pumpBar(tester, remote: remote);
          await openByKey(tester);
          expect(find.byType(LiveStatusDeck), findsOneWidget);

          await clear(tester);

          expect(holdsFocus(tester, neighbor()), isTrue);
          expect(holdsFocus(tester, earlier()), isFalse);
        },
      );

      testWidgets(
        'with its last status hands focus to the next control$device',
        (tester) async {
          await pumpBar(tester, remote: remote);
          final inner = find.descendant(
            of: find.byType(LiveStatusButton),
            matching: find.byType(Row),
          );
          final button = Focus.of(tester.element(inner.first));
          button.requestFocus();
          await tester.pump();
          expect(button.hasPrimaryFocus, isTrue);

          container.read(coreStatusProvider.notifier).value =
              CoreStatus.connected;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(find.byTooltip('Live status'), findsOneWidget);
          expect(holdsFocus(tester, neighbor()), isTrue);

          await clear(tester);
          expect(holdsFocus(tester, neighbor()), isTrue);
        },
      );
    }

    testWidgets('takes no focus it did not hold', (tester) async {
      await pumpBar(tester, remote: false);

      await clear(tester);

      expect(holdsFocus(tester, earlier()), isTrue);
    });
  });

  testWidgets('a tap outside the deck closes it', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await pumpButton(tester);
    await open(tester);

    await tester.tapAt(const Offset(20, 880));
    await settle(tester);

    expect(find.text('Restart core'), findsNothing);
  });

  testWidgets('centers the front card where an alert sits', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await pumpButton(tester, size: const Size(600, 900));
    await open(tester);

    expect(
      tester.getCenter(find.byKey(const ValueKey<Object>(CoreRunStatus)).last),
      const Offset(300, 450),
    );
  });

  group('services that did not start', () {
    const portTaken = ServiceFault(
      service: FaultService.mixed,
      address: '127.0.0.1:7890',
      reason: FaultReason.addressInUse,
      message: 'Address already in use (os error 48)',
    );
    const dnsFailed = ServiceFault(
      service: FaultService.dns,
      address: '0.0.0.0:1053',
      reason: FaultReason.other,
      message: 'Start DNS server error: unsupported',
    );

    void report(List<ServiceFault> faults) {
      container.read(serviceFaultsProvider.notifier).value = faults;
    }

    testWidgets('alone count the services on the button', (tester) async {
      report(const [portTaken]);
      await pumpButton(tester);

      expect(badge('Services not started, 1'), findsOneWidget);

      report(const [portTaken, dnsFailed]);
      await settle(tester);

      expect(badge('Services not started, 2'), findsOneWidget);
    });

    testWidgets('come before an update', (tester) async {
      report(const [portTaken]);
      container.shownUpdate = _downloading;
      await pumpButton(tester);

      expect(badge('Services not started, 2'), findsOneWidget);

      await openByKey(tester);
      expect(front('View all'), findsOneWidget);
      expect(front('Cancel'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);
      expect(front('Cancel'), findsOneWidget);
    });

    testWidgets('name the one and say why under the title', (tester) async {
      report(const [portTaken]);
      await pumpButton(tester);
      await open(tester);

      expect(
        front('Mixed port 127.0.0.1:7890\nThe address is already in use.'),
        findsOneWidget,
      );
      expect(find.textContaining(portTaken.message), findsNothing);
    });

    testWidgets('list each with its reason and open in place to all', (
      tester,
    ) async {
      report(const [portTaken, dnsFailed]);
      await pumpButton(tester);
      await open(tester);

      expect(front('Mixed port 127.0.0.1:7890'), findsOneWidget);
      expect(front('DNS server 0.0.0.0:1053'), findsOneWidget);
      expect(find.text('The address is already in use.'), findsOneWidget);
      expect(find.text(dnsFailed.message), findsOneWidget);
      expect(find.text('2 services did not start'), findsOneWidget);

      await tester.tap(front('View all'));
      await settle(tester);

      expect(front('Collapse'), findsOneWidget);
      expect(front(dnsFailed.message), findsOneWidget);
    });
  });

  group('config warnings', () {
    const removed = Warning(
      level: 'warning',
      path: 'proxies[12]',
      message: 'masque is not supported, the proxy was removed',
    );
    const ignored = Warning(
      level: 'info',
      path: 'experimental',
      message: 'ignored',
    );

    void report(List<Warning> warnings) {
      container.read(configWarningsStateProvider.notifier).value = warnings;
    }

    testWidgets(
      'show in both the deck and hotspot count regardless of openLogs',
      (tester) async {
        final settings = container.read(appSettingProvider.notifier);
        settings.value = const AppSettingProps(openLogs: false);
        container.read(coreStatusProvider.notifier).value =
            CoreStatus.connecting;
        report(const [removed]);
        await pumpButton(tester, separateCore: true);

        expect(badge('Starting core, 2'), findsOneWidget);
        await open(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester);
        expect(
          find.byKey(const ValueKey<Object>(WarningsStatus)),
          findsWidgets,
        );
        expect(front('View all'), findsOneWidget);
        expect(find.text(removed.message), findsOneWidget);

        settings.value = settings.value.copyWith(openLogs: true);
        await settle(tester);
        expect(badge('Starting core, 2'), findsOneWidget);
        expect(front('View all'), findsOneWidget);

        settings.value = settings.value.copyWith(openLogs: false);
        await settle(tester);
        expect(badge('Starting core, 2'), findsOneWidget);
        expect(front('View all'), findsOneWidget);
        expect(container.read(configWarningsStateProvider), const [removed]);
      },
    );

    testWidgets('alone show on the button even while logs are off', (
      tester,
    ) async {
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        openLogs: false,
      );
      report(const [removed]);
      await pumpButton(tester);
      expect(badge('Config warnings, 1'), findsOneWidget);
    });

    testWidgets('alone count the warnings on the button', (tester) async {
      report(const [
        removed,
        Warning(
          level: 'warning',
          path: 'rules[3]',
          message: 'rule 3 was dropped',
        ),
      ]);
      await pumpButton(tester);

      expect(badge('Config warnings, 2'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('notes of the info level alone show nothing', (tester) async {
      report(const [ignored]);
      await pumpButton(tester);

      expect(find.byTooltip('Live status'), findsNothing);
    });

    testWidgets('come after an update', (tester) async {
      report(const [removed]);
      container.shownUpdate = _downloading;
      await pumpButton(tester);

      expect(badge('Downloading update, 29%'), findsOneWidget);

      await openByKey(tester);

      expect(front('Cancel'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      expect(front('View all'), findsOneWidget);
    });

    testWidgets('list the first on their card and open it in place to all', (
      tester,
    ) async {
      report([
        removed,
        ignored,
        for (var i = 1; i <= 6; i++)
          Warning(
            level: 'warning',
            path: 'rules[$i]',
            message: 'rule $i was dropped',
          ),
      ]);
      container.shownUpdate = _downloading;
      await pumpButton(tester);
      await openByKey(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);
      final card = find.byKey(const ValueKey<Object>(WarningsStatus)).last;
      final route = ModalRoute.of(tester.element(card));

      expect(find.text(removed.message), findsOneWidget);
      expect(find.text('proxies[12]'), findsOneWidget);
      expect(find.text('rule 2 was dropped'), findsOneWidget);
      expect(find.text('rule 3 was dropped'), findsNothing);
      expect(find.text('7 warnings from loading the config'), findsOneWidget);
      expect(find.text(ignored.message), findsNothing);
      expect(tester.getSize(card).height, 300);

      await tester.tap(front('View all'));
      await settle(tester);

      expect(ModalRoute.of(tester.element(card)), same(route));
      expect(route!.isCurrent, isTrue);
      expect(tester.getSize(card).height, greaterThan(300));
      expect(tester.getSize(card).height, lessThanOrEqualTo(460));
      expect(front('Collapse'), findsOneWidget);
      expect(
        find.text('7 warnings from loading the config').hitTestable(),
        findsNothing,
      );
      expect(find.text('rule 3 was dropped').hitTestable(), findsOneWidget);
      expect(find.text('rules[3]').hitTestable(), findsOneWidget);
      expect(find.text(ignored.message), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      expect(front('Collapse'), findsOneWidget);

      await tester.tap(front('Collapse'));
      await settle(tester);

      expect(tester.getSize(card).height, 300);
      expect(front('View all'), findsOneWidget);
      expect(find.text('rule 3 was dropped'), findsNothing);
    });

    testWidgets('take one row for what they say about many nodes or places', (
      tester,
    ) async {
      Warning about(String kind, String name, String statement) => Warning(
        level: 'warning',
        path: 'at.$name',
        message: '$name: $statement',
        code: 'proxy_option',
        key: statement,
        subject: WarningSubject(kind: kind, name: name),
      );
      report([
        about('node', 'Tokyo', 'ws-path is ignored'),
        about('node', 'Osaka', 'ws-path is ignored'),
        about('node', 'Kyoto', 'ws-path is ignored'),
        about('listener', 'lan', 'not started'),
        about('listener', 'wan', 'not started'),
      ]);
      await pumpButton(tester);

      expect(badge('Config warnings, 2'), findsOneWidget);

      container.shownUpdate = _downloading;
      await settle(tester);
      await openByKey(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      expect(find.text('ws-path is ignored'), findsOneWidget);
      expect(find.text('3 nodes'), findsOneWidget);
      expect(find.text('2 places'), findsOneWidget);
      expect(find.text('2 warnings from loading the config'), findsOneWidget);

      await tester.tap(front('View all'));
      await settle(tester);

      for (final name in ['Tokyo', 'Osaka', 'Kyoto', 'lan', 'wan']) {
        expect(find.text(name).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('take one row for a key reported at several places', (
      tester,
    ) async {
      Warning at(String group) => Warning(
        level: 'warning',
        path: 'proxy-groups.$group.routing-mark',
        message: 'routing-mark is ignored',
        code: 'unsupported_key',
        key: 'routing-mark',
      );
      report([at('a'), at('b')]);
      await pumpButton(tester);

      expect(badge('Config warnings, 1'), findsOneWidget);

      container.shownUpdate = _downloading;
      await settle(tester);
      await openByKey(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      expect(find.text('routing-mark is ignored'), findsOneWidget);
      expect(find.text('2 places'), findsOneWidget);

      await tester.tap(front('View all'));
      await settle(tester);

      expect(front('proxy-groups.a.routing-mark'), findsOneWidget);
      expect(front('proxy-groups.b.routing-mark'), findsOneWidget);
    });

    testWidgets(
      'opened to all lay out only the names in view of a large group',
      (tester) async {
        report([
          for (var i = 1; i <= 500; i++)
            Warning(
              level: 'warning',
              path: 'proxies[$i]',
              message: 'node $i: ws-path is ignored',
              code: 'proxy_option',
              key: 'ws-path',
              subject: WarningSubject(kind: 'node', name: 'node $i'),
            ),
        ]);
        await pumpButton(tester);
        await open(tester);

        await tester.tap(front('View all'));
        await settle(tester);

        expect(front('node 3'), findsOneWidget);
        expect(find.text('node 500', skipOffstage: false), findsNothing);
      },
    );

    testWidgets('opened to all lay out only the rows in view', (tester) async {
      report([
        for (var i = 1; i <= 500; i++)
          Warning(
            level: 'warning',
            path: 'rules[$i]',
            message: 'rule $i was dropped',
          ),
      ]);
      container.shownUpdate = _downloading;
      await pumpButton(tester);
      await openByKey(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      await tester.tap(front('View all'));
      await settle(tester);

      expect(find.text('rule 3 was dropped').hitTestable(), findsOneWidget);
      expect(
        find.text('rule 500 was dropped', skipOffstage: false),
        findsNothing,
      );
    });
  });

  group('a separate core', () {
    testWidgets('alone shrinks the button to a check that opens its card', (
      tester,
    ) async {
      await pumpButton(tester, separateCore: true);

      expect(find.byGlyph(AppGlyphs.check), findsOneWidget);

      await open(tester);

      expect(find.text('The app is connected to the core'), findsOneWidget);
      expect(front('Force restart'), findsOneWidget);
      await close(tester);
    });

    testWidgets('running comes last and is left out of the count', (
      tester,
    ) async {
      container.shownUpdate = _downloading;
      await pumpButton(tester, separateCore: true);

      expect(badge('Downloading update, 29%'), findsOneWidget);

      await openByKey(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);

      expect(front('Force restart'), findsOneWidget);
      await close(tester);
    });

    testWidgets('asks before a force restart', (tester) async {
      await pumpButton(tester, separateCore: true);
      await open(tester);

      await tester.tap(front('Force restart'));
      await settle(tester);

      expect(find.text('Force restart the core?'), findsOneWidget);
      expect(front('Restart'), findsOneWidget);
      expect(find.byType(LiveStatusButton), findsOneWidget);
      expect(
        find.text('Are you sure you want to force restart the core?'),
        findsNothing,
      );
      await close(tester);
    });

    testWidgets('holds starting for the minimum after a fast restart', (
      tester,
    ) async {
      await pumpButton(tester, separateCore: true);
      final status = container.read(coreStatusProvider.notifier);
      const step = Duration(milliseconds: 400);
      final rest = HeldCoreStatus.minimumStart - step;

      status.value = CoreStatus.connecting;
      await tester.pump();
      await tester.pump(step);
      expect(badge('Starting core'), findsOneWidget);

      status.value = CoreStatus.connected;
      await tester.pump();
      await tester.pump(rest - const Duration(milliseconds: 1));
      expect(badge('Starting core'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(step);
      expect(badge('Starting core'), findsNothing);
      expect(find.byGlyph(AppGlyphs.check), findsOneWidget);
    });

    testWidgets('an open deck shows a fast restart for the minimum', (
      tester,
    ) async {
      final status = container.read(coreStatusProvider.notifier);
      await pumpButton(tester, separateCore: true);
      await open(tester);

      status.value = CoreStatus.connecting;
      await tester.pump();
      status.value = CoreStatus.connected;
      await tester.pump();
      await tester.pump(HeldCoreStatus.minimumStart ~/ 2);

      expect(find.text('Starting'), findsOneWidget);

      await tester.pump(HeldCoreStatus.minimumStart);
      await settle(tester);

      expect(find.text('Starting'), findsNothing);
      expect(front('Force restart'), findsOneWidget);
      await close(tester);
    });

    testWidgets('shows a failed start at once', (tester) async {
      await pumpButton(tester, separateCore: true);
      final status = container.read(coreStatusProvider.notifier);

      status.value = CoreStatus.connecting;
      await tester.pump();
      status.value = CoreStatus.disconnected;
      await tester.pump();

      expect(badge('Core stopped'), findsOneWidget);
    });

    testWidgets('the stopped card says why the core stopped', (tester) async {
      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      container.read(coreStopReasonProvider.notifier).value =
          'The core could not be launched';
      await pumpButton(tester, separateCore: true);

      await open(tester);

      expect(front('The core could not be launched'), findsOneWidget);
      expect(
        find.text('The app lost its connection to the core'),
        findsNothing,
      );
    });
  });
}

final class _ListStatus extends LiveStatus {
  const _ListStatus(this.rows);

  final int rows;

  @override
  bool get expands => true;

  @override
  LiveStatusPill pillOf(BuildContext context) =>
      (fill: null, content: null, label: 'Rows', glyph: const SizedBox());

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) => (
    hero: scope.listScroll == null
        ? const SizedBox()
        : SingleChildScrollView(
            controller: scope.listScroll,
            child: Column(
              children: [
                for (var i = 0; i < rows; i++)
                  SizedBox(height: 40, child: Text('row $i')),
              ],
            ),
          ),
    title: 'Rows',
    body: '$rows rows',
    action: (
      label: scope.listOpen ? 'Less' : 'All',
      onPressed: scope.toggleList,
      background: scope.neutral,
      foreground: const Color(0xff000000),
    ),
    ask: null,
  );
}

class _PhaseHolder extends Notifier<TailnetPhase> {
  @override
  TailnetPhase build() => TailnetPhase.off;

  set value(TailnetPhase phase) => state = phase;
}

import 'dart:typed_data';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/activity_bar.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_deck.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_route.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/host.dart';
import '../../helpers/shown_update.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

const _off = {'state': 'off'};
const _on = {'state': 'on'};
const _idle = {'running': false, 'ready': false, 'proxy': _off, 'tun': _off};
const _refused = {
  'state': 'failed',
  'why': {'code': 'not_authorized', 'message': ''},
};

const _page = ValueKey('page');

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The dashboard with the TUN switched on and [run], an update of unknown
  /// size downloading before two warnings where it is [passing].
  Future<void> pumpDashboard(
    WidgetTester tester,
    Map<String, Object?> run, {
    Size size = const Size(1200, 800),
    ThemeMode mode = ThemeMode.light,
    bool passing = false,
    bool glass = false,
  }) async {
    final container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        coreHostingProvider.overrideWithValue(const ChildProcessHosting()),
        separateCoreProvider.overrideWithValue(true),
        profilesProvider.overrideWith(TestProfiles.new),
        if (passing) ...[
          liveConfigWarningGroupsProvider.overrideWithValue(const [
            [Warning(level: 'warning', path: 'dns', message: 'x')],
          ]),
          unloadedRuleSetsProvider.overrideWithBuild((_, _) => const ['ads']),
        ],
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
      ..listen(groupsProvider, (_, _) {})
      ..listen(networkSettingProvider, (_, _) {})
      ..listen(patchClashConfigProvider, (_, _) {});
    container
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: false));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.tun(enable: true));
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(runTimeProvider.notifier).value = run['running'] == false
        ? null
        : 1000;
    if (passing) {
      container.listen(appUpdatesProvider, (_, _) {});
      container.shownUpdate = const AppUpdateStateDownloading(
        tag: 'v9.9.9',
        received: 45,
        total: null,
      );
    }
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      RepaintBoundary(
        key: _page,
        child: UncontrolledProviderScope(
          container: container,
          child: TestApp(
            locale: const Locale('en'),
            theme: ThemeData(brightness: Brightness.light),
            darkTheme: ThemeData(brightness: Brightness.dark),
            themeMode: mode,
            liquidGlass: glass ? LiquidGlassQuality.standard : null,
            child: const DashboardView(platform: SupportPlatform.MacOS),
          ),
        ),
      ),
    );
    widgetStore.run.show({
      'core': 'connected',
      'session': 1,
      'running': true,
      'ready': true,
      'started_at': 0,
      'applied': {'state': 'profile', 'id': 1, 'summary': null},
      'tun': _on,
      'proxy': _off,
      ...run,
    });
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder part(String tooltip) => find.descendant(
    of: find.byType(ActivityBar),
    matching: find.byTooltip(tooltip),
  );

  Finder sourceOf(Finder button) =>
      find.ancestor(of: button, matching: find.byType(LiveStatusSource)).last;

  Color lookOf(WidgetTester tester, Finder button) =>
      tester.widget<LiveStatusSource>(sourceOf(button)).look.fill;

  /// What each of [points] is painted in.
  Future<List<Color>> drawnAt(WidgetTester tester, List<Offset> points) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_page),
    );
    final colors = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final ByteData bytes = (await image.toByteData())!;
      final width = image.width;
      image.dispose();
      return [
        for (final point in points)
          () {
            final start = (point.dy.floor() * width + point.dx.floor()) * 4;
            return Color.fromARGB(
              255,
              bytes.getUint8(start),
              bytes.getUint8(start + 1),
              bytes.getUint8(start + 2),
            );
          }(),
      ];
    });
    return colors!;
  }

  /// Inside the left end of what [button] stands on, clear of its glyph.
  Offset edgeOf(WidgetTester tester, Finder button) =>
      tester.getRect(sourceOf(button)).centerLeft + const Offset(4, 0);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    hostWidgets('a gray status stands back from the edit button in '
        '${mode.name}', (tester) async {
      await pumpDashboard(tester, _idle, mode: mode, passing: true);
      final context = tester.element(find.byType(ActivityBar));
      final scheme = context.colorScheme;
      final buttons = [
        part('TUN, Not in effect'),
        part('Downloading update'),
        find.text('+2'),
      ];
      final edit = tester.getRect(find.byTooltip('Edit')).centerLeft;

      final drawn = await drawnAt(tester, [
        for (final button in buttons) edgeOf(tester, button),
        edit + const Offset(4, 0),
      ]);
      expect(drawn, [
        for (final _ in buttons) scheme.chromeSurface,
        SurfaceLevel.card.colorOf(scheme),
      ]);
      expect(drawn.last, isNot(drawn.first));
      for (final button in buttons) {
        expect(lookOf(tester, button), scheme.chromeSurface);
      }
      await close(tester);
    });
  }

  hostWidgets('a status in a color of its own keeps it', (tester) async {
    for (final (run, tooltip, fillOf) in [
      (
        <String, Object?>{},
        'TUN, In effect',
        (ColorScheme scheme) => scheme.successFill,
      ),
      (
        {'tun': _refused},
        'TUN not started',
        (ColorScheme scheme) => scheme.warningFill,
      ),
      (
        {'core': 'disconnected', ..._idle},
        'Core, Stopped',
        (ColorScheme scheme) => scheme.errorFill,
      ),
    ]) {
      await pumpDashboard(tester, run);
      final fill = fillOf(tester.element(find.byType(ActivityBar)).colorScheme);
      final button = part(tooltip);
      expect(await drawnAt(tester, [edgeOf(tester, button)]), [fill]);
      expect(lookOf(tester, button), fill);
      await close(tester);
    }
  });

  Finder faceSource() => find.descendant(
    of: find.byType(LiveStatusButtonFace),
    matching: find.byType(LiveStatusSource),
  );

  Color cardLevel(WidgetTester tester) => SurfaceLevel.card.colorOf(
    tester.element(find.byType(ActivityBar)).colorScheme,
  );

  hostWidgets('the one button of a narrow window stays as the edit button is', (
    tester,
  ) async {
    await pumpDashboard(tester, {
      'core': 'connecting',
      ..._idle,
    }, size: const Size(420, 800));
    final fill = cardLevel(tester);
    final source = faceSource();
    expect(tester.widget<LiveStatusSource>(source).look.fill, fill);
    final at = tester.getRect(source).centerLeft + const Offset(4, 0);
    expect(await drawnAt(tester, [at]), [fill]);
    await close(tester);
  });

  hostWidgets('on glass a deck leaves a gray status as it leaves any button', (
    tester,
  ) async {
    await pumpDashboard(tester, _idle, passing: true, glass: true);
    final fill = cardLevel(tester);
    expect(tester.widget<LiveStatusSource>(faceSource()).look.fill, fill);
    expect(lookOf(tester, part('TUN, Not in effect')), fill);
    await close(tester);
  });

  for (final (name, buttonOf) in [
    ('a part', () => part('TUN, Not in effect')),
    ('what passes', () => part('Downloading update')),
    ('the rest', () => find.text('+2')),
  ]) {
    hostWidgets('the deck leaves $name, and comes back to it, in the color it '
        'stands on', (tester) async {
      await pumpDashboard(tester, _idle, passing: true);
      final button = buttonOf();
      final at = edgeOf(tester, button);
      final ground = (await drawnAt(tester, [at])).single;

      await tester.tap(button);
      await tester.pump();
      final route = tester
          .widget<LiveStatusDeck>(find.byType(LiveStatusDeck))
          .route;
      expect(route.run.flies, isTrue);
      expect(route.run.rise, lessThan(0.05));
      expect(await drawnAt(tester, [at]), [ground]);

      await settle(tester);
      await tester.tapAt(const Offset(12, 760));
      var nearest = 1.0;
      Color? last;
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.byType(LiveStatusDeck).evaluate().isEmpty) break;
        final rise = route.run.rise.abs();
        if (rise < 0.04) {
          nearest = rise;
          last = (await drawnAt(tester, [at])).single;
        }
      }
      expect(nearest, lessThan(0.04));
      expect(last, ground);
      await settle(tester);
      expect(await drawnAt(tester, [at]), [ground]);
      await close(tester);
    });
  }
}

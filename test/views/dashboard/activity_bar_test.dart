import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/on_demand.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/activity_bar.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_deck.dart';
import 'package:fl_clash/views/dashboard/widgets/status_badge.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/host.dart';
import '../../helpers/shown_update.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

const _refused = {
  'state': 'failed',
  'why': {'code': 'not_authorized', 'message': ''},
};

const _denied = {
  'state': 'failed',
  'why': {'code': null, 'message': 'Not permitted'},
};

enum _Fill {
  none,
  success,
  warning,
  error;

  Color? of(ColorScheme scheme) => switch (this) {
    none => null,
    success => scheme.successFill,
    warning => scheme.warningFill,
    error => scheme.errorFill,
  };
}

void main() {
  late ProviderContainer container;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void showRun([JsonMap changes = const {}]) => widgetStore.run.show({
    'core': 'connected',
    'session': 1,
    'running': true,
    'ready': true,
    'started_at': 0,
    'applied': {'state': 'profile', 'id': 1, 'summary': null},
    'tun': {'state': 'on'},
    'proxy': {'state': 'on'},
    ...changes,
  });

  /// On a navigator of its own under the app's Escape, as a desktop has it.
  Future<void> pumpDashboard(
    WidgetTester tester, {
    double width = 1200,
    SupportPlatform platform = SupportPlatform.MacOS,
    Locale locale = const Locale('en'),
    bool still = false,
    int passing = 0,
  }) async {
    container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        coreHostingProvider.overrideWithValue(const ChildProcessHosting()),
        separateCoreProvider.overrideWithValue(true),
        profilesProvider.overrideWith(
          () => TestProfiles([
            const Profile(id: 1, autoUpdateDuration: Duration.zero),
          ]),
        ),
        if (passing > 1)
          liveConfigWarningGroupsProvider.overrideWithValue(const [
            [Warning(level: 'warning', path: 'dns', message: 'x')],
          ]),
        if (passing > 2)
          unloadedRuleSetsProvider.overrideWithBuild((_, _) => const ['ads']),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(groupsProvider, (_, _) {});
    container.listen(networkSettingProvider, (_, _) {});
    container.listen(patchClashConfigProvider, (_, _) {});
    container
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: true));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.tun(enable: true));
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(runTimeProvider.notifier).value = 1000;
    if (passing > 0) {
      container.listen(appUpdatesProvider, (_, _) {});
      container.shownUpdate = const AppUpdateStateDownloading(
        tag: 'v9.9.9',
        received: 45,
        total: 100,
      );
    }
    final size = Size(width, 800);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          homeBuilder: (child) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: HotKeyManager(
                child: Navigator(
                  onGenerateRoute: (_) =>
                      PageRouteBuilder<void>(pageBuilder: (_, _, _) => child),
                ),
              ),
            ),
          ),
          child: DashboardView(platform: platform),
        ),
      ),
    );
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

  void switchTakeovers({required bool proxy, required bool tun}) {
    container
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: proxy));
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.tun(enable: tun));
  }

  double barWidth(WidgetTester tester) =>
      tester.getSize(find.byType(ActivityBar)).width;

  Color? fillUnder(WidgetTester tester, String tooltip) => tester
      .widget<StatusGround>(
        find.ancestor(of: part(tooltip), matching: find.byType(StatusGround)),
      )
      .fill;

  bool switchedOn(DashboardSwitchKind kind) => switch (kind) {
    DashboardSwitchKind.tun =>
      container.read(patchClashConfigProvider).tun.enable,
    _ => container.read(networkSettingProvider).systemProxy,
  };

  for (final (kind, topic, failure, broken, working, retry, method) in [
    (
      DashboardSwitchKind.tun,
      'tun',
      _refused,
      'TUN not started',
      'TUN, In effect',
      'Authorize again',
      'run.retry_tun',
    ),
    (
      DashboardSwitchKind.systemProxy,
      'proxy',
      _denied,
      'System proxy failed',
      'System proxy, In effect',
      'Retry',
      'run.retry_proxy',
    ),
  ]) {
    hostWidgets('a failed $topic tells of itself with its switch on until a '
        'retry works', (tester) async {
      await pumpDashboard(tester);
      showRun({topic: failure});
      await settle(tester);

      expect(part(broken), findsOneWidget);
      expect(switchedOn(kind), isTrue);

      await tester.tap(part(broken));
      await settle(tester);
      await tester.tap(find.text(retry));
      await settle(tester);
      expect(widgetStore.calls.map((call) => call.$1), contains(method));

      showRun();
      await settle(tester);
      expect(find.byType(LiveStatusDeck), findsOneWidget);
      expect(find.text('In effect'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(part(working), findsOneWidget);
      expect(switchedOn(kind), isTrue);
      await close(tester);
    });
  }

  hostWidgets('a part opens its own card, flips no switch, and Escape closes '
      'it', (tester) async {
    await pumpDashboard(tester);
    showRun({'tun': _refused});
    await settle(tester);

    await tester.tap(part('System proxy, In effect'));
    await settle(tester);

    expect(find.text('Turn off'), findsOneWidget);
    expect(find.text('Authorize again'), findsNothing);
    expect(switchedOn(DashboardSwitchKind.systemProxy), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(LiveStatusDeck), findsNothing);
    await close(tester);
  });

  hostWidgets('a Core on the empty config shows before what waits for it', (
    tester,
  ) async {
    await pumpDashboard(tester);
    showRun({
      'applied': {'state': 'fallback'},
      'tun': {'state': 'pending'},
    });
    await settle(tester);

    expect(part('Core, Config error'), findsOneWidget);
    expect(part('TUN, Not in effect'), findsOneWidget);
    await close(tester);
  });

  hostWidgets('a phone tells of the empty config on its one button', (
    tester,
  ) async {
    await pumpDashboard(tester, width: 420, platform: SupportPlatform.Android);
    showRun({
      'applied': {'state': 'fallback'},
    });
    await settle(tester);

    await tester.tap(find.byType(LiveStatusButton));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(LiveStatusDeck),
        matching: find.text('Config error'),
      ),
      findsOneWidget,
    );
    await close(tester);
  });

  const off = {'state': 'off'};
  const pending = {'state': 'pending'};
  const waiting = ['System proxy, Not in effect', 'TUN, Not in effect'];
  for (final (name, (proxy, tun), run, tooltips, icons, (takeover, core)) in [
    (
      'both in effect',
      (true, true),
      <String, Object?>{},
      ['System proxy, In effect', 'TUN, In effect', 'Core, Running'],
      [AppGlyphs.shuffle, AppGlyphs.tun, AppGlyphs.check],
      (_Fill.success, _Fill.success),
    ),
    (
      'the system proxy alone',
      (true, false),
      {'tun': off},
      ['System proxy, In effect', 'Core, Running'],
      [AppGlyphs.shuffle, AppGlyphs.check],
      (_Fill.success, _Fill.success),
    ),
    (
      'a TUN alone that failed',
      (false, true),
      {'proxy': off, 'tun': _refused},
      ['TUN not started', 'Core, Running'],
      [AppGlyphs.tunFailed, AppGlyphs.check],
      (_Fill.warning, _Fill.success),
    ),
    (
      'neither',
      (false, false),
      {'proxy': off, 'tun': off},
      ['Core, Running'],
      [AppGlyphs.check],
      (null, _Fill.success),
    ),
    (
      'a TUN being turned on',
      (true, true),
      {'tun': pending},
      ['System proxy, In effect', 'TUN, Turning on', 'Core, Running'],
      [AppGlyphs.shuffle, null, AppGlyphs.check],
      (_Fill.none, _Fill.success),
    ),
    (
      'a TUN not in effect',
      (true, true),
      {'tun': off},
      ['System proxy, In effect', 'TUN, Disabled', 'Core, Running'],
      [AppGlyphs.shuffle, AppGlyphs.tun, AppGlyphs.check],
      (_Fill.none, _Fill.success),
    ),
    (
      'a failed TUN',
      (true, true),
      {'tun': _refused},
      ['System proxy, In effect', 'TUN not started', 'Core, Running'],
      [AppGlyphs.shuffle, AppGlyphs.tunFailed, AppGlyphs.check],
      (_Fill.warning, _Fill.success),
    ),
    (
      'a failed system proxy beside a TUN being turned on',
      (true, true),
      {'proxy': _denied, 'tun': pending},
      ['System proxy failed', 'TUN, Turning on', 'Core, Running'],
      [AppGlyphs.warning, null, AppGlyphs.check],
      (_Fill.warning, _Fill.success),
    ),
    (
      'a pause',
      (true, true),
      {'suspended': true, 'proxy': off, 'tun': off},
      [...waiting, 'Core, Paused'],
      [AppGlyphs.shuffle, AppGlyphs.tun, AppGlyphs.onDemandPaused],
      (_Fill.none, _Fill.none),
    ),
    (
      'the empty config',
      (true, true),
      {
        'applied': {'state': 'fallback'},
        'proxy': pending,
        'tun': pending,
      },
      [...waiting, 'Core, Config error'],
      [AppGlyphs.shuffle, AppGlyphs.tun, AppGlyphs.warning],
      (_Fill.none, _Fill.warning),
    ),
    (
      'a stopped Core',
      (true, true),
      {'core': 'disconnected', 'running': false, 'ready': false},
      [...waiting, 'Core, Stopped'],
      [AppGlyphs.shuffle, AppGlyphs.tun, AppGlyphs.error],
      (_Fill.none, _Fill.error),
    ),
    (
      'a Core not started',
      (true, true),
      {'running': false, 'ready': false, 'proxy': off, 'tun': off},
      waiting,
      [AppGlyphs.shuffle, AppGlyphs.tun],
      (_Fill.none, _Fill.none),
    ),
    (
      'a starting Core',
      (true, true),
      {
        'core': 'connecting',
        'running': false,
        'ready': false,
        'proxy': off,
        'tun': off,
      },
      [...waiting, 'Core, Starting'],
      [AppGlyphs.shuffle, AppGlyphs.tun, null],
      (_Fill.none, _Fill.none),
    ),
  ]) {
    hostWidgets('$name shows by icon and fill, named in the tooltips', (
      tester,
    ) async {
      await pumpDashboard(tester);
      switchTakeovers(proxy: proxy, tun: tun);
      showRun(run);
      if (run['running'] == false) {
        container.read(runTimeProvider.notifier).value = null;
      }
      await settle(tester);

      final bar = find.byType(ActivityBar);
      final shown = tester.widgetList<Tooltip>(
        find.descendant(of: bar, matching: find.byType(Tooltip)),
      );
      expect(shown.map((it) => it.message), tooltips);
      for (final tooltip in tooltips) {
        expect(tester.getSemantics(part(tooltip)).label, tooltip);
      }
      for (final (index, icon) in icons.indexed) {
        final within = part(tooltips[index]);
        final glyph = find.descendant(
          of: within,
          matching: find.byType(GlyphIcon),
        );
        if (icon == null) {
          expect(glyph, findsNothing);
          expect(
            find.descendant(
              of: within,
              matching: find.byType(ActivityIndicator),
            ),
            findsOneWidget,
          );
        } else {
          expect(tester.widget<GlyphIcon>(glyph).glyph, same(icon));
        }
      }
      expect(
        find.descendant(of: bar, matching: find.byType(Text)),
        findsNothing,
      );
      final scheme = tester.element(bar).colorScheme;
      if (takeover != null) {
        expect(fillUnder(tester, tooltips.first), takeover.of(scheme));
      }
      expect(fillUnder(tester, tooltips.last), core.of(scheme));
      expect(
        tester.getSize(bar),
        Size(switch (tooltips) {
          _ when tooltips == waiting => 88,
          [_] => 52,
          [_, _] => 52 + 52,
          _ => 88 + 52,
        }, 44),
      );
      await close(tester);
    });
  }

  hostWidgets('a part switched off leaves once it has stopped, and the Core '
      'stays in its place', (tester) async {
    await pumpDashboard(tester);
    showRun();
    await settle(tester);
    final core = tester.getRect(part('Core, Running'));

    switchTakeovers(proxy: true, tun: false);
    await settle(tester);
    expect(part('TUN, In effect'), findsOneWidget);

    showRun({'tun': off});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(barWidth(tester), inExclusiveRange(104, 140));
    expect(tester.getRect(part('Core, Running')), core);

    switchTakeovers(proxy: false, tun: false);
    showRun({'proxy': off, 'tun': off});
    await settle(tester);
    expect(barWidth(tester), 52);
    expect(tester.getRect(part('Core, Running')), core);
    await close(tester);
  });

  void stop() {
    showRun({'running': false, 'ready': false, 'proxy': off, 'tun': off});
    container.read(runTimeProvider.notifier).value = null;
  }

  hostWidgets('the Core gives up its place as it stops, and takes it as it '
      'starts', (tester) async {
    await pumpDashboard(tester);
    showRun();
    await settle(tester);
    final edit = tester.getRect(find.byTooltip('Edit'));

    stop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(barWidth(tester), inExclusiveRange(88, 140));
    await settle(tester);
    expect(part('Core, Running'), findsNothing);
    final takeovers = find.ancestor(
      of: part(waiting.last),
      matching: find.byType(StatusGround),
    );
    expect(tester.getRect(takeovers).right, edit.left - 8);

    showRun();
    container.read(runTimeProvider.notifier).value = 1000;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(barWidth(tester), inExclusiveRange(88, 140));
    await settle(tester);
    expect(part('Core, Running'), findsOneWidget);
    await close(tester);
  });

  hostWidgets('an open card of the Core leaves as it stops, and focus goes on '
      'to Edit', (tester) async {
    await pumpDashboard(tester);
    showRun();
    await settle(tester);
    FocusNode focusOf(Finder button) => Focus.of(
      tester.element(
        find.descendant(of: button, matching: find.byType(GlyphIcon)),
      ),
    );
    focusOf(part('Core, Running')).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(LiveStatusDeck), findsOneWidget);

    stop();
    await settle(tester);
    expect(find.byType(LiveStatusDeck), findsNothing);
    expect(focusOf(find.byTooltip('Edit')).hasPrimaryFocus, isTrue);
    await close(tester);
  });

  hostWidgets('with reduced motion a part leaves at once', (tester) async {
    await pumpDashboard(tester, still: true);
    showRun();
    await settle(tester);

    switchTakeovers(proxy: false, tun: false);
    showRun({'proxy': off, 'tun': off});
    await tester.pump();
    await tester.pump();
    expect(barWidth(tester), 52);
    await close(tester);
  });

  for (final passing in [1, 2, 3]) {
    hostWidgets('$passing passing statuses show one and count the rest at any '
        'width', (tester) async {
      final widths = <double>[];
      for (final width in [1200.0, 700.0]) {
        await pumpDashboard(tester, width: width, passing: passing);
        showRun();
        await settle(tester);

        expect(
          find.descendant(
            of: find.byType(ActivityBar),
            matching: find.byType(LiveStatusButtonFace),
          ),
          findsOneWidget,
        );
        expect(part('Downloading update'), findsOneWidget);
        final more = find.text('+${passing - 1}');
        expect(more, passing > 1 ? findsOneWidget : findsNothing);
        widths.add(barWidth(tester));
        if (passing > 1) {
          await tester.tap(more);
          await settle(tester);
          expect(
            find.descendant(
              of: find.byType(LiveStatusDeck),
              matching: find.text('Downloading update'),
            ),
            findsOneWidget,
          );
        }
        await close(tester);
      }
      expect(widths.first, widths.last);
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    hostWidgets('the narrowest desktop window holds the fullest bar in '
        '$locale', (tester) async {
      await pumpDashboard(
        tester,
        width: maxMobileWidth + 1,
        locale: locale,
        passing: 3,
      );
      showRun({'tun': _refused, 'proxy': _denied});
      await settle(tester);

      expect(tester.takeException(), isNull);
      final title = find.text(
        tester.element(find.byType(ActivityBar)).appLocalizations.dashboard,
      );
      expect(
        tester.getRect(find.byType(ActivityBar)).left,
        greaterThanOrEqualTo(tester.getRect(title.first).right),
      );
      await close(tester);
    });
  }

  hostWidgets('a tablet keeps the one button', (tester) async {
    await pumpDashboard(tester, platform: SupportPlatform.Android);
    showRun();
    await settle(tester);

    expect(find.byType(LiveStatusButton), findsOneWidget);
    expect(find.byTooltip('TUN, In effect'), findsNothing);
    await close(tester);
  });

  hostWidgets('a paused Core opens On demand, and back is the dashboard', (
    tester,
  ) async {
    await pumpDashboard(tester);
    showRun({
      'suspended': true,
      'network': {'kind': 'wifi', 'ssid': 'Home'},
    });
    await settle(tester);

    await tester.tap(part('Core, Paused'));
    await settle(tester);
    expect(find.text('Home'), findsOneWidget);

    await tester.tap(find.text('On demand').last);
    await settle(tester);
    expect(find.byType(OnDemandView), findsOneWidget);

    Navigator.of(tester.element(find.byType(OnDemandView))).pop();
    await settle(tester);
    expect(find.byType(OnDemandView), findsNothing);
    expect(part('Core, Paused'), findsOneWidget);
    await close(tester);
  });
}

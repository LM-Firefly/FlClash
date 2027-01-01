import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/edit.dart';
import 'package:fl_clash/views/dashboard/grid.dart';
import 'package:fl_clash/views/dashboard/slot_sheet.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/mitm_fakes.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

const _wide = Size(1220, 900);

const _switches = [
  DashboardWidget.tailscale,
  DashboardWidget.httpsDecryption,
  DashboardWidget.httpCapture,
  DashboardWidget.trafficStatistics,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;
  late ProviderContainer container;
  late int trustChecks;

  ProviderContainer containerWith({
    TailnetPhase phase = TailnetPhase.off,
    MitmTrust trust = MitmTrust.ready,
    CoreStatus core = CoreStatus.connected,
    MitmCertificate? certificate,
  }) {
    trustChecks = 0;
    mocks = coreMocks();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        coreStatusProvider.overrideWithBuild((_, _) => core),
        tailnetPhaseProvider.overrideWithValue(phase),
        mitmCaProvider.overrideWithBuild((_, _) async => certificate),
        mitmTrustStateProvider.overrideWithBuild((_, _) async {
          trustChecks++;
          return MitmTrustCheck.byHost(trust);
        }),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    return container;
  }

  Mitm mitm() => container.read(patchClashConfigProvider).mitm;

  void configure(Mitm Function(Mitm mitm) change) => container
      .read(patchClashConfigProvider.notifier)
      .update((state) => state.copyWith(mitm: change(state.mitm)));

  Future<void> pump(WidgetTester tester, Size size, Widget child) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: child),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpCard(WidgetTester tester, DashboardSwitchKind kind) async {
    await pump(
      tester,
      const Size(400, 800),
      HostScaffold(body: ListView(children: [DashboardSwitchCard(kind)])),
    );
    await tester.pumpAndSettle();
  }

  // The dashboard's feeds never settle.
  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, warnIfMissed: false);
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  void expectState(WidgetTester tester, String status, {required bool on}) {
    expect(find.text(status), findsOneWidget);
    expect(
      tester.widget<DashboardSwitch>(find.byType(DashboardSwitch)).value,
      on,
    );
    final glyph = tester.widget<GlyphIcon>(
      find.descendant(
        of: find.byType(ShapeBadge),
        matching: find.byType(GlyphIcon),
      ),
    );
    expect(glyph.fill ?? 0, on ? 1 : 0);
  }

  group('a card says what its switch still waits for:', () {
    for (final phase in TailnetPhase.values) {
      testWidgets('Tailscale ${phase.name}', (tester) async {
        containerWith(phase: phase);
        await pumpCard(tester, DashboardSwitchKind.tailscale);
        final off = phase == TailnetPhase.off;
        expectState(
          tester,
          off ? currentAppLocalizations.disabled : phase.label,
          on: !off,
        );
      });
    }

    for (final (name, enabled, trust, status) in [
      ('off', false, MitmTrust.untrusted, 'Disabled'),
      ('untrusted', true, MitmTrust.untrusted, 'Certificate not trusted'),
      ('on', true, MitmTrust.ready, 'Enabled'),
    ]) {
      testWidgets('HTTPS decryption $name', (tester) async {
        containerWith(trust: trust);
        configure((mitm) => mitm.copyWith(enable: enabled));
        await pumpCard(tester, DashboardSwitchKind.httpsDecryption);
        expectState(tester, status, on: enabled);
      });
    }

    for (final (name, captures, trust, hosts, core, status) in [
      (
        'off',
        false,
        MitmTrust.ready,
        ['a.test'],
        CoreStatus.connected,
        'Disabled',
      ),
      (
        'with neither certificate nor host',
        true,
        MitmTrust.untrusted,
        <String>[],
        CoreStatus.connected,
        'Certificate not trusted',
      ),
      (
        'without a host',
        true,
        MitmTrust.ready,
        <String>[],
        CoreStatus.connected,
        'No host yet',
      ),
      (
        'with the Core stopped',
        true,
        MitmTrust.ready,
        ['a.test'],
        CoreStatus.disconnected,
        'Not ready',
      ),
      (
        'on',
        true,
        MitmTrust.ready,
        ['a.test'],
        CoreStatus.connected,
        'Capturing',
      ),
    ]) {
      testWidgets('HTTP capture $name', (tester) async {
        containerWith(trust: trust, core: core);
        configure(
          (mitm) =>
              mitm.copyWith(enable: true, capture: captures, hostname: hosts),
        );
        await pumpCard(tester, DashboardSwitchKind.httpCapture);
        expectState(tester, status, on: captures);
      });
    }
  });

  testWidgets('traffic statistics flips at once', (tester) async {
    containerWith();
    await pumpCard(tester, DashboardSwitchKind.trafficStatistics);
    expectState(tester, 'Enabled', on: true);

    await tester.tap(find.text('Traffic usage'));
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).trafficStatistics, isFalse);
    expectState(tester, 'Disabled', on: false);
  });

  testWidgets('no certificate is checked before the Core is connected', (
    tester,
  ) async {
    containerWith(trust: MitmTrust.untrusted, core: CoreStatus.connecting);
    configure((mitm) => mitm.copyWith(enable: true));
    await pumpCard(tester, DashboardSwitchKind.httpsDecryption);

    expectState(tester, 'Enabled', on: true);
    expect(trustChecks, 0);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await tester.pumpAndSettle();
    expectState(tester, 'Certificate not trusted', on: true);
  });

  caWidgets('HTTPS decryption stays off when the user cancels or no '
      'certificate comes, and turns on with one', (tester) async {
    containerWith();
    caMaker.make = () => throw const CoreMethodException(
      code: 'core_error',
      message: 'no certificate',
    );
    await pumpCard(tester, DashboardSwitchKind.httpsDecryption);

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(mitm().enable, isFalse);
    expect(caMaker.asked, 0);

    Future<void> confirm() async {
      await tester.tap(find.byType(DashboardSwitch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
    }

    await confirm();
    expect(caMaker.asked, 1);
    expect(mitm().enable, isFalse);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    caMaker.make = () => testMitmCertificate;
    await confirm();
    expect(mitm().enable, isTrue);
  });

  testWidgets('turning capture off asks about the records the Core holds', (
    tester,
  ) async {
    containerWith();
    configure(
      (mitm) =>
          mitm.copyWith(enable: true, capture: true, hostname: ['a.test']),
    );
    var held = 3;
    when(() => mocks.api.mitmQuery(limit: any(named: 'limit'))).thenAnswer(
      (_) async => MitmQueryPage(capturing: true, version: 1, held: held),
    );
    await pumpCard(tester, DashboardSwitchKind.httpCapture);

    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();
    expect(
      find.text(currentAppLocalizations.captureTurnOffTip(3)),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(mitm().capture, isTrue);

    held = 0;
    await tester.tap(find.byType(DashboardSwitch));
    await tester.pumpAndSettle();
    expect(mitm().capture, isFalse);
  });

  test('Tailscale shows only where the app has it, and a switch pairs only '
      'with a switch', () {
    expect(DashboardWidget.tailscale.platforms, {
      SupportPlatform.Android,
      ...desktopPlatforms,
    });
    expect(
      dashboardFlowRows(const [
        DashboardWidget.tailscale,
        DashboardWidget.profiles,
        DashboardWidget.httpCapture,
        DashboardWidget.intranetIp,
        DashboardWidget.trafficStatistics,
      ]),
      const [
        [DashboardWidget.tailscale, DashboardWidget.httpCapture],
        [DashboardWidget.profiles, DashboardWidget.intranetIp],
        [DashboardWidget.trafficStatistics],
      ],
    );
  });

  test('the switch cells of the wide grid are always two different switches, '
      'the default ones where a name is unknown or repeated', () {
    List<DashboardSwitchKind> read(Object? names) => AppSettingProps.fromJson({
      'dashboardSwitches': names,
    }).dashboardSwitches;

    expect(read(null), defaultDashboardSwitches);
    expect(read(['tun', 'tun']), const [
      DashboardSwitchKind.tun,
      DashboardSwitchKind.systemProxy,
    ]);
    expect(read(['vpn']), defaultDashboardSwitches);
    expect(read(['nonsense', 'httpCapture']), const [
      DashboardSwitchKind.httpCapture,
      DashboardSwitchKind.systemProxy,
    ]);
    expect(read(['tailscale', 'trafficStatistics', 'tun']), const [
      DashboardSwitchKind.tailscale,
      DashboardSwitchKind.trafficStatistics,
    ]);
  });

  testWidgets('two columns seat two switches in a control row, and one alone '
      'keeps half of it', (tester) async {
    containerWith();
    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            dashboardWidgets: const [
              DashboardWidget.currentOutbound,
              DashboardWidget.networkTakeover,
              ..._switches,
            ].sublist(0, 5),
          ),
        );
    await pump(
      tester,
      const Size(800, 900),
      const DashboardView(platform: SupportPlatform.MacOS),
    );

    Rect rectOf(DashboardSwitchKind kind) => tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is DashboardSwitchTile && widget.kind == kind,
      ),
    );
    final proxy = rectOf(DashboardSwitchKind.systemProxy);
    final tailscale = rectOf(DashboardSwitchKind.tailscale);
    final https = rectOf(DashboardSwitchKind.httpsDecryption);
    final capture = rectOf(DashboardSwitchKind.httpCapture);
    expect(tailscale.size, proxy.size);
    expect(https.size, proxy.size);
    expect(https.top, tailscale.top);
    expect(capture.size, proxy.size);
    expect(capture.left, tailscale.left);
    expect(capture.top, greaterThan(tailscale.bottom));
    await close(tester);
  });

  testWidgets('the wide grid swaps its switches among themselves and back, '
      'and flips none', (tester) async {
    containerWith();
    await pump(
      tester,
      _wide,
      const DashboardView(platform: SupportPlatform.MacOS),
    );
    final slots = container.read(appSettingProvider).dashboardSlots;
    final tun = tester.getRect(find.byType(DashboardSwitchTile).last);
    await tap(tester, find.byTooltip('Edit'));

    final sheet = find.byType(DashboardSwitchSheet);
    List<DashboardSwitchKind> offered() => [
      for (final tile in tester.widgetList<DashboardSwitchTile>(
        find.descendant(of: sheet, matching: find.byType(DashboardSwitchTile)),
      ))
        tile.kind,
    ];
    Future<void> choose(DashboardSwitchKind kind) => tap(
      tester,
      find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
          (widget) => widget is DashboardSwitchTile && widget.kind == kind,
        ),
      ),
    );

    await tap(tester, find.byTooltip('Replace TUN'));
    expect(offered(), const [
      DashboardSwitchKind.tailscale,
      DashboardSwitchKind.httpsDecryption,
      DashboardSwitchKind.httpCapture,
      DashboardSwitchKind.trafficStatistics,
    ]);
    await choose(DashboardSwitchKind.trafficStatistics);

    expect(sheet, findsNothing);
    expect(container.read(appSettingProvider).dashboardSwitches, const [
      DashboardSwitchKind.systemProxy,
      DashboardSwitchKind.trafficStatistics,
    ]);
    expect(container.read(appSettingProvider).trafficStatistics, isTrue);
    expect(tester.getRect(find.byType(DashboardSwitchTile).last), tun);

    // Under edit the switch itself takes no tap either.
    await tap(
      tester,
      find.descendant(
        of: find.byType(DashboardSwitchTile).last,
        matching: find.byType(DashboardSwitch),
      ),
    );
    expect(container.read(appSettingProvider).trafficStatistics, isTrue);

    await tap(tester, find.byTooltip('Replace Traffic usage'));
    expect(offered(), contains(DashboardSwitchKind.tun));
    await choose(DashboardSwitchKind.tun);

    expect(
      container.read(appSettingProvider).dashboardSwitches,
      defaultDashboardSwitches,
    );
    expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
    expect(container.read(appSettingProvider).dashboardSlots, slots);
    await close(tester);
  });

  Future<bool> reachesSwitch(WidgetTester tester) async {
    for (var press = 0; press < 60; press++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused?.findAncestorWidgetOfExactType<DashboardSwitchTile>() !=
              null ||
          focused?.findAncestorWidgetOfExactType<DashboardSwitchCard>() !=
              null) {
        return true;
      }
    }
    return false;
  }

  for (final size in const [Size(800, 900), Size(412, 1400)]) {
    testWidgets('at ${size.width} wide the keyboard reaches a switch, but none '
        'under edit', (tester) async {
      containerWith();
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(dashboardWidgets: _switches));
      await pump(
        tester,
        size,
        const DashboardView(platform: SupportPlatform.MacOS),
      );
      expect(await reachesSwitch(tester), isTrue);
      await tap(tester, find.byTooltip('Edit'));
      expect(await reachesSwitch(tester), isFalse);
      await close(tester);
    });
  }

  testWidgets('the keyboard reaches a switch, but none under edit or offered '
      'in place of one', (tester) async {
    containerWith();
    await pump(
      tester,
      _wide,
      const DashboardView(platform: SupportPlatform.MacOS),
    );
    expect(await reachesSwitch(tester), isTrue);
    await tap(tester, find.byTooltip('Edit'));
    expect(await reachesSwitch(tester), isFalse);
    await tap(tester, find.byTooltip('Replace TUN'));
    expect(find.byType(DashboardSwitchSheet), findsOneWidget);
    expect(await reachesSwitch(tester), isFalse);
    await close(tester);
  });

  testWidgets('an Android tablet swaps no switch', (tester) async {
    containerWith();
    await pump(
      tester,
      _wide,
      const DashboardView(platform: SupportPlatform.Android),
    );
    await tap(tester, find.byTooltip('Edit'));

    expect(
      tester.widget<DashboardSwitchTile>(find.byType(DashboardSwitchTile)).kind,
      DashboardSwitchKind.vpn,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DashboardEditBadge && widget.glyph == AppGlyphs.swap,
      ),
      findsNWidgets(defaultDashboardSlots.length),
    );
    await close(tester);
  });
}

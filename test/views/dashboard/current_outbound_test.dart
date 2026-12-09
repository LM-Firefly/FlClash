import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ip_quality.dart';
import 'package:fl_clash/common/service_probe.dart'
    show directOutbound, routedOutbound;
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/status_card.dart';
import 'package:fl_clash/views/dashboard/widgets/su_access_glow.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import 'package:prism_ui/prism_ui.dart';
import '../../helpers/host_scaffold.dart';

const _ip = '203.0.113.9';

const _profile = Profile(id: 1, autoUpdateDuration: Duration.zero);

const _clean = IpSourceReport(
  source: IpQualitySource.ipLocate,
  vpn: false,
  proxy: false,
  tor: false,
  abuser: false,
);

const _residential = IpQuality(
  ip: _ip,
  type: IpType.residential,
  reports: [_clean],
  organization: 'Example Broadband',
  asn: 64500,
);

class _RecordingSetupAction extends SetupAction {
  final requests = <bool>[];

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) {
    requests.add(running);
    ref.read(runTimeProvider.notifier).value = running ? 1 : null;
    return Future.value(true);
  }
}

class _Ips extends OutboundIpProbe {
  @override
  RoutedProbeState<String, IpInfo> build() => const RoutedProbeState({
    routedOutbound: ProbeEntry(
      phase: ProbePhase.fresh,
      value: IpInfo(ip: _ip, countryCode: 'GB'),
    ),
  });

  @override
  void watch(String target) {}

  @override
  void unwatch(String target) {}
}

OutboundIp _address({int coreEpoch = 1}) => OutboundIp(
  url: 'https://www.cloudflare.com/cdn-cgi/trace',
  body: 'ip=$_ip\nloc=GB\n',
  delay: 0,
  chains: const [],
  stamp: RouteStampDto(epoch: coreEpoch, version: 1),
  hits: const [],
  nodeHits: const [],
);

const _timedOut = OutboundIp(
  url: '',
  body: '',
  delay: 0,
  chains: [],
  error: 'timeout',
  stamp: RouteStampDto(epoch: 1, version: 1),
  hits: [],
  nodeHits: [],
);

When<Future<OutboundIp>> _whenProbed(MockCoreApi api) => when(
  () => api.outboundIp(
    any(),
    any(),
    timeout: any(named: 'timeout'),
    guard: any(named: 'guard'),
  ),
);

void _verifyProbed(MockCoreApi api, {required int times}) => verify(
  () => api.outboundIp(
    any(),
    any(),
    timeout: any(named: 'timeout'),
    guard: any(named: 'guard'),
  ),
).called(times);

Widget _card({DashboardDensity density = DashboardDensity.standard}) =>
    HostScaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: density.isDesktop ? 600 : 380,
          height: density.isDesktop ? 208 : null,
          child: DashboardDensityScope(
            density: density,
            scale: 1,
            child: const StatusCard(),
          ),
        ),
      ),
    );

Widget _app(
  Future<IpQuality> Function(Ref ref, String ip) quality, {
  DashboardDensity density = DashboardDensity.standard,
  bool root = false,
}) {
  return TestApp(
    locale: const Locale('en'),
    overrides: [
      profilesProvider.overrideWithValue(const [_profile]),
      suspendProvider.overrideWithValue(false),
      rootAccessProvider.overrideWith((_) async => root),
      outboundIpProbeProvider.overrideWithBuild(
        (_, _) => const RoutedProbeState({
          routedOutbound: ProbeEntry(
            phase: ProbePhase.fresh,
            value: IpInfo(ip: _ip, countryCode: 'GB'),
          ),
        }),
      ),
      ipQualityProvider.overrideWith(quality),
    ],
    child: _card(density: density),
  );
}

Widget _probingApp(
  CoreController core, {
  Future<IpQuality> Function(Ref ref, String ip)? quality,
}) {
  return TestApp(
    locale: const Locale('en'),
    overrides: [
      profilesProvider.overrideWithValue(const [_profile]),
      routeTrackerProvider.overrideWithBuild(
        (ref, _) => RouteState(
          coreEpoch: 1,
          routeVersion: 1,
          hostEpoch: 1,
          proxied: ref.watch(isStartProvider),
          synced: true,
          live: true,
        ),
      ),
      coreHandlerProvider.overrideWithValue(core),
      ipQualityProvider.overrideWith(quality ?? (_, _) async => _residential),
    ],
    child: _card(),
  );
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder _clover() => find.ancestor(
  of: find.byType(ShapeBadge),
  matching: find.byWidgetPredicate((widget) => widget is PressRegion),
);

double _cloverTurn(WidgetTester tester) => tester
    .widget<ShapeBadge>(
      find.descendant(of: _clover(), matching: find.byType(ShapeBadge)),
    )
    .rotation;

double _rootGlow(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find
        .ancestor(
          of: find.byType(DashboardCard),
          matching: find.byType(CustomPaint),
        )
        .first,
  );
  return (paint.painter! as dynamic).opacity as double;
}

DashboardChip _chip(WidgetTester tester, String label) =>
    tester.widget<DashboardChip>(
      find.ancestor(of: find.text(label), matching: find.byType(DashboardChip)),
    );

void main() {
  setUpAll(() => registerFallbackValue(const OutboundIpParams(timeout: 0)));

  group('su access glow', () {
    Widget glow({required bool granted}) => TestApp(
      locale: const Locale('en'),
      child: Center(
        child: SizedBox(
          width: 320,
          height: 120,
          child: SuAccessGlow(
            granted: granted,
            shape: AppShape.all(AppCorner.lg),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    testWidgets('fades in and names it only to a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(glow(granted: false));
      await tester.pumpWidget(glow(granted: true));
      await tester.pump(const Duration(milliseconds: 150));

      expect(_rootGlow(tester), inExclusiveRange(0, 1));

      await tester.pump(commonDuration);

      expect(_rootGlow(tester), 1);
      expect(find.text('Root'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Status Root')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('stays plain without su', (tester) async {
      await tester.pumpWidget(glow(granted: false));
      await tester.pump(commonDuration);

      expect(_rootGlow(tester), 0);
    });

    testWidgets('is off on the status card even with su granted', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_app((_, _) async => _residential, root: true));
      await tester.pump(commonDuration);

      expect(suAccessGlowShown, isFalse);
      expect(find.byType(SuAccessGlow), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Status Root')), findsNothing);
      semantics.dispose();
    });
  });

  group('the exit address', () {
    testWidgets('shows with its country, type and score', (tester) async {
      await tester.pumpWidget(_app((_, _) async => _residential));
      await tester.pump();

      expect(find.text(_ip), findsOneWidget);
      expect(find.text('GB'), findsOneWidget);
      expect(find.text('Residential'), findsOneWidget);
      expect(find.text('Purity'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('100 Good')), findsOneWidget);
      expect(find.text('Example Broadband'), findsNothing);
      expect(find.text('Status'), findsOneWidget);
      expect(find.byGlyph(AppGlyphs.refresh), findsNothing);
    });

    testWidgets('a little wider than its card shrinks to fit', (tester) async {
      await tester.pumpWidget(_app((_, _) async => _residential));
      await tester.pump();

      expect(tester.widget<Text>(find.text(_ip)).overflow, isNull);
      expect(
        find.ancestor(of: find.text(_ip), matching: find.byType(FittedBox)),
        findsOneWidget,
      );
    });

    testWidgets('a flagged one shows its lower score', (tester) async {
      await tester.pumpWidget(
        _app(
          (_, _) async =>
              _residential.copyWith(reports: [_clean.copyWith(tor: true)]),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel(RegExp('30 Risky')), findsOneWidget);
    });

    testWidgets('says its type is unknown when no type was found', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app((_, _) async => throw const IpQualityLookupException([])),
      );
      await tester.pump();

      expect(find.text('GB'), findsOneWidget);
      expect(find.text('Not running'), findsOneWidget);
      expect(_chip(tester, 'Unknown type').tone, DashboardChipTone.idle);
      expect(find.byType(DashboardChip), findsNWidgets(2));
      expect(find.text('—'), findsNWidgets(2));
    });

    testWidgets('holds the place of its quality while it loads', (
      tester,
    ) async {
      final quality = Completer<IpQuality>();
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          overrides: [
            profilesProvider.overrideWithValue(const [_profile]),
            suspendProvider.overrideWithValue(false),
            outboundIpProbeProvider.overrideWith(_Ips.new),
            ipQualityProvider.overrideWith((_, _) => quality.future),
          ],
          child: _card(),
        ),
      );
      await tester.pump();

      expect(find.byType(SkeletonPill), findsNWidgets(2));
      expect(find.byType(SkeletonText), findsOneWidget);
      expect(tester.widget<PressRegion>(_clover()).onTap, isNull);
      final turn = _cloverTurn(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_cloverTurn(tester), isNot(turn));

      quality.complete(_residential);
      await tester.pumpAndSettle();

      expect(find.byType(SkeletonPill), findsNothing);
      expect(find.text('Residential'), findsOneWidget);
      expect(_cloverTurn(tester) % (math.pi / 2), closeTo(0, 1e-9));
      expect(tester.widget<PressRegion>(_clover()).onTap, isNotNull);
    });

    testWidgets('checks a failed quality again from its clover', (
      tester,
    ) async {
      final mocks = coreMocks();
      _whenProbed(mocks.api).thenAnswer((_) async => _address());
      var calls = 0;
      await tester.pumpWidget(
        _probingApp(
          mocks.controller,
          quality: (_, _) async {
            calls++;
            throw const IpQualityLookupException([]);
          },
        ),
      );
      await tester.pump();
      await tester.pump(commonDuration);
      expect(find.text('Unknown type'), findsOneWidget);

      await tester.tap(find.byTooltip('Retry'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      _verifyProbed(mocks.api, times: 2);
    });

    testWidgets('fits a phone', (tester) async {
      await tester.pumpWidget(
        _app((_, _) async => _residential, density: DashboardDensity.mobile),
      );
      await tester.pump();

      expect(find.text(_ip), findsOneWidget);
      expect(find.text('Residential'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens its details from the address, not the card', (
      tester,
    ) async {
      _useTallView(tester);
      await tester.pumpWidget(_app((_, _) async => _residential));
      await tester.pump();

      await tester.tap(find.text('Purity'));
      await tester.pumpAndSettle();
      expect(find.text('iplocate.io'), findsNothing);

      await tester.tap(find.text(_ip));
      await tester.pumpAndSettle();

      expect(find.text('Purity · Good'), findsOneWidget);
      expect(find.text('Nothing deducted'), findsOneWidget);
      expect(find.text('None'), findsNWidgets(4));
      expect(find.text('Residential'), findsNWidgets(2));
      final organization = tester.widget<RichText>(
        find.descendant(
          of: find.text('Example Broadband'),
          matching: find.byType(RichText),
        ),
      );
      expect(organization.textAlign, TextAlign.end);
      expect(find.text('AS64500'), findsOneWidget);
      expect(find.text('iplocate.io'), findsOneWidget);
    });

    testWidgets('lists every source when none found a type and checks again', (
      tester,
    ) async {
      _useTallView(tester);
      var calls = 0;
      await tester.pumpWidget(
        _app((_, _) async {
          calls++;
          throw const IpQualityLookupException([
            (
              source: IpQualitySource.identMe,
              status: IpQualitySourceStatus.ipMismatch,
            ),
            (
              source: IpQualitySource.ipLocate,
              status: IpQualitySourceStatus.rateLimited,
            ),
          ]);
        }),
      );
      await tester.pump();

      await tester.tap(find.byTooltip('Outbound IP details'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't determine the IP type"), findsOneWidget);
      expect(find.text('Different outbound IP'), findsOneWidget);
      expect(find.text('Rate limited'), findsOneWidget);

      await tester.tap(find.byTooltip('Check again'));
      await tester.pumpAndSettle();

      expect(calls, 2);
    });

    testWidgets('is masked everywhere once hidden', (tester) async {
      _useTallView(tester);
      await tester.pumpWidget(_app((_, _) async => _residential));
      await tester.pump();

      await tester.tap(find.byTooltip('Outbound IP details'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Hide IP'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide IP'));
      await tester.pumpAndSettle();

      expect(find.text(_ip), findsNothing);
      expect(find.text(IpQualityText.mask), findsNWidgets(2));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StatusCard)),
      );
      expect(container.read(appSettingProvider).hideIp, isTrue);
    });

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(StatusCard)));

    void start(WidgetTester tester) {
      containerOf(tester).read(runTimeProvider.notifier).value = 1;
    }

    ProbePhase phaseOf(WidgetTester tester) => containerOf(
      tester,
    ).read(outboundIpProbeProvider).entryOf(routedOutbound).phase;

    Future<void> startProxy(WidgetTester tester) async {
      start(tester);
      await tester.pump();
      await tester.pump(probeMoveSettleDuration);
      await tester.pump();
    }

    testWidgets('that fails once keeps checking for a second answer', (
      tester,
    ) async {
      final mocks = coreMocks();
      var failing = true;
      _whenProbed(mocks.api).thenAnswer((invocation) async {
        final proxyName = invocation.positionalArguments.first as String;
        if (proxyName != directOutbound && failing) {
          throw TimeoutException('no answer');
        }
        return _address();
      });
      await tester.pumpWidget(_probingApp(mocks.controller));
      await tester.pump();
      await tester.pump(commonDuration);
      expect(find.text(_ip), findsOneWidget);

      await startProxy(tester);
      expect(phaseOf(tester), ProbePhase.probing);
      expect(find.text('Check failed'), findsNothing);
      expect(find.byType(SkeletonText), findsNWidgets(2));

      failing = false;
      await tester.pump(probeConfirmDelay);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text(_ip), findsOneWidget);
      expect(find.byType(SkeletonText), findsNothing);
    });

    testWidgets('that fails twice is shown, then asked again behind it', (
      tester,
    ) async {
      final mocks = coreMocks();
      final asked = <String>[];
      const failing = true;
      _whenProbed(mocks.api).thenAnswer((invocation) async {
        final proxyName = invocation.positionalArguments.first as String;
        asked.add(proxyName);
        if (proxyName != directOutbound && failing) {
          throw TimeoutException('no answer');
        }
        return _address();
      });
      await tester.pumpWidget(_probingApp(mocks.controller));
      await tester.pump();
      await tester.pump(commonDuration);

      await startProxy(tester);
      await tester.pump(probeConfirmDelay);
      await tester.pumpAndSettle();
      expect(find.text('Check failed'), findsOneWidget);
      expect(find.text('Tap the icon to retry'), findsOneWidget);
      expect(asked, [directOutbound, routedOutbound, routedOutbound]);

      await tester.tap(find.byTooltip('Retry'));
      await tester.pump();
      expect(asked, hasLength(4));
      await tester.pumpAndSettle();
      expect(find.text('Check failed'), findsOneWidget);

      await tester.pump(const Duration(minutes: 1));
      expect(asked, hasLength(4));
    });

    testWidgets('that timed out is shown without a second attempt', (
      tester,
    ) async {
      final mocks = coreMocks();
      _whenProbed(mocks.api).thenAnswer((invocation) async {
        final proxyName = invocation.positionalArguments.first as String;
        return proxyName == directOutbound ? _address() : _timedOut;
      });
      await tester.pumpWidget(_probingApp(mocks.controller));
      await tester.pump();
      await tester.pump(commonDuration);

      await startProxy(tester);
      await tester.pump(commonDuration);
      expect(find.text('Check failed'), findsOneWidget);
    });
  });

  group('the start button', () {
    late ProviderContainer container;

    ProviderContainer containerWith({
      List<Profile> profiles = const [_profile],
      bool suspended = false,
    }) => ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        profilesProvider.overrideWithValue(profiles),
        outboundIpProbeProvider.overrideWith(_Ips.new),
        ipQualityProvider.overrideWith((_, _) async => _residential),
        setupActionProvider.overrideWith(_RecordingSetupAction.new),
        suspendProvider.overrideWithValue(suspended),
      ],
    );

    tearDown(() => container.dispose());

    Future<void> pumpCard(
      WidgetTester tester, {
      DashboardDensity density = DashboardDensity.standard,
      bool glass = false,
    }) async {
      globalState.container = container;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: LiquidGlassScope(
              enabled: glass,
              child: LiquidGlassHost(
                enabled: glass,
                child: _card(density: density),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder startButton() =>
        find.byWidgetPredicate((widget) => widget is PressRegion).last;

    testWidgets('dispatches each toggle through the shared running state', (
      tester,
    ) async {
      container = containerWith();
      container.read(runTimeProvider.notifier).value = 1;
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await pumpCard(tester);
      final action =
          container.read(setupActionProvider.notifier) as _RecordingSetupAction;

      await tester.tap(startButton());
      expect(action.requests, [false]);
      expect(container.read(isStartProvider), isFalse);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Start'), findsOneWidget);

      await tester.tap(startButton());
      expect(action.requests, [false, true]);
      expect(container.read(isStartProvider), isTrue);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop'), findsOneWidget);
    });

    testWidgets('a suspended tunnel swaps in the Wi-Fi off glyph and says so', (
      tester,
    ) async {
      container = containerWith(suspended: true);
      container.read(runTimeProvider.notifier).value = 1;
      await pumpCard(tester);
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(StatusCard));
      expect(
        find.byTooltip(context.appLocalizations.suspended),
        findsOneWidget,
      );
      expect(find.text(context.appLocalizations.suspended), findsOneWidget);
      expect(find.byGlyph(AppGlyphs.wifiOff), findsOneWidget);
    });

    testWidgets('on glass stays a solid fill that adds no pane to capture', (
      tester,
    ) async {
      container = containerWith();
      container.read(runTimeProvider.notifier).value = 1;
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await pumpCard(tester, glass: true);
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlass), findsNothing);

      var frames = 0;
      var snapshots = 0;
      var panes = 0;
      for (var i = 0; i < 2; i++) {
        await tester.tap(startButton());
        while (tester.binding.hasScheduledFrame) {
          LiquidGlassHost.debugLastCapture = null;
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
          final capture = LiquidGlassHost.debugLastCapture;
          snapshots += capture?.snapshots ?? 0;
          panes = math.max(panes, capture?.panes.length ?? 0);
        }
      }
      expect(frames, greaterThan(20));
      expect((snapshots: snapshots, panes: panes), (snapshots: 0, panes: 0));
    });

    testWidgets('swells under a press', (tester) async {
      container = containerWith();
      container.read(runTimeProvider.notifier).value = 1;
      await pumpCard(tester);
      await tester.pumpAndSettle();

      final press = find.descendant(
        of: startButton(),
        matching: find.byType(ElasticPress),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(startButton()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final shape = tester.renderObject<RenderBox>(
        find.descendant(of: press, matching: find.byType(CustomPaint)).first,
      );
      expect(ElasticPress.liftOf(shape), greaterThan(0.5));
      await gesture.cancel();
      await tester.pumpAndSettle();
    });

    testWidgets('starts without a profile, which runs everything direct', (
      tester,
    ) async {
      container = containerWith(profiles: const []);
      await pumpCard(tester, density: DashboardDensity.mobile);

      final toggle = tester.widget<PressRegion>(startButton());
      expect(toggle.onTap, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });
}

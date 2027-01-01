import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/service_probe.dart' show routedOutbound;
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/exit_flag_petals.dart';
import 'package:fl_clash/views/dashboard/widgets/status_card.dart';
import 'package:fl_clash/views/dashboard/widgets/su_access_glow.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/answered_probes.dart';
import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import 'package:prism_ui/prism_ui.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/shown_quality.dart';
import '../../helpers/shown_run.dart';

const _ip = '203.0.113.9';
const _nextIp = '203.0.113.10';

const _profile = Profile(id: 1, autoUpdateDuration: Duration.zero);

IpSourceReport _report({bool proxy = false, bool tor = false}) =>
    IpSourceReport(
      source: IpQualitySource.ipLocate,
      vpn: false,
      proxy: proxy,
      tor: tor,
      abuser: false,
    );

IpQuality _quality({
  IpType type = IpType.residential,
  List<IpSourceReport>? reports,
  String? organization = 'Example Broadband',
}) => IpQuality(
  ip: _ip,
  type: type,
  reports: reports ?? [_report()],
  organization: organization,
  asn: 64500,
);

final _residential = _quality();

class _RecordingSetupAction extends SetupAction {
  final requests = <bool>[];

  @override
  Future<void> setRunning(bool running) async {
    requests.add(running);
    ref.container.showRunTime(running ? 1 : null);
  }
}

class _HeldFlags extends CachingAssetBundle {
  var release = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    if (key.startsWith('packages/circle_flags/')) await release.future;
    return rootBundle.load(key);
  }
}

class _SphereFlags extends CachingAssetBundle {
  var release = Completer<void>()..complete();
  String? missing;
  var loads = 0;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    loads++;
    await release.future;
    if (key.endsWith('/$missing.svg')) throw FlutterError('no asset $key');
    return rootBundle.loadString(key, cache: false);
  }
}

class _Ips extends OutboundIpProbe {
  _Ips([ExitEntry? entry]) : _entry = entry ?? foundExit(_ip, 'GB');

  final ExitEntry _entry;

  @override
  Map<String, ExitEntry> build() => {routedOutbound: _entry};

  @override
  void watch(String target) {}

  @override
  void unwatch(String target) {}

  var asked = 0;

  @override
  void refresh(Iterable<String> targets) => asked++;

  void search() =>
      state = const {routedOutbound: ExitEntry(state: ProbeState.asking)};

  void recheck() => state = const {
    routedOutbound: ExitEntry(
      state: ProbeState.asking,
      found: IpInfo(ip: _ip, countryCode: 'GB'),
    ),
  };

  void moveTo(String countryCode, {String ip = _ip}) =>
      state = {routedOutbound: foundExit(ip, countryCode)};
}

Widget _card({
  DashboardDensity density = DashboardDensity.standard,
  double? width,
}) => HostScaffold(
  body: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width ?? (density.isDesktop ? 600 : 380),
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
  ShownQuality Function() quality, {
  DashboardDensity density = DashboardDensity.standard,
  bool root = false,
  String countryCode = 'GB',
  double? width,
  Locale locale = const Locale('en'),
}) {
  return TestApp(
    locale: locale,
    overrides: [
      profilesProvider.overrideWithValue(const [_profile]),
      suspendProvider.overrideWithValue(false),
      rootAccessProvider.overrideWith((_) async => root),
      outboundIpProbeProvider.overrideWithBuild(
        (_, _) => {routedOutbound: foundExit(_ip, countryCode)},
      ),
      ipQualityProvider.overrideWith2((_) => quality()),
    ],
    child: _card(density: density, width: width),
  );
}

ShownQuality Function() _shown(IpQuality quality) =>
    () => ShownQuality(foundQuality(quality));

ShownQuality Function() _failed([
  void Function()? onRefresh,
  List<IpQualityFailure> failures = const [],
]) =>
    () => ShownQuality(
      IpQualityCheck(state: IpQualityCheckStateFailed(failures: failures)),
      onRefresh: onRefresh,
    );

Widget _exitApp(_Ips ips, ShownQuality Function() quality) => TestApp(
  locale: const Locale('en'),
  overrides: [
    profilesProvider.overrideWithValue(const [_profile]),
    outboundIpProbeProvider.overrideWith(() => ips),
    ipQualityProvider.overrideWith2((_) => quality()),
  ],
  child: _card(),
);

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder _badge() => find.descendant(
  of: find.byTooltip('Retry'),
  matching: find.byWidgetPredicate((widget) => widget is PressRegion),
);

Finder _flag(String code) => find.descendant(
  of: _badge(),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == code,
  ),
);

Finder _disc() => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is FlagPetalsPainter,
);

FlagPetalsPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_disc()).painter! as FlagPetalsPainter;

/// The flag it turns from and the one it turns to, the same while it is still.
(String, String) _faces(WidgetTester tester) {
  final painter = _painter(tester);
  return (painter.from.code, painter.to.code);
}

/// Pumps between the engine's replies until [done], or only a few times when
/// nothing is to come.
Future<void> _load(WidgetTester tester, [bool Function()? done]) async {
  await tester.pump();
  for (
    var i = 0;
    i < (done == null ? 10 : 500) && !(done?.call() ?? false);
    i++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
  }
  expect(done?.call() ?? true, isTrue);
}

Future<void> _loadFlag(WidgetTester tester, String code) => _load(
  tester,
  () => _disc().evaluate().isNotEmpty && _faces(tester) == (code, code),
);

double _turned(WidgetTester tester) => _painter(tester).progress.value;

Finder _checkingRing() =>
    find.descendant(of: _badge(), matching: find.byType(ActivityIndicator));

Finder _badgeSkeleton() =>
    find.descendant(of: _badge(), matching: find.byType(SkeletonPill));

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

double _ringOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find
          .ancestor(of: _checkingRing(), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

DashboardChip _chip(WidgetTester tester, String label) =>
    tester.widget<DashboardChip>(
      find.ancestor(of: find.text(label), matching: find.byType(DashboardChip)),
    );

void main() {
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
      await tester.pumpWidget(_app(_shown(_residential), root: true));
      await tester.pump(commonDuration);

      expect(suAccessGlowShown, isFalse);
      expect(find.byType(SuAccessGlow), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Status Root')), findsNothing);
      semantics.dispose();
    });
  });

  group('the exit address', () {
    testWidgets('shows with its country, type, quality and organization', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_shown(_residential)));
      await tester.pump();

      expect(find.text(_ip), findsOneWidget);
      expect(_flag('GB'), findsOneWidget);
      expect(_chip(tester, 'Home').tone, DashboardChipTone.idle);
      expect(find.bySemanticsLabel(RegExp('Residential')), findsOneWidget);
      expect(_chip(tester, 'Good').tone, DashboardChipTone.ok);
      expect(find.bySemanticsLabel(RegExp('Quality Good')), findsOneWidget);
      expect(find.textContaining('Quality'), findsNothing);
      expect(find.text('Organization'), findsOneWidget);
      expect(find.text('Example Broadband'), findsOneWidget);
      expect(find.text('Purity'), findsNothing);
      expect(find.text('100'), findsNothing);
      expect(find.text('Status'), findsOneWidget);
      expect(find.byGlyph(AppGlyphs.refresh), findsNothing);
    });

    testWidgets('a little wider than its card shrinks to fit', (tester) async {
      await tester.pumpWidget(_app(_shown(_residential)));
      await tester.pump();

      expect(tester.widget<Text>(find.text(_ip)).overflow, isNull);
      expect(
        find.ancestor(of: find.text(_ip), matching: find.byType(FittedBox)),
        findsOneWidget,
      );
    });

    for (final (quality, label, tone) in [
      (_residential, 'Good', DashboardChipTone.ok),
      (
        _quality(type: IpType.hosting, reports: [_report(proxy: true)]),
        'Normal',
        DashboardChipTone.warn,
      ),
      (
        _quality(reports: [_report(tor: true)]),
        'Risky',
        DashboardChipTone.error,
      ),
    ]) {
      testWidgets('fills its chip for $label as the details do', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_shown(quality)));
        await tester.pump();

        expect(_chip(tester, label).tone, tone);
        expect(find.bySemanticsLabel(RegExp('Quality $label')), findsOneWidget);
        final context = tester.element(find.text(label));
        final pill = tester.widget<Container>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Container))
              .first,
        );
        expect(
          (pill.decoration! as ShapeDecoration).color,
          quality.level!.fill(context),
        );
      });
    }

    testWidgets('shows no quality for an address no source checked', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          _shown(
            _quality(
              reports: const [IpSourceReport(source: IpQualitySource.ipLocate)],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_chip(tester, 'Home').tone, DashboardChipTone.idle);
      expect(find.bySemanticsLabel(RegExp('Quality')), findsNothing);
      expect(find.byType(DashboardChip), findsNWidgets(2));
      expect(find.text('Example Broadband'), findsOneWidget);
    });

    for (final organization in [null, '']) {
      testWidgets('names its network by ASN for organization "$organization"', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(_shown(_quality(organization: organization))),
        );
        await tester.pump();

        expect(find.text('AS64500'), findsOneWidget);
      });
    }

    for (final (width, shrinks) in [(600.0, false), (320.0, true)]) {
      testWidgets('keeps both chips on one line in a $width dp card', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_shown(_residential), width: width));
        await tester.pump();

        Finder chip(String label) => find.ancestor(
          of: find.text(label),
          matching: find.byType(DashboardChip),
        );
        final row = tester.getRect(
          find
              .ancestor(of: chip('Home'), matching: find.byType(FittedBox))
              .first,
        );
        final type = tester.getRect(chip('Home'));
        final quality = tester.getRect(chip('Good'));
        expect(quality.top, moreOrLessEquals(type.top));
        expect(quality.left, greaterThan(type.right));
        expect(quality.right, lessThanOrEqualTo(row.right + 0.01));
        expect(type.height, shrinks ? lessThan(23) : moreOrLessEquals(24));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('abbreviates its chips, not its details or their reading', (
      tester,
    ) async {
      _useTallView(tester);
      await tester.pumpWidget(
        _app(
          _shown(_quality(type: IpType.mobile, reports: [_report(tor: true)])),
          locale: const Locale('ru'),
        ),
      );
      await _loadFlag(tester, 'gb');

      expect(_chip(tester, 'Моб.').tone, DashboardChipTone.idle);
      expect(_chip(tester, 'Риск').tone, DashboardChipTone.error);
      expect(find.bySemanticsLabel(RegExp('Мобильная сеть')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Качество Рискованный')),
        findsOneWidget,
      );

      await tester.tap(find.text(_ip));
      await tester.pumpAndSettle();

      expect(find.text('Мобильная сеть'), findsOneWidget);
      expect(find.textContaining('Рискованный'), findsOneWidget);
    });

    testWidgets('calls a French data center a server on its chip', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          _shown(_quality(type: IpType.hosting)),
          locale: const Locale('fr'),
        ),
      );
      await tester.pump();

      expect(find.text('Serveur'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Centre de données')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Qualité Normale')), findsOneWidget);
    });

    testWidgets('says its type is unknown when no type was found', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_failed()));
      await tester.pump();

      expect(_flag('GB'), findsOneWidget);
      expect(find.text('Not running'), findsOneWidget);
      expect(_chip(tester, 'Unknown type').tone, DashboardChipTone.idle);
      expect(find.byType(DashboardChip), findsNWidgets(2));
      expect(find.text('Organization'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
    });

    testWidgets('holds the place of its quality while it loads', (
      tester,
    ) async {
      late ShownQuality quality;
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          overrides: [
            profilesProvider.overrideWithValue(const [_profile]),
            suspendProvider.overrideWithValue(false),
            outboundIpProbeProvider.overrideWith(_Ips.new),
            ipQualityProvider.overrideWith2(
              (_) => quality = ShownQuality(loadingQuality),
            ),
          ],
          child: _card(),
        ),
      );
      await _loadFlag(tester, 'gb');

      expect(find.byType(SkeletonPill), findsNWidgets(3));
      expect(
        find.descendant(of: _badge(), matching: find.byType(SkeletonPill)),
        findsNothing,
      );
      expect(find.text('Organization'), findsOneWidget);
      expect(find.byType(SkeletonText), findsOneWidget);
      expect(tester.widget<PressRegion>(_badge()).onTap, isNull);
      expect(_checkingRing(), findsOneWidget);
      final flagSize = tester.getSize(_flag('GB'));
      expect(
        tester.getSize(_checkingRing()).width,
        greaterThan(flagSize.width),
      );

      quality.show(foundQuality(_residential));
      await tester.pumpAndSettle();

      expect(find.byType(SkeletonPill), findsNothing);
      expect(find.byType(SkeletonText), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);
      expect(find.text('Example Broadband'), findsOneWidget);
      expect(_checkingRing(), findsNothing);
      expect(tester.getSize(_flag('GB')), flagSize);
      expect(tester.widget<PressRegion>(_badge()).onTap, isNotNull);
    });

    testWidgets('checks a failed quality again from its flag', (tester) async {
      final ips = _Ips();
      var calls = 0;
      await tester.pumpWidget(_exitApp(ips, _failed(() => calls++)));
      await _loadFlag(tester, 'gb');
      await tester.pump(commonDuration);
      expect(find.text('Unknown type'), findsOneWidget);

      await tester.tap(find.byTooltip('Retry'));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(ips.asked, 1);
    });

    testWidgets('keeps the skeleton until its flag is drawn', (tester) async {
      final flags = _HeldFlags();
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: _app(_shown(_residential))),
      );
      await tester.pump();

      expect(_badgeSkeleton(), findsOneWidget);
      final held = tester.getSize(_badgeSkeleton());
      expect(_disc(), findsNothing);

      flags.release.complete();
      await _loadFlag(tester, 'gb');

      expect(_badgeSkeleton(), findsNothing);
      expect(tester.getSize(_disc()), held);
    });

    testWidgets('has a flag asset for the country, or a globe', (tester) async {
      Future<ByteData> flag(String code) =>
          rootBundle.load('packages/circle_flags/assets/svg/$code.svg');
      await tester.runAsync(() async {
        for (final code in ['cn', 'gb', 'hk', 'jp', 'sg', 'tw', 'us']) {
          expect((await flag(code)).lengthInBytes, isPositive);
        }
      });

      await tester.pumpWidget(_app(_shown(_residential), countryCode: 'T1'));
      await _load(
        tester,
        () => find.byGlyph(AppGlyphs.proxies).evaluate().isNotEmpty,
      );

      expect(find.byGlyph(AppGlyphs.proxies), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Widget movableApp([
      _Ips Function() ips = _Ips.new,
      IpQuality Function(String ip)? quality,
    ]) => TestApp(
      locale: const Locale('en'),
      overrides: [
        profilesProvider.overrideWithValue(const [_profile]),
        suspendProvider.overrideWithValue(false),
        outboundIpProbeProvider.overrideWith(ips),
        ipQualityProvider.overrideWith2(
          (ip) => _shown(quality?.call(ip) ?? _residential)(),
        ),
      ],
      child: _card(),
    );

    _Ips ipsOf(WidgetTester tester) =>
        ProviderScope.containerOf(
              tester.element(find.byType(StatusCard)),
            ).read(outboundIpProbeProvider.notifier)
            as _Ips;

    testWidgets('keeps the focus on its address as that changes', (
      tester,
    ) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      final focus = Focus.of(tester.element(find.text(_ip)))..requestFocus();
      ipsOf(tester).moveTo('GB', ip: _nextIp);
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(find.text(_nextIp))), focus);
      expect(focus.hasPrimaryFocus, isTrue);
      ipsOf(tester).search();
      await tester.pump();
      await tester.pump(commonDuration);
      expect(focus.hasPrimaryFocus, isTrue);
    });

    testWidgets('tells a screen reader only the current exit midway', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final hosting = _quality(
        type: IpType.hosting,
        reports: [_report(tor: true)],
        organization: 'Next Hosting',
      );
      await tester.pumpWidget(
        movableApp(_Ips.new, (ip) => ip == _nextIp ? hosting : _residential),
      );
      await _loadFlag(tester, 'gb');
      void expectTold(List<String> texts, Matcher matcher) {
        for (final text in texts) {
          expect(find.bySemanticsLabel(RegExp(text)), matcher);
        }
      }

      const before = [_ip, 'Residential', 'Quality Good', 'Example Broadband'];
      const after = [_nextIp, 'Data center', 'Quality Risky', 'Next Hosting'];
      expectTold(before, findsOneWidget);
      ipsOf(tester).moveTo('GB', ip: _nextIp);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(_ip), findsOneWidget);
      expectTold(before, findsNothing);
      expectTold(after, findsOneWidget);
      semantics.dispose();
    });

    testWidgets('fades the ring of a check in and out around a still flag', (
      tester,
    ) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();
      expect(_checkingRing(), findsNothing);

      var flagPaints = 0;
      debugProfilePaintsEnabled = true;
      debugOnProfilePaint = (object) {
        if (object is RenderCustomPaint &&
            object.painter is FlagPetalsPainter) {
          flagPaints++;
        }
      };
      try {
        ipsOf(tester).recheck();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
        expect(_ringOpacity(tester), inExclusiveRange(0, 1));
        expect(flagPaints, 0);
      } finally {
        debugProfilePaintsEnabled = false;
        debugOnProfilePaint = null;
      }
      await tester.pump(commonDuration);
      expect(_ringOpacity(tester), 1);

      ipsOf(tester).moveTo('GB');
      await tester.pump();
      await tester.pump(commonDuration ~/ 2);
      expect(_ringOpacity(tester), inExclusiveRange(0, 1));

      await tester.pumpAndSettle();
      expect(_checkingRing(), findsNothing);
    });

    testWidgets('takes a ring back from where it got to', (tester) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      ipsOf(tester).recheck();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final reached = _ringOpacity(tester);
      expect(reached, inExclusiveRange(0, 0.6));

      ipsOf(tester).moveTo('GB');
      await tester.pump();
      expect(_ringOpacity(tester), closeTo(reached, 0.01));
      await tester.pump(const Duration(milliseconds: 30));
      expect(_ringOpacity(tester), lessThan(reached));

      await tester.pumpAndSettle();
      expect(_checkingRing(), findsNothing);
    });

    testWidgets('holds the place of its flag until a country is known', (
      tester,
    ) async {
      await tester.pumpWidget(
        movableApp(() => _Ips(const ExitEntry(state: ProbeState.asking))),
      );
      await tester.pump();

      expect(
        find.descendant(of: _badge(), matching: find.byType(SkeletonPill)),
        findsOneWidget,
      );
      expect(_disc(), findsNothing);
    });

    testWidgets('keeps its flag while the next exit is looked up', (
      tester,
    ) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      ipsOf(tester).search();
      await tester.pump();
      await tester.pump(commonDuration);

      expect(_faces(tester), ('gb', 'gb'));
      expect(_badgeSkeleton(), findsNothing);
      expect(_checkingRing(), findsOneWidget);
    });

    testWidgets('keeps its flag still for the same country', (tester) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      for (final code in ['GB', 'gb']) {
        ipsOf(tester).moveTo(code, ip: _nextIp);
        await _load(tester);
        expect(_faces(tester), ('gb', 'gb'));
      }
    });

    Future<void> awaitOpening(WidgetTester tester) => _load(tester, () {
      final (from, to) = _faces(tester);
      return from != to;
    });

    const midway = Duration(milliseconds: 200);

    testWidgets('opens a drawn flag of another country in petals', (
      tester,
    ) async {
      final flags = _HeldFlags()..release.complete();
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: movableApp()),
      );
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      final next = flags.release = Completer<void>();
      ipsOf(tester).moveTo('KR');
      await _load(tester);
      await tester.pump(commonDuration);
      expect(_faces(tester), ('gb', 'gb'));

      next.complete();
      await awaitOpening(tester);
      expect(_faces(tester), ('gb', 'kr'));

      await tester.pumpAndSettle();
      expect(_faces(tester), ('kr', 'kr'));
    });

    testWidgets('opens one flag fully before it starts the next', (
      tester,
    ) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      ipsOf(tester).moveTo('DE');
      await awaitOpening(tester);
      await tester.pump();
      await tester.pump(midway);
      final reached = _turned(tester);
      expect(reached, inExclusiveRange(0, 1));

      ipsOf(tester).moveTo('FR');
      await _load(tester);
      expect(_turned(tester), reached);
      expect(_faces(tester), ('gb', 'de'));

      await tester.pump(flagRevealDuration);
      await awaitOpening(tester);
      expect(_faces(tester), ('de', 'fr'));

      await tester.pump();
      await tester.pumpAndSettle();
      expect(_faces(tester), ('fr', 'fr'));
    });

    testWidgets('lands its flag once animations are turned off', (
      tester,
    ) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      ipsOf(tester).moveTo('IT');
      await awaitOpening(tester);
      await tester.pump();
      await tester.pump(midway);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();

      expect(_faces(tester), ('it', 'it'));
    });

    testWidgets('shows a globe for a flag that cannot load', (tester) async {
      final flags = _SphereFlags()..missing = 'pt';
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: movableApp()),
      );
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      ipsOf(tester).moveTo('PT');
      await _load(tester, () => _disc().evaluate().isEmpty);

      expect(flags.loads, 2);
      expect(find.byGlyph(AppGlyphs.proxies), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a flag holds just the texture it uploaded', (tester) async {
      final created = <ui.Image>[];
      final onCreate = ui.Image.onCreate;
      ui.Image.onCreate = created.add;
      final FlagFace face;
      try {
        face = (await tester.runAsync(
          () => FlagFace.load(bundle: _SphereFlags(), code: 'gb', pixels: 8),
        ))!;
      } finally {
        ui.Image.onCreate = onCreate;
      }
      final held = created.where((image) => !image.debugDisposed);
      expect(held.map((image) => (image.width, image.height)), [(16, 16)]);

      face.dispose();
      expect(held, isEmpty);
    });

    testWidgets('leaves the rim of a still flag to its shader', (tester) async {
      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');

      final size = tester.getSize(_disc());
      expect(
        tester.renderObject(_disc()),
        paints..rect(rect: (Offset.zero & size).inflate(1)),
      );
    });

    testWidgets('draws a round flag without its shader', (tester) async {
      final pixels = await tester.runAsync(() async {
        const side = 48;
        final square = ui.PictureRecorder();
        Canvas(square).drawPaint(Paint()..color = const Color(0xFFFF0000));
        final face = FlagFace(
          code: 'xx',
          pixels: side,
          image: await square.endRecording().toImage(side * 2, side * 2),
        );
        final recorder = ui.PictureRecorder();
        FlagPetalsPainter(
          from: face,
          to: face,
          progress: kAlwaysDismissedAnimation,
          color: const Color(0xFF0000FF),
          shadows: const [],
          devicePixelRatio: 1,
        ).paint(Canvas(recorder), const Size.square(48));
        final image = await recorder.endRecording().toImage(side, side);
        final bytes = await image.toByteData();
        image.dispose();
        face.dispose();
        return [
          for (final (x, y) in [(24, 24), (1, 24), (2, 2)])
            bytes!.getUint32((y * side + x) * 4),
        ];
      });

      expect(pixels, [0xFF0000FF, 0xFF0000FF, 0]);
    });

    testWidgets('uploads a flag at twice the badge pixel size', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(movableApp());
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      final badgePx = (tester.getSize(_badge()).shortestSide * 2).ceil();
      final expectedSide = badgePx * 2;
      final created = <ui.Image>[];
      final onCreate = ui.Image.onCreate;
      ui.Image.onCreate = created.add;
      try {
        ipsOf(tester).moveTo('KR');
        await awaitOpening(tester);
      } finally {
        ui.Image.onCreate = onCreate;
      }

      expect(
        created
            .where((image) => !image.debugDisposed)
            .map((image) => (image.width, image.height)),
        [(expectedSide, expectedSide)],
      );
      await tester.pumpAndSettle();
    });

    testWidgets('turns to a country an abandoned turn was loading', (
      tester,
    ) async {
      final flags = _SphereFlags();
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: movableApp()),
      );
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      final held = flags.release = Completer<void>();
      ipsOf(tester).moveTo('KR');
      await _load(tester);
      expect(flags.loads, 2);

      ipsOf(tester).moveTo('');
      await tester.pump();
      flags.release = Completer<void>()..complete();
      ipsOf(tester).moveTo('FR');
      await _loadFlag(tester, 'fr');
      flags.release = held;
      ipsOf(tester).moveTo('KR');
      await _load(tester);

      held.complete();
      await awaitOpening(tester);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(_faces(tester), ('kr', 'kr'));
    });

    testWidgets('drops a turn still loading once the exit is looked up again', (
      tester,
    ) async {
      final flags = _SphereFlags();
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: movableApp()),
      );
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();

      final held = flags.release = Completer<void>();
      ipsOf(tester).moveTo('KR');
      await _load(tester);
      expect(flags.loads, 2);

      ipsOf(tester).search();
      await tester.pump();
      final created = <ui.Image>[];
      final onCreate = ui.Image.onCreate;
      ui.Image.onCreate = created.add;
      try {
        held.complete();
        await _load(tester);
      } finally {
        ui.Image.onCreate = onCreate;
      }

      expect(created, isNotEmpty);
      expect(created.where((image) => !image.debugDisposed), isEmpty);

      expect(_faces(tester), ('gb', 'gb'));
    });

    testWidgets('cuts to another country without animations', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final flags = _SphereFlags();
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: flags, child: movableApp()),
      );
      await _loadFlag(tester, 'gb');
      await tester.pump();

      ipsOf(tester).moveTo('SE');
      await _loadFlag(tester, 'se');
      await tester.pump();
      await tester.pump();

      expect(_faces(tester), ('se', 'se'));
    });

    testWidgets('shows a globe without a country code', (tester) async {
      await tester.pumpWidget(movableApp());
      await tester.pump();

      ipsOf(tester).moveTo('');
      await tester.pump();

      expect(find.byGlyph(AppGlyphs.proxies), findsOneWidget);
      expect(_disc(), findsNothing);
    });

    testWidgets('checks an address without a country around its globe', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(() => ShownQuality(loadingQuality), countryCode: ''),
      );
      await tester.pump();

      expect(_badgeSkeleton(), findsNothing);
      expect(find.byGlyph(AppGlyphs.proxies), findsOneWidget);
      expect(_checkingRing(), findsOneWidget);
    });

    testWidgets('drops its flag for a country that has none', (tester) async {
      await tester.pumpWidget(movableApp());
      // A flag no other test mounts, so none has left it loading in the cache.
      await tester.pump();
      ipsOf(tester).moveTo('JP');
      await _loadFlag(tester, 'jp');
      expect(_faces(tester), ('jp', 'jp'));
      await tester.pumpAndSettle();

      ipsOf(tester).moveTo('T1');
      await _load(tester, () => _disc().evaluate().isEmpty);

      expect(find.byGlyph(AppGlyphs.proxies), findsOneWidget);
    });

    testWidgets('fits a phone', (tester) async {
      await tester.pumpWidget(
        _app(_shown(_residential), density: DashboardDensity.mobile),
      );
      await tester.pump();

      expect(find.text(_ip), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens its details from the address, not the card', (
      tester,
    ) async {
      _useTallView(tester);
      await tester.pumpWidget(_app(_shown(_residential)));
      await _loadFlag(tester, 'gb');

      await tester.tap(find.text('Example Broadband'));
      await tester.pumpAndSettle();
      expect(find.text('iplocate.io'), findsNothing);

      await tester.tap(find.text(_ip));
      await tester.pumpAndSettle();

      expect(find.text('Purity · Good'), findsOneWidget);
      expect(find.text('Nothing deducted'), findsOneWidget);
      expect(find.text('None'), findsNWidgets(4));
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Residential'), findsOneWidget);
      final organization = tester.widget<RichText>(
        find.descendant(
          of: find.text('Example Broadband').last,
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
        _app(
          _failed(() => calls++, const [
            IpQualityFailure(
              source: IpQualitySource.identMe,
              status: IpQualitySourceStatus.ipMismatch,
            ),
            IpQualityFailure(
              source: IpQualitySource.ipLocate,
              status: IpQualitySourceStatus.rateLimited,
            ),
          ]),
        ),
      );
      await _loadFlag(tester, 'gb');

      await tester.tap(find.byTooltip('Outbound IP details'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't determine the IP type"), findsOneWidget);
      expect(find.text('Different outbound IP'), findsOneWidget);
      expect(find.text('Rate limited'), findsOneWidget);

      await tester.tap(find.byTooltip('Check again'));
      await tester.pumpAndSettle();

      expect(calls, 1);
    });

    testWidgets('is masked everywhere once hidden', (tester) async {
      _useTallView(tester);
      await tester.pumpWidget(_app(_shown(_residential)));
      await _loadFlag(tester, 'gb');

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

    testWidgets('that failed is told, and can be looked up again', (
      tester,
    ) async {
      final ips = _Ips(const ExitEntry(state: ProbeState.failed));
      await tester.pumpWidget(_exitApp(ips, _shown(_residential)));
      await tester.pumpAndSettle();
      expect(find.text('Check failed'), findsOneWidget);
      expect(find.text('Tap the icon to retry'), findsOneWidget);

      await tester.tap(find.byTooltip('Retry'));
      await tester.pump();
      expect(ips.asked, 1);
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
        ipQualityProvider.overrideWith2((_) => _shown(_residential)()),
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
      container.showRunTime(1, core: CoreStatus.connected);
      await pumpCard(tester);
      final action =
          container.read(setupActionProvider.notifier) as _RecordingSetupAction;

      await tester.tap(startButton());
      expect(action.requests, [false]);
      expect(container.read(isStartProvider), isFalse);
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Start'), findsOneWidget);

      await tester.tap(startButton());
      expect(action.requests, [false, true]);
      expect(container.read(isStartProvider), isTrue);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop'), findsOneWidget);
    });

    testWidgets('a paused run swaps in its own glyph and says so', (
      tester,
    ) async {
      container = containerWith(suspended: true);
      container.showRunTime(1);
      await pumpCard(tester);
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(StatusCard));
      expect(
        find.byTooltip(context.appLocalizations.suspended),
        findsOneWidget,
      );
      expect(find.text(context.appLocalizations.suspended), findsOneWidget);
      expect(find.byGlyph(AppGlyphs.onDemandPaused), findsOneWidget);
    });

    testWidgets('on glass stays a solid fill that adds no pane to capture', (
      tester,
    ) async {
      container = containerWith();
      container.showRunTime(1, core: CoreStatus.connected);
      await pumpCard(tester, glass: true);
      await _loadFlag(tester, 'gb');
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlass), findsNothing);

      var frames = 0;
      var snapshots = 0;
      var panes = 0;
      for (var i = 0; i < 2; i++) {
        await tester.tap(startButton());
        while (tester.binding.hasScheduledFrame) {
          LiquidGlassDebug.lastCapture = null;
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
          final capture = LiquidGlassDebug.lastCapture;
          snapshots += capture?.snapshots ?? 0;
          panes = math.max(panes, capture?.panes.length ?? 0);
        }
      }
      expect(frames, greaterThan(20));
      expect((snapshots: snapshots, panes: panes), (snapshots: 0, panes: 0));
    });

    testWidgets('swells under a press', (tester) async {
      container = containerWith();
      container.showRunTime(1);
      await pumpCard(tester);
      await _loadFlag(tester, 'gb');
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

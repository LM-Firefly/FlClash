import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widget_registry.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/service_status.dart';
import 'package:fl_clash/views/dashboard/widgets/service_status_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/answered_probes.dart';
import '../../helpers/glyph_finders.dart';
import '../../helpers/shown_quality.dart';
import '../../helpers/test_app.dart';
import '../../helpers/host_scaffold.dart';

IpInfo _address(String ip, String country) =>
    IpInfo(ip: ip, countryCode: country);

void main() {
  late FutureOr<List<ServiceItem>> Function(({List<String> names}) params)
  check;

  void answer(
    FutureOr<List<ServiceItem>> Function(({List<String> names}) params) check_,
  ) => check = check_;

  Future<ServiceEntry> checked(ServiceTarget target) async {
    final items = await check((names: [target.id]));
    final found = items.where((item) => item.name == target.id).lastOrNull;
    final state = switch (found?.verdict) {
      null ||
      ServiceProbeStatus.failed ||
      ServiceProbeStatus.timeout => ProbeState.failed,
      _ => ProbeState.found,
    };
    return ServiceEntry(state: state, found: found);
  }

  Widget app({
    FutureOr<IpInfo> Function(({String proxy}) params)? outboundIp,
    bool started = true,
    AppSettingProps settings = const AppSettingProps(),
    double width = 360,
    DashboardDensity density = DashboardDensity.mobile,
    Locale locale = const Locale('en'),
    Widget body = const ServiceStatusCard(),
    IpQuality? ipQuality,
  }) {
    return TestApp(
      locale: locale,
      overrides: [
        viewSizeProvider.overrideWithBuild((_, _) => const Size(400, 800)),
        appSettingProvider.overrideWithBuild((_, _) => settings),
        runTimeProvider.overrideWithBuild((_, _) => started ? 1 : null),
        serviceStatusProvider.overrideWith(() => AnsweredServices(checked)),
        outboundIpProbeProvider.overrideWith(
          () => AnsweredExits((node) async {
            if (outboundIp == null) return Completer<Never>().future;
            try {
              final exit = await outboundIp((proxy: node));
              return ExitEntry(state: ProbeState.found, found: exit);
            } on TimeoutException {
              return const ExitEntry(state: ProbeState.failed);
            }
          }),
        ),
        ipQualityProvider.overrideWith2(
          (_) => ShownQuality(
            ipQuality != null ? foundQuality(ipQuality) : loadingQuality,
          ),
        ),
      ],
      child: HostScaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: density.isDesktop ? 176 : null,
            child: DashboardDensityScope(
              density: density,
              scale: 1,
              child: body,
            ),
          ),
        ),
      ),
    );
  }

  /// A phone card shows the first two enabled services.
  final shownIds = [
    for (final target in ServiceTarget.values.take(2)) target.id,
  ];

  AppSettingProps only(List<ServiceTarget> targets) => AppSettingProps(
    disabledServices: [
      for (final target in ServiceTarget.values)
        if (!targets.contains(target)) target.id,
    ],
  );

  Finder tile(ServiceTarget target) => find.descendant(
    of: find.byType(ServiceStatusCard),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == target.label,
    ),
  );

  test('service status is registered as a dashboard card', () {
    expect(DashboardWidget.serviceStatus.card, isA<ServiceStatusCard>());
  });

  testWidgets('holds the latency with a skeleton until checked', (
    tester,
  ) async {
    final completion = Completer<List<ServiceItem>>();
    answer((_) => completion.future);
    await tester.pumpWidget(app(settings: only([ServiceTarget.google])));
    await tester.pump();
    await tester.pump(commonDuration);
    expect(find.byType(SkeletonText), findsOneWidget);

    completion.complete([
      serviceItem('google', ServiceProbeStatus.available, delay: 123),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonText), findsNothing);
    expect(find.text('123 ms'), findsOneWidget);
    expect(find.text('All available'), findsOneWidget);
  });

  testWidgets('a phone card checks the first two services, and only those', (
    tester,
  ) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available, delay: 45),
      ];
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(asked, unorderedEquals(shownIds));
    for (final target in ServiceTarget.values.take(2)) {
      expect(tile(target), findsOneWidget);
    }
    expect(tile(ServiceTarget.values[2]), findsNothing);
    expect(find.text('45 ms'), findsNWidgets(2));
    expect(find.text(ServiceTarget.google.label), findsNothing);
  });

  testWidgets('a desktop card checks the first four services', (tester) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return const [];
    });
    await tester.pumpWidget(
      app(width: 320, density: DashboardDensity.standard),
    );
    await tester.pumpAndSettle();

    expect(asked.toSet(), {
      for (final target in ServiceTarget.values.take(4)) target.id,
    });
    expect(find.byTooltip('Check all'), findsOneWidget);
    expect(find.text('Check all'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Rect cellOf(WidgetTester tester, ServiceTarget target) => tester.getRect(
    find.descendant(of: tile(target), matching: find.byType(DashboardBlock)),
  );

  double rowWidth(WidgetTester tester) =>
      tester.getSize(find.byType(DashboardCardHeader)).width;

  testWidgets('a lone last service takes the whole row', (tester) async {
    answer((_) => const []);
    final [first, second, third, ...] = ServiceTarget.values;
    await tester.pumpWidget(
      app(
        settings: only([first, second, third]),
        width: 320,
        density: DashboardDensity.standard,
      ),
    );
    await tester.pumpAndSettle();

    expect(cellOf(tester, first).width, lessThan(rowWidth(tester) / 2));
    expect(cellOf(tester, third).width, rowWidth(tester));
  });

  testWidgets('a narrow desktop card stacks two services under a bare title', (
    tester,
  ) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.unsupportedRegion),
      ];
    });
    final [first, second, ...] = ServiceTarget.values;
    await tester.pumpWidget(
      app(
        width: 212,
        density: DashboardDensity.standard,
        body: const ServiceStatusCard(columns: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(asked, unorderedEquals(shownIds));
    expect(cellOf(tester, first).left, cellOf(tester, second).left);
    expect(cellOf(tester, second).top, greaterThan(cellOf(tester, first).top));
    expect(cellOf(tester, first).width, rowWidth(tester));
    expect(find.byTooltip('Check all'), findsNothing);
    expect(find.byType(DashboardChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop card grows a single row of services into tiles', (
    tester,
  ) async {
    answer((_) => const []);
    final [first, second, ...] = ServiceTarget.values;
    await tester.pumpWidget(
      app(
        settings: only([first, second]),
        width: 320,
        density: DashboardDensity.standard,
      ),
    );
    await tester.pumpAndSettle();

    Rect cell(ServiceTarget target) => cellOf(tester, target);
    expect(cell(first).top, cell(second).top);
    expect(cell(first).height, 46 * 2 + 8);
    expect(
      cell(second).right - cell(first).left,
      closeTo(rowWidth(tester), 0.01),
    );
    expect(
      tester
          .getTopLeft(
            find.descendant(of: tile(first), matching: find.byType(Text)),
          )
          .dy,
      greaterThan(cell(first).center.dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the desktop header buttons stay round', (tester) async {
    answer((_) => const []);
    await tester.pumpWidget(
      app(width: 320, density: DashboardDensity.standard),
    );
    await tester.pumpAndSettle();

    final button = tester.getSize(
      find.ancestor(
        of: find.byTooltip('Check all'),
        matching: find.byType(IconButton),
      ),
    );
    expect(button.width, button.height);
  });

  testWidgets('a problem keeps its place and counts in the verdict', (
    tester,
  ) async {
    answer(
      (params) => [
        for (final name in params.names)
          serviceItem(
            name,
            name == 'google'
                ? ServiceProbeStatus.unsupportedRegion
                : ServiceProbeStatus.available,
            delay: 30,
          ),
      ],
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final google = tester.getTopLeft(tile(ServiceTarget.google));
    final github = tester.getTopLeft(tile(ServiceTarget.github));
    expect(google.dx, lessThan(github.dx));
    expect(google.dy, github.dy);
    expect(find.text('Region not supported'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message == 'Google\nRegion not supported',
      ),
      findsOneWidget,
    );
    expect(find.text('1 issue'), findsOneWidget);
    expect(find.text('All available'), findsNothing);
  });

  Future<Finder> openCheckedSheet(
    WidgetTester tester, {
    required FutureOr<IpInfo> Function(({String proxy}) params) outboundIp,
  }) async {
    answer(
      (params) => [
        for (final name in params.names)
          serviceItem(
            name,
            ServiceProbeStatus.available,
            region: 'JP',
            chains: ['HK-01'],
          ),
      ],
    );
    await tester.pumpWidget(app(outboundIp: outboundIp));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Check all'));
    await tester.pumpAndSettle();
    return find.byType(ServiceStatusSheet);
  }

  testWidgets(
    'the sheet shows the flag and the address each node leaves from',
    (tester) async {
      final outboundIps = <String>[];
      final sheet = await openCheckedSheet(
        tester,
        outboundIp: (params) {
          outboundIps.add(params.proxy);
          return _address('203.0.113.7', 'US');
        },
      );

      expect(outboundIps, ['HK-01']);
      expect(
        find.descendant(of: sheet, matching: find.text('203.0.113.7')),
        findsWidgets,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('\u{1F1FA}\u{1F1F8}')),
        findsWidgets,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('HK-01')),
        findsNothing,
      );
    },
  );

  testWidgets('an address in the sheet opens its quality as its next page', (
    tester,
  ) async {
    final sheet = await openCheckedSheet(
      tester,
      outboundIp: (_) => _address('203.0.113.7', 'US'),
    );

    await tester.tap(
      find.descendant(of: sheet, matching: find.text('203.0.113.7')).first,
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(commonDuration * 2);
    final title = find.text('Outbound IP');
    expect(title, findsOneWidget);
    expect(
      find.byType(ServiceStatusSheet, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      Navigator.of(tester.element(title)).widget,
      isA<SheetPagesNavigator>(),
    );

    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ServiceStatusSheet), findsOneWidget);
    expect(title, findsNothing);
  });

  const quality = IpQuality(
    ip: '203.0.113.7',
    type: IpType.residential,
    reports: [
      IpSourceReport(
        source: IpQualitySource.ipApiIs,
        vpn: false,
        proxy: false,
        tor: false,
        abuser: false,
      ),
    ],
    organization: 'Example Broadband',
    asn: 64500,
  );

  for (final loaded in [false, true]) {
    testWidgets(
      'a quality page settles the sheet once at the short sheet height '
      '${loaded ? 'when loaded' : 'while loading'}',
      (tester) async {
        setTestView(tester, const Size(400, 800));
        answer(
          (params) => [
            for (final name in params.names)
              serviceItem(
                name,
                ServiceProbeStatus.available,
                chains: ['HK-01'],
              ),
          ],
        );
        await tester.pumpWidget(
          app(
            outboundIp: (_) => _address('203.0.113.7', 'US'),
            ipQuality: loaded ? quality : null,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ServiceStatusCard));
        await tester.pumpAndSettle();
        final sheet = find.byType(ServiceStatusSheet);
        double height() => tester.getSize(find.byType(PagedSheet)).height;

        await tester.tap(
          find.descendant(of: sheet, matching: find.text('203.0.113.7')).first,
        );
        final heights = <double>[];
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
          heights.add(height());
        }
        for (var i = 1; i < heights.length; i++) {
          expect(heights[i], lessThanOrEqualTo(heights[i - 1]));
        }
        expect(
          tester.getRect(find.byType(PagedSheet)).top,
          moreOrLessEquals(800 * (1 - snapSheetDetents.first)),
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets('the address sheet is as tall loading as loaded', (tester) async {
    setTestView(tester, const Size(600, 2400));
    Future<double> heightOf(IpQuality? ipQuality) async {
      answer(
        (_) => [
          serviceItem(
            'google',
            ServiceProbeStatus.available,
            chains: ['HK-01'],
          ),
        ],
      );
      await tester.pumpWidget(
        app(
          outboundIp: (_) => _address('203.0.113.7', 'US'),
          ipQuality: ipQuality,
          settings: only([ServiceTarget.google]),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ServiceStatusCard));
      await tester.pumpAndSettle();
      await tester.tap(find.text('\u{1F1FA}\u{1F1F8}').first);
      await tester.pump();
      await tester.pump(commonDuration * 2);
      final height = tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Outbound IP'),
                  matching: find.byType(Scaffold),
                )
                .first,
          )
          .height;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      return height;
    }

    final loading = await heightOf(null);
    expect(find.text('Residential'), findsNothing);
    expect(await heightOf(quality), loading);
  });

  testWidgets(
    'a sheet row shows the address its service saw over the node\'s',
    (tester) async {
      final outboundIps = <String>[];
      answer(
        (params) => [
          for (final name in params.names)
            serviceItem(
              name,
              ServiceProbeStatus.available,
              chains: const ['HK-01'],
              region: name == ServiceTarget.claude.id ? 'US' : 'JP',
              ip: name == ServiceTarget.claude.id ? '198.51.100.9' : null,
            ),
        ],
      );
      await tester.pumpWidget(
        app(
          outboundIp: (params) {
            outboundIps.add(params.proxy);
            return _address('203.0.113.7', 'SG');
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ServiceStatusCard));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Check all'));
      await tester.pumpAndSettle();
      final sheet = find.byType(ServiceStatusSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));

      expect(inSheet('198.51.100.9'), findsOneWidget);
      expect(inSheet('\u{1F1FA}\u{1F1F8}'), findsOneWidget);
      expect(inSheet('203.0.113.7'), findsWidgets);
      expect(outboundIps, ['HK-01']);
    },
  );

  testWidgets('a sheet row falls back to the node without an address', (
    tester,
  ) async {
    final sheet = await openCheckedSheet(
      tester,
      outboundIp: (_) => throw TimeoutException('no answer'),
    );

    expect(
      find.descendant(of: sheet, matching: find.text('HK-01')),
      findsWidgets,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('\u{1F1EF}\u{1F1F5}')),
      findsWidgets,
    );
  });

  testWidgets('tapping the card lists every service in a sheet', (
    tester,
  ) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available, delay: 30),
      ];
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();

    expect(find.byType(ServiceStatusSheet), findsOneWidget);
    expect(asked, unorderedEquals(shownIds));
    expect(find.text('Not checked'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(ServiceStatusSheet),
        matching: find.text(ServiceTarget.github.label),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ServiceStatusSheet),
        matching: find.text('30 ms'),
      ),
      findsNWidgets(shownIds.length),
    );
    expect(
      find.text(DateTime.fromMillisecondsSinceEpoch(1700000000000).showTime),
      findsNothing,
    );
    final list = tester.widget<SliverPrismList>(
      find.descendant(
        of: find.byType(ServiceStatusSheet),
        matching: find.byType(SliverPrismList),
      ),
    );
    expect(list.itemCount, ServiceTarget.values.length);
    for (final tooltip in ['Check all', 'Manage services']) {
      expect(
        find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(TonalButtonGroup),
          ),
        ),
        findsOneWidget,
      );
    }
  });

  Finder checkAllButton() => find.ancestor(
    of: find.byTooltip('Check all'),
    matching: find.byType(IconButton),
  );

  testWidgets('the sheet checks every service, each on its own', (
    tester,
  ) async {
    final asked = <List<String>>[];
    final sweep = Completer<void>();
    answer((params) async {
      asked.add(params.names);
      if (asked.length > shownIds.length) await sweep.future;
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available, delay: 30),
      ];
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();
    expect(asked.expand((names) => names), unorderedEquals(shownIds));

    await tester.tap(checkAllButton());
    await tester.pump(Duration.zero);
    expect(asked.skip(shownIds.length), [
      for (final target in ServiceTarget.values) [target.id],
    ]);
    expect(tester.widget<IconButton>(checkAllButton()).onPressed, isNull);

    sweep.complete();
    await tester.pumpAndSettle();
    expect(asked, hasLength(ServiceTarget.values.length + shownIds.length));
    expect(find.text('Not checked'), findsNothing);
    expect(tester.widget<IconButton>(checkAllButton()).onPressed, isNotNull);
  });

  testWidgets('tapping a sheet row checks its service again', (tester) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available, delay: 30),
      ];
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(ServiceStatusSheet),
        matching: find.text(ServiceTarget.chatgpt.label),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ServiceStatusSheet), findsOneWidget);
    expect(asked.skip(shownIds.length), [ServiceTarget.chatgpt.id]);
  });
  testWidgets('a row keeps its height through a check', (tester) async {
    final claude = Completer<void>();
    answer((params) async {
      if (params.names.contains('claude')) await claude.future;
      return [
        for (final name in params.names)
          serviceItem(
            name,
            ServiceProbeStatus.available,
            delay: 30,
            chains: const ['Node A'],
          ),
      ];
    });
    await tester.pumpWidget(
      app(
        outboundIp: (_) => _address('203.0.113.7', 'US'),
        settings: only(ServiceTarget.values.take(5).toList()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();

    final row = find.widgetWithText(ListRow, ServiceTarget.claude.label);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final unchecked = tester.getSize(row).height;
    await tester.tap(
      find.descendant(of: row, matching: find.text(ServiceTarget.claude.label)),
    );
    await tester.pump();
    expect(tester.getSize(row).height, unchecked);

    claude.complete();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: row, matching: find.text('203.0.113.7')),
      findsOne,
    );
    expect(tester.getSize(row).height, unchecked);
  });

  testWidgets('the sheet still offers checks while the proxy is off', (
    tester,
  ) async {
    answer((params) => const []);
    await tester.pumpWidget(app(started: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();

    final rows = tester.widgetList<DecorationListItem>(
      find.descendant(
        of: find.byType(ServiceStatusSheet),
        matching: find.byType(DecorationListItem),
      ),
    );
    expect(rows, isNotEmpty);
    expect(rows.every((row) => row.onPressed != null), isTrue);
    expect(tester.widget<IconButton>(checkAllButton()).onPressed, isNotNull);
  });

  AppSettingProps settingsOf(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(ServiceStatusCard)),
  ).read(appSettingProvider);

  Future<void> openManage(WidgetTester tester) async {
    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage services'));
    await tester.pumpAndSettle();
  }

  Finder switchOf(ServiceTarget target) => find.descendant(
    of: find.widgetWithText(DecorationListItem, target.label),
    matching: find.byType(Switch),
  );

  testWidgets('the tile and the sheet follow the saved order', (tester) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available),
      ];
    });
    await tester.pumpWidget(
      app(
        settings: const AppSettingProps(
          serviceOrder: ['claude', 'google'],
          disabledServices: ['github'],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(asked, ['claude', 'google']);
    expect(
      tester.getCenter(tile(ServiceTarget.claude)).dx,
      lessThan(tester.getCenter(tile(ServiceTarget.google)).dx),
    );

    await tester.tap(find.byType(ServiceStatusCard));
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(ServiceStatusSheet),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Text &&
                  ServiceTarget.values.any(
                    (target) => target.label == widget.data,
                  ),
            ),
          ),
        )
        .map((text) => text.data)
        .take(3);
    expect(labels, ['Claude', 'Google', 'YouTube']);
    expect(find.text(ServiceTarget.github.label), findsNothing);
  });

  testWidgets('services are turned off from a page pushed inside the sheet', (
    tester,
  ) async {
    answer((params) => const []);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openManage(tester);

    expect(find.text('Manage services'), findsOneWidget);
    expect(find.byType(ServiceStatusSheet), findsNothing);
    await tester.tap(switchOf(ServiceTarget.youtube));
    await tester.pumpAndSettle();
    expect(settingsOf(tester).disabledServices, ['youtube']);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(ServiceStatusSheet), findsOneWidget);
    expect(find.text(ServiceTarget.youtube.label), findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ServiceStatusSheet), findsNothing);
    expect(find.byType(ServiceStatusCard), findsOneWidget);
  });

  testWidgets('the manage page marks the services the card shows', (
    tester,
  ) async {
    answer((params) => const []);
    await tester.pumpWidget(
      app(settings: const AppSettingProps(disabledServices: ['github'])),
    );
    await tester.pumpAndSettle();
    await openManage(tester);

    Finder marked(ServiceTarget target) => find.descendant(
      of: find.widgetWithText(DecorationListItem, target.label),
      matching: find.text('Shown on the dashboard'),
    );
    for (final target in [ServiceTarget.google, ServiceTarget.youtube]) {
      expect(marked(target), findsOneWidget, reason: target.label);
    }
    for (final target in [
      ServiceTarget.github,
      ServiceTarget.chatgpt,
      ServiceTarget.claude,
    ]) {
      expect(marked(target), findsNothing, reason: target.label);
    }
  });

  testWidgets('the manage page follows the card as its columns change', (
    tester,
  ) async {
    answer((params) => const []);
    final columns = ValueNotifier(2);
    addTearDown(columns.dispose);
    await tester.pumpWidget(
      app(
        width: 320,
        density: DashboardDensity.standard,
        body: ValueListenableBuilder(
          valueListenable: columns,
          builder: (_, columns, _) => ServiceStatusCard(columns: columns),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Service status'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage services'));
    await tester.pumpAndSettle();
    final marked = find.text('Shown on the dashboard');
    expect(marked, findsNWidgets(4));

    columns.value = 1;
    await tester.pumpAndSettle();
    expect(marked, findsNWidgets(2));
  });

  testWidgets('the last enabled service cannot be turned off', (tester) async {
    answer((params) => const []);
    await tester.pumpWidget(
      app(
        settings: AppSettingProps(
          disabledServices: [
            for (final target in ServiceTarget.values)
              if (target != ServiceTarget.google) target.id,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openManage(tester);

    expect(
      tester.widget<Switch>(switchOf(ServiceTarget.google)).onChanged,
      isNull,
    );
    expect(
      tester.widget<Switch>(switchOf(ServiceTarget.github)).onChanged,
      isNotNull,
    );
  });

  testWidgets('long pressing a service in the manage page drags it', (
    tester,
  ) async {
    answer((params) => const []);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openManage(tester);

    expect(find.byGlyph(Glyphs.dragHandle), findsNothing);
    final row = find.widgetWithText(
      DecorationListItem,
      ServiceTarget.google.label,
    );
    final rowHeight = tester.getSize(row).height;
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.descendant(
          of: row,
          matching: find.text(ServiceTarget.google.label),
        ),
      ),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var step = 0; step < 4; step++) {
      await gesture.moveBy(Offset(0, rowHeight * 0.3));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(settingsOf(tester).serviceOrder.take(2), ['github', 'google']);
  });

  testWidgets('a turned off service leaves the tiles to the next one', (
    tester,
  ) async {
    final asked = <String>[];
    answer((params) {
      asked.addAll(params.names);
      return [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.available),
      ];
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(asked, unorderedEquals(shownIds));

    ProviderScope.containerOf(
      tester.element(find.byType(ServiceStatusCard)),
    ).read(appSettingProvider.notifier).value = const AppSettingProps(
      disabledServices: ['google'],
    );
    await tester.pumpAndSettle();

    expect(tile(ServiceTarget.google), findsNothing);
    expect(asked.skip(2), [ServiceTarget.values[2].id]);
  });

  testWidgets('an unexpected error shows the check as failed', (tester) async {
    answer(
      (params) => [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.failed),
      ],
    );
    await tester.pumpWidget(app(settings: only([ServiceTarget.google])));
    await tester.pumpAndSettle();
    expect(find.text('Check failed'), findsOneWidget);
  });

  testWidgets('a check without a node keeps the status in place', (
    tester,
  ) async {
    final completion = Completer<List<ServiceItem>>();
    answer((_) => completion.future);
    await tester.pumpWidget(app(settings: only([ServiceTarget.google])));
    await tester.pump();
    await tester.pump(commonDuration);
    final checking = tester.getCenter(find.byType(SkeletonText)).dy;

    completion.complete([serviceItem('google', ServiceProbeStatus.failed)]);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Check failed')).dy, checking);
  });

  testWidgets('leaving the dashboard releases the shown services', (
    tester,
  ) async {
    answer((params) => const []);
    await tester.pumpWidget(app(settings: only([ServiceTarget.google])));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ServiceStatusCard)),
    );
    final services =
        container.read(serviceStatusProvider.notifier) as AnsweredServices;
    expect(services.watched, {ServiceTarget.google});

    await tester.pumpWidget(app(body: const SizedBox.shrink()));
    await tester.pump();
    expect(services.watched, isEmpty);
  });

  testWidgets('fits its card at narrow and wide sizes in every locale', (
    tester,
  ) async {
    answer(
      (params) => [
        for (final name in params.names)
          serviceItem(name, ServiceProbeStatus.unsupportedRegion, delay: 1234),
      ],
    );
    for (final locale in [
      const Locale('en'),
      const Locale('zh', 'CN'),
      const Locale('ja'),
      const Locale('ru'),
    ]) {
      for (final (width, density) in [
        (288.0, DashboardDensity.mobile),
        (552.0, DashboardDensity.mobile),
        (252.0, DashboardDensity.compact),
        (290.0, DashboardDensity.standard),
      ]) {
        await tester.pumpWidget(
          app(width: width, density: density, locale: locale),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$locale at $width');
      }
    }
  });
}

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/throttled_count.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/switched_page.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

TrackerInfo _connection(
  int index, {
  required String network,
  int download = 0,
}) {
  return trackerOf({
    'id': index,
    'start': DateTime.utc(
      2026,
    ).add(Duration(seconds: index)).millisecondsSinceEpoch,
    'network': network,
    'sourceIp': '127.0.0.1',
    'sourcePort': 50000,
    'destinationPort': 443,
    'host': 'host-$index.test',
    'inboundType': 'mixed',
    'chains': const ['Proxy'],
    'rule': 'MATCH',
    'upload': 0,
    'download': download,
  });
}

TrackerInfo _request(int id, String host, int download) {
  return TrackerInfo(
    id: id,
    download: download,
    start: DateTime.utc(2026),
    metadata: Metadata(network: 'tcp', host: host, destinationPort: '443'),
    chains: const ['DIRECT'],
    rule: 'MATCH',
    rulePayload: '',
  );
}

DnsQuery _query(String domain) => DnsQuery(
  domain: domain,
  type: 'A',
  upstream: '',
  answers: const ['1.1.1.1'],
  rcode: 'NOERROR',
  time: DateTime.utc(2026),
);

void main() {
  late ProviderContainer container;
  late PageTabs tabs;
  late ValueNotifier<double> cardWidth;

  setUp(() {
    cardWidth = ValueNotifier(960);
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
      ],
    );
    globalState.container = container;
    tabs = PageTabs();
  });

  tearDown(() => container.dispose());

  Future<void> pumpTable(WidgetTester tester) async {
    const size = Size(1000, 700);
    container.read(viewSizeProvider.notifier).value = size;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: ValueListenableBuilder(
              valueListenable: cardWidth,
              builder: (_, width, child) =>
                  SizedBox(width: width, height: 600, child: child),
              child: DashboardDensityScope(
                density: DashboardDensity.standard,
                scale: 1,
                child: tabs.wrap(const ConnectionsTableCard()),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a hidden requests table builds nothing and returns with the '
      'latest', (tester) async {
    await pumpTable(tester);
    await tester.tap(find.text('Recent requests'));
    await tester.pump(const Duration(milliseconds: 400));
    final count = container.read(requestCountProvider.notifier);
    final requests = container.read(requestsProvider.notifier);

    tabs.shown.value = false;
    await tester.pump();
    final hidden = await rebuildsDuring(() async {
      for (var id = 4; id < 8; id++) {
        requests.addRequests([_request(id, 'late-$id.test', 5)]);
        count.value = id;
        await tester.pump(const Duration(milliseconds: 400));
      }
    });
    expect(hidden[ConnectionsTableCard], isNull);
    expect(hidden[ThrottledCount], isNull);

    tabs.shown.value = true;
    await tester.pump();
    expect(find.textContaining('late-7.test'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final feed in [DashboardFeed.requests, DashboardFeed.dns]) {
    testWidgets('a ${feed.name} table that missed nothing keeps its rows as '
        'the page returns', (tester) async {
      container.read(requestsProvider.notifier).addRequests([
        _request(1, 'kept.test', 5),
      ]);
      container.read(dnsQueriesProvider.notifier).addQueries([
        _query('kept.test'),
      ]);
      await pumpTable(tester);
      await tester.tap(find.text(feed.label));
      await tester.pump(const Duration(milliseconds: 400));
      final row = find.descendant(
        of: find.byType(PrismListView),
        matching: find.byType(TableCells),
      );
      final built = tester.widget(row);
      tabs.shown.value = false;
      await tester.pump();

      tabs.switching.value = true;
      tabs.shown.value = true;
      await tester.pump();
      expect(tester.widget(row), same(built));
      expect(find.textContaining('kept.test'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('a table picked while the page moves shows its latest once the '
      'page is still', (tester) async {
    await pumpTable(tester);
    await tester.tap(find.text('Recent requests'));
    await tester.pump(const Duration(milliseconds: 400));
    final requests = container.read(requestsProvider.notifier);
    final queries = container.read(dnsQueriesProvider.notifier);

    tabs.switching.value = true;
    requests.addRequests([_request(1, 'held.test', 5)]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(DashboardFeed.dns.label));
    await tester.pump();
    queries.addQueries([_query('picked.test')]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.textContaining('picked.test', findRichText: true),
      findsNothing,
    );

    tabs.switching.value = false;
    await tester.pump();
    await tester.pump();
    expect(
      find.textContaining('picked.test', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('held.test'), findsNothing);

    await tester.tap(find.text('Recent requests'));
    await tester.pump();
    expect(find.textContaining('held.test'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a table first shown while the page moves counts what is open', (
    tester,
  ) async {
    container
        .read(connectionBookProvider)
        .apply(
          ConnectionsChanged(
            ConnectionDelta(
              opened: [
                for (var id = 1; id < 4; id++) _connection(id, network: 'tcp'),
              ],
            ),
          ),
        );
    tabs.switching.value = true;
    await pumpTable(tester);

    expect(find.text('3'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a dragged column edge moves the rows without building them', (
    tester,
  ) async {
    container.read(requestsProvider.notifier).addRequests([
      for (var id = 1; id < 6; id++) _request(id, 'host-$id.test', id),
    ]);
    await pumpTable(tester);
    await tester.tap(find.text('Recent requests'));
    await tester.pump(const Duration(milliseconds: 400));
    final rule = find.text('MATCH', findRichText: true).last;
    final before = tester.getTopLeft(rule).dx;
    final edge = find.byWidgetPredicate(
      (widget) =>
          widget is MouseRegion &&
          widget.cursor == SystemMouseCursors.resizeColumn,
    );
    final gesture = await tester.startGesture(
      tester.getCenter(edge.at(2)),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(4, 0));
    await tester.pump();

    final rebuilds = await rebuildsDuring(() async {
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
      }
    });
    expect(rebuilds[TableCells], isNull);
    expect(rebuilds[MemoBuilder], isNull);
    expect(tester.getTopLeft(rule).dx, greaterThan(before + 45));

    await gesture.up();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('built rows take and drop columns as the card crosses the '
      'widths that show them', (tester) async {
    container
        .read(connectionBookProvider)
        .apply(
          ConnectionsChanged(
            ConnectionDelta(
              opened: [
                for (var id = 1; id < 4; id++) _connection(id, network: 'tcp'),
              ],
            ),
          ),
        );
    await pumpTable(tester);
    final rows = find.descendant(
      of: find.byType(PrismListView),
      matching: find.byType(TableCells),
    );
    final head = find.descendant(
      of: find.byType(TableColumnResizer),
      matching: find.byType(TableCells),
    );
    List<Rect> cellsOf(Finder row) => [
      for (final cell
          in find
              .descendant(of: row, matching: find.byType(LayoutId))
              .evaluate())
        tester.getRect(find.byWidget(cell.widget)),
    ];
    final built = rows.evaluate().toList();
    expect(built, hasLength(3));

    for (final (width, columns, source) in [
      (960.0, 8, 160.0),
      (800.0, 7, 140.0),
      (560.0, 5, 140.0),
      (800.0, 7, 140.0),
      (560.0, 5, 140.0),
      (960.0, 8, 160.0),
    ]) {
      cardWidth.value = width;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(rows.evaluate(), built);

      final table = tester.getRect(head);
      final heads = cellsOf(head);
      expect(heads, hasLength(columns));
      expect(heads.first.width, source);
      for (var row = 0; row < built.length; row++) {
        final cells = cellsOf(rows.at(row));
        expect(cells, hasLength(columns));
        var edge = table.left;
        for (final (index, cell) in cells.indexed) {
          expect(cell.left, moreOrLessEquals(edge));
          expect(cell.width, moreOrLessEquals(heads[index].width));
          edge = cell.right;
        }
        expect(edge, moreOrLessEquals(table.right));
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the connections are read once the page is still, not while it '
      'moves', (tester) async {
    await pumpTable(tester);
    container
        .read(connectionBookProvider)
        .apply(
          ConnectionsChanged(
            ConnectionDelta(opened: [_connection(2, network: 'udp')]),
          ),
        );
    final log = container.read(requestsProvider);

    tabs.switching.value = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(requestsProvider), same(log));

    tabs.switching.value = false;
    await tester.pump();
    await tester.pump();
    expect(container.read(requestsProvider), isNot(same(log)));
    expect(
      find.textContaining('host-2.test', findRichText: true),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}

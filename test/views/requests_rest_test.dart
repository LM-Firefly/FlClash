import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/views/connection/requests_connections.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fed_connection_book.dart';
import '../helpers/switched_page.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

TrackerInfo _tracker(int id, String host) => TrackerInfo(
  id: id,
  start: DateTime.utc(2026),
  metadata: Metadata(network: 'tcp', host: host, destinationPort: '443'),
  chains: const ['Proxy'],
  rule: 'MATCH',
  rulePayload: '',
);

DnsQuery _query(String domain) => DnsQuery(
  domain: domain,
  type: 'A',
  upstream: '',
  answers: const ['1.1.1.1'],
  rcode: 'NOERROR',
  time: DateTime.utc(2026),
);

void main() {
  testWidgets('the open connections are read once the page is still, not while '
      'it moves', (tester) async {
    const size = Size(600, 1000);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var reads = 0;
    final book = FedConnectionBook()
      ..feed = () {
        reads++;
        return [_tracker(reads, 'read-$reads.test')];
      };
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        connectionBookProvider.overrideWithValue(book),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    final tabs = PageTabs();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: tabs.wrap(const RequestsView())),
      ),
    );
    await tester.pump();
    await tester.pump();

    tabs.switching.value = true;
    final before = reads;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(reads, before);

    tabs.switching.value = false;
    await tester.pump();
    await tester.pump();
    expect(reads, before + 1);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.textContaining('read-${before + 1}.test', findRichText: true),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  for (final (segment, entry, land, shown)
      in <
        (
          String,
          RequestsEntry,
          void Function(ProviderContainer, String),
          Iterable<String> Function(WidgetTester),
        )
      >[
        (
          'connections',
          RequestsEntry.recentConnections,
          (container, host) {
            final log = container.read(requestsProvider);
            container.read(requestsProvider.notifier).addRequests([
              _tracker(log.length + 1, host),
            ]);
          },
          (tester) {
            final rows = tester
                .widget<ConnectionsSegmentList>(
                  find.byType(ConnectionsSegmentList),
                )
                .controller
                .rows;
            return [
              for (var id = 1; id <= rows.countOf(ConnectionStatus.all); id++)
                rows.heldInfoOf(id)!.metadata.host,
            ];
          },
        ),
        (
          'DNS',
          RequestsEntry.dns,
          (container, domain) => container
              .read(dnsQueriesProvider.notifier)
              .addQueries([_query(domain)]),
          (tester) => tester
              .widget<DnsQueryList>(find.byType(DnsQueryList))
              .feed
              .items
              .map((query) => query.domain),
        ),
      ]) {
    group('the $segment list', () {
      late ProviderContainer container;
      late PageTabs tabs;

      Future<void> pump(WidgetTester tester) async {
        const size = Size(600, 1000);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        container = ProviderContainer(
          overrides: [profilesProvider.overrideWith(TestProfiles.new)],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        container.read(viewSizeProvider.notifier).value = size;
        tabs = PageTabs();
        land(container, 'first.test');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: TestApp(child: tabs.wrap(RequestsView(entry: entry))),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      testWidgets('takes what it missed once the page that is back is still', (
        tester,
      ) async {
        await pump(tester);
        tabs.shown.value = false;
        await tester.pump();
        land(container, 'away.test');
        await tester.pump(const Duration(milliseconds: 400));

        tabs.switching.value = true;
        tabs.shown.value = true;
        await tester.pump();
        land(container, 'moving.test');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(shown(tester), ['first.test']);

        tabs.switching.value = false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(shown(tester), ['first.test', 'away.test', 'moving.test']);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      });

      testWidgets('drops a refresh due as its page goes', (tester) async {
        await pump(tester);
        land(container, 'due.test');
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      });
    });
  }
}

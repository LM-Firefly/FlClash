import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/preferences.dart';
import '../helpers/record_host.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _ThrowingProxyGroupsDto extends ProxyGroupsDto {
  const _ThrowingProxyGroupsDto();

  @override
  List<GroupInfo> get groups => throw const FormatException('bad groups dto');
}

ProxyGroupsDto _proxyListing(String name) => ProxyGroupsDto(
  order: [name],
  groups: [
    GroupInfo(
      name: name,
      type: 'Selector',
      now: 'node',
      all: const ['node'],
      testUrl: '',
      hidden: false,
      icon: '',
    ),
  ],
  nodes: const [NodeInfo(name: 'node', type: 'ss')],
);

class _ToldNotices extends RunNotices {
  _ToldNotices(this._before);

  final List<RunNotice> _before;

  @override
  List<RunNotice> build() => _before;

  void tell(RunNotice notice) => state = [...state, notice];
}

class _RecordingProxiesAction extends ProxiesAction {
  final delays = <Delay>[];
  int groupUpdates = 0;

  @override
  void setDelays(Iterable<Delay> values) => delays.addAll(values);

  @override
  Future<void> updateGroups() async => groupUpdates++;
}

class _Feeds {
  final dns =
      StreamController<({List<DnsQuery> entries, int dropped})>.broadcast();
  final events = StreamController<List<CoreEventDto>>.broadcast();
  final connections = StreamController<ConnectionUpdate>.broadcast();
  final proxies = StreamController<ProxyUpdate>.broadcast();
  final logs = StreamController<List<LogEntry>>.broadcast();

  Future<void> close() => Future.wait([
    dns.close(),
    events.close(),
    connections.close(),
    proxies.close(),
    logs.close(),
  ]);
}

typedef _Harness = ({CoreMocks mocks, _Feeds feeds});

/// Of a phone, where the app itself keeps what the Core tells.
_Harness _harness() {
  RecordHost();
  final mocks = coreMocks();
  when(() => mocks.backend.hosting).thenReturn(androidHosting);
  final feeds = _Feeds();
  addTearDown(feeds.close);
  stubSilentFeeds(mocks.api);
  when(() => mocks.api.watchDns()).thenAnswer((_) => feeds.dns.stream);
  when(
    () => mocks.api.watchEvents(delays: true),
  ).thenAnswer((_) => feeds.events.stream);
  when(
    () => mocks.api.watchConnections(
      maxBatchMs: any(named: 'maxBatchMs'),
      counters: any(named: 'counters'),
    ),
  ).thenAnswer((_) => feeds.connections.stream);
  when(() => mocks.api.watchProxies()).thenAnswer((_) => feeds.proxies.stream);
  when(() => mocks.api.watchLogs()).thenAnswer((_) => feeds.logs.stream);
  when(() => mocks.api.providers()).thenAnswer((_) async => const []);
  return (mocks: mocks, feeds: feeds);
}

TrackerInfo _connection(
  int id, {
  int upload = 0,
  int download = 0,
  String? host,
}) => trackerOf({
  'id': id,
  'start': 1,
  'network': 'tcp',
  'sourceIp': '10.0.0.1',
  'sourcePort': 5000 + id,
  'destinationPort': 443,
  'host': host ?? 'host$id.test',
  'inboundType': 'http',
  'chains': const ['DIRECT'],
  'rule': 'MATCH',
  'upload': upload,
  'download': download,
});

Future<ProviderContainer> _pumpCoreManager(
  WidgetTester tester,
  CoreController core, {
  List<Override> overrides = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      coreHandlerProvider.overrideWithValue(core),
      runStateProvider.overrideWith(ShownRun.new),
      usageActionProvider.overrideWith(_CountingUsageAction.new),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: HostApp(
        navigatorKey: globalState.navigatorKey,
        builder: (context, child) {
          globalState.measure = Measure.of(context, 1);
          return BannerHost(stacked: false, topInset: 0, child: child!);
        },
        home: const CoreManager(child: SizedBox()),
      ),
    ),
  );
  return container;
}

class _CountingUsageAction extends UsageAction {
  var collects = 0;

  @override
  Future<void> collect() async => collects++;
}

Future<ProviderContainer> _pumpConnected(
  WidgetTester tester,
  _Harness harness, {
  List<Override> overrides = const [],
}) async {
  final container = await _pumpCoreManager(
    tester,
    harness.mocks.controller,
    overrides: overrides,
  );
  container.shownRun.showCore(CoreStatus.connected);
  await tester.pump();
  return container;
}

void main() {
  late Directory profileSwitchTempDir;

  setUpAll(() async {
    registerFallbackValue(LogLevel.info);
    loadAppLocalizations(const Locale('en'));
    await mockPreferences();
    profileSwitchTempDir = Directory.systemTemp.createTempSync(
      'core_manager_test',
    );
    await useAppPaths(profileSwitchTempDir);
  });

  tearDownAll(() {
    try {
      profileSwitchTempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  final tunnel = TunnelHosting(FakeTunnelHost());
  for (final hosting in [const ChildProcessHosting(), androidHosting, tunnel]) {
    final own = hosting != tunnel;
    testWidgets('the app asks for usage of $hosting as it comes to the screen'
        '${own ? '' : ' and as the switch closes'}', (tester) async {
      final container = await _pumpConnected(
        tester,
        _harness(),
        overrides: [coreHostingProvider.overrideWithValue(hosting)],
      );
      final usage =
          container.read(usageActionProvider.notifier) as _CountingUsageAction;
      expect(usage.collects, 1);
      await tester.pump(const Duration(minutes: 5));
      expect(usage.collects, 1);

      container.read(appVisibleProvider.notifier).shown = false;
      await tester.pump(const Duration(minutes: 20));
      container.shownRun.showCore(CoreStatus.connecting);
      await tester.pump();
      container.shownRun.showCore(CoreStatus.connected);
      await tester.pump(const Duration(minutes: 2));
      expect(usage.collects, 1);

      container.read(appVisibleProvider.notifier).shown = true;
      await tester.pump();
      expect(usage.collects, 2);

      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(trafficStatistics: false));
      await tester.pump();
      expect(usage.collects, own ? 2 : 3);
      await tester.pump(const Duration(minutes: 5));
      expect(usage.collects, own ? 2 : 3);

      container.shownRun.showCore(CoreStatus.connecting);
      await tester.pump();
      container.shownRun.showCore(CoreStatus.connected);
      await tester.pump();
      expect(usage.collects, own ? 2 : 4);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('disconnect releases the open book and keeps closed history', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    const count = 20000;
    harness.feeds.connections.add(
      ConnectionsReset(
        ConnectionSnapshot([
          for (var id = 1; id <= count; id++) _connection(id, download: id),
        ]),
      ),
    );
    await tester.pump();
    final book = container.read(connectionBookProvider);
    expect(book.count, count);
    expect(container.read(requestsProvider).activeCount, count);
    book.demand.acquire();

    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump();

    final log = container.read(requestsProvider);
    expect(log.activeCount, 0);
    expect(log.length, maxRequestsLength);
    expect(log[count]!.closedAt, isNotNull);
    expect(log[count]!.download, count);
    expect(container.read(requestCountProvider), count);
    expect(book.count, 0);
    expect(container.read(connectionBookProvider).demand.wanted, isTrue);
    book.demand.release();

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Core connected again starts the requests and DNS queries '
      'over, so the ids it numbers from 1 again meet no earlier ones', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    DnsQuery query(String domain) => dnsQueryOf({
      'domain': domain,
      'type': 'A',
      'initiator': 'user',
      'upstream': '',
      'cached': false,
      'answers': const ['1.1.1.1'],
      'rcode': '',
      'error': '',
      'delay': 3,
      'time': 1,
    });
    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1), _connection(2)])),
    );
    harness.feeds.dns.add((entries: [query('before.test')], dropped: 0));
    await tester.pump();
    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump();
    expect(container.read(requestsProvider)[1]!.isActive, isFalse);

    container.shownRun.showCore(CoreStatus.connected);
    await tester.pump();
    harness.feeds.connections.add(
      ConnectionsChanged(
        ConnectionDelta(opened: [_connection(1, host: 'after.test')]),
      ),
    );
    harness.feeds.dns.add((entries: [query('after.test')], dropped: 0));
    await tester.pump();

    final log = container.read(requestsProvider);
    expect(log.list.map((request) => request.metadata.host), ['after.test']);
    expect(log[1]!.isActive, isTrue);
    expect(
      container.read(dnsQueriesProvider).list.map((query) => query.domain),
      ['after.test'],
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a notice is shown once, and one from before the app not at all',
    (tester) async {
      RunNotice notice(int id, NoticeKind kind, Object? detail) =>
          RunNotice(id: id, kind: kind, text: '', detail: detail);
      const denied = {'code': 'not_authorized'};
      final told = _ToldNotices([notice(1, NoticeKind.tunFailed, denied)]);
      final container = await _pumpCoreManager(
        tester,
        _harness().mocks.controller,
        overrides: [runNoticesProvider.overrideWith(() => told)],
      );
      final banner = find.text(currentAppLocalizations.tunAuthorizationFailed);
      await tester.pump(const Duration(seconds: 1));
      expect(banner, findsNothing);

      told.tell(notice(2, NoticeKind.tunFailed, denied));
      await tester.pump(const Duration(seconds: 1));
      expect(banner, findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);

      final port = container.read(patchClashConfigProvider).mixedPort;
      told.tell(notice(3, NoticeKind.portRefused, 70000));
      await tester.pump(const Duration(seconds: 1));
      expect(banner, findsNothing);
      final reset = currentAppLocalizations.mixedPortReset(70000, port);
      expect(find.text(reset), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('what a run of the system did is kept while the app was away '
      'from it, and not for the next run', (tester) async {
    final harness = _harness();
    when(() => harness.mocks.backend.hosting).thenReturn(androidHosting);
    const run = {'running': true, 'started_at': 7};
    final container = await _pumpCoreManager(tester, harness.mocks.controller);
    container.shownRun.showCore(CoreStatus.connected, run);
    await tester.pump();
    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1)])),
    );
    await tester.pump();
    container.shownRun.showCore(CoreStatus.disconnected, run);
    await tester.pump();
    expect(container.read(requestsProvider).activeCount, 1);
    container.shownRun.showCore(CoreStatus.connected, run);
    await tester.pump();
    expect(container.read(requestsProvider).activeCount, 1);

    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump();
    expect(container.read(requestsProvider).activeCount, 0);
    container.shownRun.showCore(CoreStatus.connected, {
      ...run,
      'started_at': 8,
    });
    await tester.pump();
    expect(container.read(requestsProvider).length, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the streams open on connect and close when it is lost, but for '
      'the groups, which the host then lists', (tester) async {
    final harness = _harness();
    final feeds = harness.feeds;
    final container = await _pumpCoreManager(tester, harness.mocks.controller);
    await tester.pump();

    expect(feeds.dns.hasListener, isFalse);
    expect(feeds.events.hasListener, isFalse);
    expect(feeds.connections.hasListener, isFalse);
    expect(feeds.proxies.hasListener, isFalse);

    container.shownRun.showCore(CoreStatus.connected);
    await tester.pump();

    expect(feeds.dns.hasListener, isTrue);
    expect(feeds.events.hasListener, isTrue);
    expect(feeds.connections.hasListener, isTrue);
    expect(feeds.proxies.hasListener, isTrue);

    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump();

    expect(feeds.dns.hasListener, isFalse);
    expect(feeds.events.hasListener, isFalse);
    expect(feeds.connections.hasListener, isFalse);
    expect(feeds.proxies.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the log stream follows the openLogs setting', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);

    expect(harness.feeds.logs.hasListener, isFalse);
    verifyNever(() => harness.mocks.api.watchLogs());

    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pump();

    expect(harness.feeds.logs.hasListener, isTrue);
    verify(() => harness.mocks.api.watchLogs()).called(1);

    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: false));
    await tester.pump();

    expect(harness.feeds.logs.hasListener, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the log stream waits for the core and is restored on '
      'every connection', (tester) async {
    final harness = _harness();
    final container = await _pumpCoreManager(tester, harness.mocks.controller);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pump();

    verifyNever(() => harness.mocks.api.watchLogs());

    container.shownRun.showCore(CoreStatus.connected);
    await tester.pump();

    verify(() => harness.mocks.api.watchLogs()).called(1);
    expect(harness.feeds.logs.hasListener, isTrue);

    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump();
    container.shownRun.showCore(CoreStatus.connecting);
    await tester.pump();

    verifyNever(() => harness.mocks.api.watchLogs());
    expect(harness.feeds.logs.hasListener, isFalse);

    container.shownRun.showCore(CoreStatus.connected);
    await tester.pump();

    verify(() => harness.mocks.api.watchLogs()).called(1);
    expect(harness.feeds.logs.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('core logs are recorded for the logs view', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pump();

    harness.feeds.logs.add(const [
      LogEntry(level: 'info', time: 1, text: 'hello'),
    ]);
    await tester.pump();

    expect(
      container.read(logsProvider).list.map((log) => log.payload),
      contains('hello'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('one log batch publishes its capped tail once', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pump();
    container.read(logsProvider.notifier).value = FixedList(3);
    final batches = <List<String>>[];
    container.listen(logsProvider, (_, logs) {
      batches.add([for (final log in logs.list) log.payload]);
    });

    harness.feeds.logs
      ..add(const [])
      ..add([
        for (var i = 1; i <= 5; i++)
          LogEntry(level: 'info', time: i, text: 'line $i'),
      ]);
    await tester.pump();

    expect(batches, [
      ['line 3', 'line 4', 'line 5'],
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('core dns queries are recorded and counted', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);

    harness.feeds.dns.add((
      entries: [
        for (final domain in ['alpha.test', 'beta.test'])
          dnsQueryOf({
            'domain': domain,
            'type': 'A',
            'initiator': 'user',
            'upstream': '',
            'cached': false,
            'answers': const ['1.1.1.1'],
            'rcode': '',
            'error': '',
            'delay': 3,
            'time': 1,
          }),
      ],
      dropped: 0,
    ));
    await tester.pump();

    expect(
      container.read(dnsQueriesProvider).list.map((query) => query.domain),
      ['alpha.test', 'beta.test'],
    );
    expect(container.read(dnsQueryCountProvider), 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a connection names the DNS queries that gave its address', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);

    harness.feeds.dns.add((
      entries: [
        dnsQueryOf({
          'id': 7,
          'domain': 'host1.test',
          'type': 'A',
          'initiator': 'rule',
          'answers': ['1.1.1.1'],
          'delay': 3,
          'time': 1,
        }),
      ],
      dropped: 0,
    ));
    harness.feeds.connections.add(
      ConnectionsChanged(
        ConnectionDelta(
          opened: [
            trackerOf({
              'id': 1,
              'start': 1,
              'network': 'tcp',
              'sourceIp': '10.0.0.1',
              'sourcePort': 5001,
              'destinationPort': 443,
              'host': 'host1.test',
              'inboundType': 'http',
              'chains': ['DIRECT'],
              'rule': 'MATCH',
              'upload': 0,
              'download': 0,
              'dnsQueries': [7],
            }),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(container.read(dnsQueriesProvider).list.single.id, 7);
    expect(container.read(requestsProvider)[1]!.dnsQueries, [7]);
    expect(container.read(requestsProvider).resolvedBy(7), [1]);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a closed connection keeps why and when the core says it '
      'ended', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1), _connection(2)])),
    );
    await tester.pump();

    harness.feeds.connections.add(
      ConnectionsChanged(
        ConnectionDelta.fromJson({
          'closed': [1, 2],
          'ended': [
            {'id': 1, 'reason': 'remote', 'endedAt': 5000},
            {
              'id': 2,
              'reason': 'timeout',
              'endedAt': 6000,
              'message': 'read timed out',
            },
          ],
        }),
      ),
    );
    await tester.pump();

    final log = container.read(requestsProvider);
    expect(log[1]!.isActive, isFalse);
    expect(log[1]!.end!.reason, ConnectionEndReason.remote);
    expect(log[1]!.endedAt, DateTime.fromMillisecondsSinceEpoch(5000));
    expect(log[2]!.end!.reason, ConnectionEndReason.timeout);
    expect(log[2]!.end!.message, 'read timed out');

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connection updates are recorded, counted, kept up to date '
      'and closed', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);

    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1), _connection(2)])),
    );
    await tester.pump();

    expect(container.read(requestsProvider).list.map((request) => request.id), [
      1,
      2,
    ]);
    expect(container.read(requestCountProvider), 2);

    final before = container.read(requestsProvider).revision;
    final revisions = <int>[];
    container.listen(requestsProvider, (_, log) => revisions.add(log.revision));
    harness.feeds.connections.add(
      ConnectionsChanged(
        ConnectionDelta(
          opened: [_connection(3)],
          counters: const [ConnectionCounter(id: 1, upload: 7, download: 9)],
          closed: const [2],
        ),
      ),
    );
    await tester.pump();

    final requests = container.read(requestsProvider).list;
    final log = container.read(requestsProvider);
    expect(revisions, [log.revision]);
    expect(log.changesSince(before), [
      (kind: ConnectionChangeKind.opened, id: 3),
      (kind: ConnectionChangeKind.closed, id: 2),
    ]);
    expect(requests.map((request) => request.id), [1, 2, 3]);
    expect(container.read(requestCountProvider), 3);
    expect(requests.first.upload, 7);
    expect(requests.first.download, 9);
    expect(requests.map((request) => request.isActive), [true, false, true]);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a connection whose dial failed is recorded closed, with why', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    JsonMap failed(int id, String kind) => {
      'id': id,
      'start': 1,
      'network': 'tcp',
      'sourceIp': '10.0.0.1',
      'sourcePort': 5000,
      'destinationPort': 443,
      'host': 'host$id.test',
      'inboundType': 'http',
      'chains': ['Proxy'],
      'rule': 'MATCH',
      'upload': 0,
      'download': 0,
      'failure': {'kind': kind, 'message': 'i/o timeout'},
    };

    harness.feeds.connections.add(
      ConnectionsChanged(
        ConnectionDelta.fromJson({
          'opened': [failed(1, 'timeout'), failed(2, 'a kind yet to come')],
          'closed': [1, 2],
          'counters': [
            {'id': 1, 'upload': 0, 'download': 0},
            {'id': 2, 'upload': 0, 'download': 0},
          ],
        }),
      ),
    );
    await tester.pump();

    final log = container.read(requestsProvider);
    expect(log[1]!.isActive, isFalse);
    expect(
      log[1]!.failure,
      const ConnectionFailure(
        kind: ConnectionFailureKind.timeout,
        message: 'i/o timeout',
      ),
    );
    expect(log[2]!.failure?.kind, ConnectionFailureKind.other);
    expect(container.read(requestCountProvider), 2);
    expect(container.read(connectionBookProvider).count, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  ({
    StreamController<ConnectionUpdate> lifecycle,
    StreamController<ConnectionUpdate> counting,
  })
  splitConnectionWatches(_Harness harness) {
    final lifecycle = StreamController<ConnectionUpdate>.broadcast();
    final counting = StreamController<ConnectionUpdate>.broadcast();
    addTearDown(lifecycle.close);
    addTearDown(counting.close);
    when(
      () => harness.mocks.api.watchConnections(
        maxBatchMs: any(named: 'maxBatchMs'),
        counters: any(named: 'counters'),
      ),
    ).thenAnswer(
      (invocation) => invocation.namedArguments[#counters] == true
          ? counting.stream
          : lifecycle.stream,
    );
    return (lifecycle: lifecycle, counting: counting);
  }

  testWidgets(
    'connection counters are asked for only while a view shows them',
    (tester) async {
      final harness = _harness();
      final watches = splitConnectionWatches(harness);
      final container = await _pumpConnected(tester, harness);
      expect(watches.lifecycle.hasListener, isTrue);
      expect(watches.counting.hasListener, isFalse);

      final demand = container.read(connectionBookProvider).demand..acquire();
      await tester.pump();
      demand.acquire();
      await tester.pump();
      expect(watches.counting.hasListener, isTrue);

      watches.lifecycle.add(
        ConnectionsReset(ConnectionSnapshot([_connection(1)])),
      );
      watches.counting.add(
        const ConnectionsChanged(
          ConnectionDelta(
            counters: [
              ConnectionCounter(id: 1, upload: 5, download: 6),
              ConnectionCounter(id: 9, upload: 1, download: 1),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(container.read(requestsProvider)[1]!.download, 6);
      expect(container.read(requestsProvider)[9], isNull);

      demand
        ..release()
        ..release();
      await tester.pump();
      expect(watches.counting.hasListener, isFalse);
      expect(watches.lifecycle.hasListener, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a connection that opens and closes as counters are turned on '
      'is recorded with its totals', (tester) async {
    final harness = _harness();
    final watches = splitConnectionWatches(harness);
    final container = await _pumpConnected(tester, harness);

    container.read(connectionBookProvider).demand.acquire();
    await tester.pump();
    watches.lifecycle.add(
      ConnectionsChanged(
        ConnectionDelta(
          opened: [_connection(1)],
          closed: const [1],
          counters: const [ConnectionCounter(id: 1, upload: 3, download: 4)],
        ),
      ),
    );
    await tester.pump();

    final request = container.read(requestsProvider)[1];
    expect(request?.isActive, isFalse);
    expect(request?.download, 4);
    expect(container.read(requestCountProvider), 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the connection feed is not read while the app is out of '
      'sight and catches up on return', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);

    container.read(appVisibleProvider.notifier).value = false;
    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1)])),
    );
    await tester.pump();
    expect(container.read(requestCountProvider), 0);

    container.read(appVisibleProvider.notifier).value = true;
    await tester.pump();
    expect(container.read(requestCountProvider), 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('DNS and logs while the app is out of sight', () {
    DnsQuery query(int id) => dnsQueryOf({
      'id': id,
      'domain': 'q$id.test',
      'type': 'A',
      'initiator': 'user',
      'upstream': '',
      'cached': false,
      'answers': const [],
      'rcode': '',
      'error': '',
      'delay': 1,
      'time': 1,
    });

    Future<List<String>> run(WidgetTester tester, {required bool hide}) async {
      final harness = _harness();
      final container = await _pumpConnected(tester, harness);
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(openLogs: true));
      await tester.pump();
      if (hide) {
        container.read(appVisibleProvider.notifier).value = false;
      }
      for (var i = 0; i < 3; i++) {
        harness.feeds.dns.add((
          entries: [query(i * 2), query(i * 2 + 1)],
          dropped: 0,
        ));
        harness.feeds.logs.add([
          LogEntry(level: 'info', time: 1, text: 'line $i'),
        ]);
      }
      await tester.pump();
      if (hide) {
        expect(container.read(dnsQueriesProvider).list, isEmpty);
        expect(container.read(logsProvider).list, isEmpty);
        container.read(appVisibleProvider.notifier).value = true;
        await tester.pump();
      }
      final shown = [
        ...container.read(dnsQueriesProvider).list.map((query) => query.domain),
        ...container.read(logsProvider).list.map((log) => log.payload),
        '${container.read(dnsQueryCountProvider)}',
      ];
      await tester.pumpWidget(const SizedBox.shrink());
      return shown;
    }

    testWidgets('what arrives meanwhile is listed on return as if never '
        'paused', (tester) async {
      final unpaused = await run(tester, hide: false);
      expect(await run(tester, hide: true), unpaused);
      expect(unpaused.last, '6');
    });

    testWidgets('the queries the Core dropped count in the total', (
      tester,
    ) async {
      final harness = _harness();
      final container = await _pumpConnected(tester, harness);

      harness.feeds.dns.add((entries: [query(9)], dropped: 5));
      await tester.pump();

      expect(container.read(dnsQueryCountProvider), 6);
      expect(container.read(dnsQueriesProvider).list, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('an error logged while hidden is listed without a banner, and '
        'a new one still has its banner', (tester) async {
      final harness = _harness();
      final container = await _pumpConnected(tester, harness);
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(openLogs: true));
      await tester.pump();

      container.read(appVisibleProvider.notifier).value = false;
      final hiddenAt = DateTime.now().millisecondsSinceEpoch;
      harness.feeds.logs.add([
        LogEntry(level: 'error', time: hiddenAt - 1, text: 'while hidden'),
      ]);
      await tester.pump();
      container.read(appVisibleProvider.notifier).value = true;
      await tester.pump();
      await tester.pump();

      expect(container.read(logsProvider).list.map((log) => log.payload), [
        'while hidden',
      ]);
      expect(find.text('while hidden'), findsNothing);

      final shownAt = DateTime.now().millisecondsSinceEpoch;
      harness.feeds.logs.add([
        LogEntry(level: 'error', time: hiddenAt - 1, text: 'also hidden'),
        LogEntry(level: 'error', time: shownAt, text: 'after return'),
        LogEntry(level: 'error', time: shownAt, text: 'later error'),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('after return'), findsOneWidget);
      expect(find.text('also hidden'), findsNothing);
      expect(find.text('later error'), findsNothing);
      expect(container.read(logsProvider).list.last.payload, 'later error');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('a paused watch finishing cancellation cannot change the '
      'reconnected book', (tester) async {
    final harness = _harness();
    final cancelled = Completer<void>();
    final old = StreamController<ConnectionUpdate>(
      onCancel: () => cancelled.future,
    );
    addTearDown(old.close);
    var feed = old.stream;
    when(
      () => harness.mocks.api.watchConnections(
        maxBatchMs: recordsGatheredMs,
        counters: false,
      ),
    ).thenAnswer((_) => feed);
    final container = await _pumpConnected(tester, harness);
    final book = container.read(connectionBookProvider);
    old.add(ConnectionsReset(ConnectionSnapshot([_connection(1)])));
    await tester.pump();

    final visible = container.read(appVisibleProvider.notifier);
    visible.shown = false;
    old.add(ConnectionsReset(ConnectionSnapshot([_connection(2)])));
    await tester.pump();
    expect(book.read().trackers.single.id, 1);

    container.shownRun.showCore(CoreStatus.connecting);
    expect(old.hasListener, isFalse);
    expect(book.count, 0);
    feed = harness.feeds.connections.stream;
    container.shownRun.showCore(CoreStatus.connected);
    expect(book.count, 0);
    visible.shown = true;
    harness.feeds.connections.add(
      ConnectionsReset(ConnectionSnapshot([_connection(1, host: 'new.test')])),
    );
    await tester.pump();
    expect(book.read().trackers.single.metadata.host, 'new.test');
    cancelled.complete();
    await tester.pump();

    expect(book.read().trackers.single.metadata.host, 'new.test');
    expect(
      container.read(requestsProvider).list.single.metadata.host,
      'new.test',
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a non-delay event separates two delay batches', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    const url = 'https://probe.test';
    const other = 'https://other.test';
    DelayEvent delay(String name, int value, [String target = url]) =>
        DelayEvent(Delay(name: name, url: target, value: value));
    final snapshots = <(int?, int?, int?)>[];
    container.listen(delayDataSourceProvider, (_, delays) {
      snapshots.add((
        delays[url]?['a'],
        delays[url]?['b'],
        delays[other]?['a'],
      ));
    });

    harness.feeds.events
      ..add([
        delay('a', 1),
        delay('b', 2),
        delay('a', 3),
        delay('a', 7, other),
        const UnknownCoreEvent(),
        delay('a', -1),
        delay('b', 4),
      ])
      ..add([delay('a', -1), delay('b', 4)]);
    await tester.pump();

    expect(snapshots, [(3, 2, 7), (-1, 4, 7)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('delay events and proxy changes reach the proxies action', (
    tester,
  ) async {
    final harness = _harness();
    final proxies = _RecordingProxiesAction();
    final container = await _pumpConnected(
      tester,
      harness,
      overrides: [proxiesActionProvider.overrideWith(() => proxies)],
    );

    harness.feeds.events.add(const [
      DelayEvent(Delay(name: 'node', url: 'https://probe.test', value: 42)),
    ]);
    harness.feeds.proxies
      ..add(
        const DecodedProxiesReset(
          ProxyGroupsDto(
            order: ['Old'],
            groups: [
              GroupInfo(
                name: 'Old',
                type: 'Selector',
                testUrl: '',
                hidden: false,
                icon: '',
              ),
            ],
          ),
        ),
      )
      ..add(
        const ProxiesChanged(
          ProxyDelta(
            order: ['New'],
            groups: [
              GroupInfo(
                name: 'New',
                type: 'Selector',
                testUrl: '',
                hidden: false,
                icon: '',
              ),
            ],
          ),
        ),
      );
    await tester.pump();

    final groups = await tester.runAsync(
      () => container
          .read(proxyWorkerProvider)
          .build(
            sortType: ProxiesSortType.none,
            delayMap: const {},
            selectedMap: const {},
            defaultTestUrl: '',
          ),
    );
    expect(groups?.map((group) => group.name), ['New']);
    expect(proxies.delays, hasLength(1));
    expect(proxies.delays.single.name, 'node');
    expect(proxies.delays.single.url, 'https://probe.test');
    expect(proxies.delays.single.value, 42);
    expect(proxies.groupUpdates, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'reopens proxy.watch to recover groups when the proxy worker fails',
    (tester) async {
      final harness = _harness();
      var watchCalls = 0;
      final firstFeed = StreamController<ProxyUpdate>.broadcast();
      final secondFeed = StreamController<ProxyUpdate>.broadcast();
      addTearDown(firstFeed.close);
      addTearDown(secondFeed.close);
      when(() => harness.mocks.api.watchProxies()).thenAnswer((_) {
        watchCalls++;
        return watchCalls == 1 ? firstFeed.stream : secondFeed.stream;
      });
      final container = await _pumpConnected(
        tester,
        harness,
        overrides: [profilesProvider.overrideWith(TestProfiles.new)],
      );
      Future<void> waitUntil(bool Function() condition) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 3));
          while (!condition() && DateTime.now().isBefore(deadline)) {
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        });
        await tester.pump();
      }

      List<String> groupNames() => [
        for (final group in container.read(groupsProvider)) group.name,
      ];

      firstFeed.add(DecodedProxiesReset(_proxyListing('Initial')));
      await waitUntil(() => groupNames().length == 1);
      expect(groupNames(), ['Initial']);

      firstFeed.add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      await waitUntil(() => watchCalls == 2);
      expect(watchCalls, 2);
      expect(firstFeed.hasListener, isFalse);
      expect(container.read(coreStatusProvider), CoreStatus.connected);

      secondFeed.add(DecodedProxiesReset(_proxyListing('Recovered')));
      await waitUntil(() => groupNames().firstOrNull == 'Recovered');
      expect(groupNames(), ['Recovered']);

      secondFeed.add(
        const ProxiesChanged(
          ProxyDelta(
            order: ['Updated'],
            groups: [
              GroupInfo(
                name: 'Updated',
                type: 'Selector',
                now: 'node',
                all: ['node'],
                testUrl: '',
                hidden: false,
                icon: '',
              ),
            ],
          ),
        ),
      );
      await waitUntil(() => groupNames().firstOrNull == 'Updated');
      expect(groupNames(), ['Updated']);
      expect(watchCalls, 2);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a proxy worker that fails before building groups after a reopen is not reopened again',
    (tester) async {
      final harness = _harness();
      var watchCalls = 0;
      final feeds = <StreamController<ProxyUpdate>>[];
      when(() => harness.mocks.api.watchProxies()).thenAnswer((_) {
        watchCalls++;
        final controller = StreamController<ProxyUpdate>.broadcast();
        feeds.add(controller);
        addTearDown(controller.close);
        return controller.stream;
      });

      final container = await _pumpConnected(
        tester,
        harness,
        overrides: [profilesProvider.overrideWith(TestProfiles.new)],
      );
      Future<void> waitUntil(bool Function() condition) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 3));
          while (!condition() && DateTime.now().isBefore(deadline)) {
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        });
        await tester.pump();
      }

      feeds[0].add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      await waitUntil(() => watchCalls == 2);
      expect(watchCalls, 2);

      feeds[1].add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      var settled = false;
      unawaited(
        container
            .read(proxiesActionProvider.notifier)
            .updateGroups()
            .whenComplete(() => settled = true),
      );
      await waitUntil(() => settled);
      await tester.runAsync(() async {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(settled, isTrue);
      expect(watchCalls, 2);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a proxy worker that built groups after a reopen is reopened again when it fails',
    (tester) async {
      final harness = _harness();
      var watchCalls = 0;
      final feeds = <StreamController<ProxyUpdate>>[];
      when(() => harness.mocks.api.watchProxies()).thenAnswer((_) {
        watchCalls++;
        final controller = StreamController<ProxyUpdate>.broadcast();
        feeds.add(controller);
        addTearDown(controller.close);
        return controller.stream;
      });

      final container = await _pumpConnected(
        tester,
        harness,
        overrides: [profilesProvider.overrideWith(TestProfiles.new)],
      );
      Future<void> waitUntil(bool Function() condition) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 3));
          while (!condition() && DateTime.now().isBefore(deadline)) {
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        });
        await tester.pump();
      }

      feeds[0].add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      await waitUntil(() => watchCalls == 2);
      expect(watchCalls, 2);

      feeds[1].add(DecodedProxiesReset(_proxyListing('Recovered')));
      await waitUntil(
        () => container.read(groupsProvider).firstOrNull?.name == 'Recovered',
      );
      expect(watchCalls, 2);

      feeds[1].add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      await waitUntil(() => watchCalls == 3);
      expect(watchCalls, 3);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a synchronous error when reopening proxy.watch is logged without retrying',
    (tester) async {
      final harness = _harness();
      var watchCalls = 0;
      final firstFeed = StreamController<ProxyUpdate>.broadcast();
      addTearDown(firstFeed.close);
      when(() => harness.mocks.api.watchProxies()).thenAnswer((_) {
        watchCalls++;
        if (watchCalls == 1) {
          return firstFeed.stream;
        }
        throw StateError('reopen threw');
      });

      await _pumpConnected(
        tester,
        harness,
        overrides: [profilesProvider.overrideWith(TestProfiles.new)],
      );

      final logs = <String>[];
      final previousPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = previousPrint);

      firstFeed.add(const DecodedProxiesReset(_ThrowingProxyGroupsDto()));
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (watchCalls < 2 && DateTime.now().isBefore(deadline)) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(watchCalls, 2);
      expect(tester.takeException(), isNull);
      expect(
        logs,
        contains(
          contains('proxies feed reopen failed: Bad state: reopen threw'),
        ),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a loaded provider event refreshes that provider', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    ExternalProvider provider(int count) => ExternalProvider(
      name: 'sub',
      type: 'Proxy',
      count: count,
      vehicleType: 'HTTP',
      updateAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    container.read(providersProvider.notifier).value = [provider(1)];
    when(() => harness.mocks.api.provider('sub', .proxy)).thenAnswer(
      (_) async => providerOf({
        'name': 'sub',
        'type': 'proxy',
        'vehicleType': 'HTTP',
        'count': 5,
        'path': '',
        'updatedAt': 0,
      }),
    );

    harness.feeds.events.add(const [
      ResourceUpdateEvent(
        kind: ResourceKind.proxyProvider,
        name: 'sub',
        phase: ResourcePhase.updated,
      ),
    ]);
    await tester.pump();
    await tester.pump();

    expect(container.read(providersProvider).single.count, 5);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the providers are read with each listing of the groups, which '
      'an apply brings again', (tester) async {
    for (final applied in ['nothing', 'unknown']) {
      final harness = _harness();
      var read = 0;
      when(() => harness.mocks.api.providers()).thenAnswer((_) async {
        read++;
        return const [];
      });
      final container = await _pumpCoreManager(
        tester,
        harness.mocks.controller,
      );
      Future<void> list() async {
        await tester.pump();
        harness.feeds.proxies.add(DecodedProxiesReset(_proxyListing('Auto')));
        await tester.pump();
        var built = false;
        unawaited(
          container
              .read(proxiesActionProvider.notifier)
              .updateGroups()
              .then((_) => built = true),
        );
        for (var i = 0; i < 1000 && !built; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        expect(built, isTrue);
        await tester.pump();
      }

      container.shownRun.showCore(CoreStatus.connected, {
        'applied': {'state': applied},
      });
      await list();
      expect(read, 1, reason: applied);

      container.shownRun.show({
        'core': 'connected',
        'session': 1,
        'applied': {'state': 'fallback'},
        'applies': 1,
      });
      await list();
      expect(read, 2, reason: applied);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('a resynced event reads the providers again', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    when(() => harness.mocks.api.providers()).thenAnswer(
      (_) async => [
        providerOf({
          'name': 'rules',
          'type': 'rule',
          'vehicleType': 'File',
          'count': 3,
          'path': '',
        }),
      ],
    );

    harness.feeds.events.add(const [EventsResynced()]);
    await tester.pump();
    await tester.pump();

    expect(container.read(providersProvider).map((item) => item.name), [
      'rules',
    ]);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a dialer loop event surfaces the proxy name', (tester) async {
    final harness = _harness();
    await _pumpConnected(tester, harness);

    harness.feeds.events.add(const [DialerLoopEvent('loop-node')]);
    await tester.pump();
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.dialerProxyLoopStopped('loop-node')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  test('a script notification links only to a web address', () {
    expect(httpUri('https://a.test/x'), Uri.parse('https://a.test/x'));
    expect(httpUri(''), isNull);
    expect(httpUri('file:///etc/hosts'), isNull);
    expect(httpUri('clash://install-config?url=x'), isNull);
    expect(httpUri('http://[::1'), isNull);
    expect(httpUri('https:///no-host'), isNull);
  });

  testWidgets('a burst of script notifications shows its first alone', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final harness = _harness();
    await _pumpConnected(tester, harness);
    String shown(String title) =>
        currentAppLocalizations.scriptNotification('sign', title);

    harness.feeds.events.add(const [
      ScriptNotificationEvent(script: 'sign', title: 'one'),
      ScriptNotificationEvent(script: 'sign', title: 'two'),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text(shown('one')), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(shown('two')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('geo events are forwarded to the geo resource action', (
    tester,
  ) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    final key = GeoResource.MMDB.updatingKey;
    final subscription = container.listen<bool>(
      isUpdatingProvider(key),
      (_, _) {},
    );
    addTearDown(subscription.close);

    harness.feeds.events.add(const [
      ResourceUpdateEvent(
        kind: ResourceKind.geo,
        name: 'MMDB',
        phase: ResourcePhase.updating,
      ),
    ]);
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isTrue);

    harness.feeds.events.add(const [
      ResourceUpdateEvent(
        kind: ResourceKind.geo,
        name: 'MMDB',
        phase: ResourcePhase.failed,
        error: 'background failure',
      ),
    ]);
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(find.text('background failure'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a module is read again once the Core stores its files', (
    tester,
  ) async {
    final harness = _harness();
    var reads = 0;
    final container = await _pumpConnected(
      tester,
      harness,
      overrides: [
        mitmModuleContentProvider(7).overrideWithBuild((ref, _) async {
          reads++;
          return null;
        }),
      ],
    );
    final subscription = container.listen(
      mitmModuleContentProvider(7),
      (_, _) {},
    );
    addTearDown(subscription.close);
    await tester.pump();
    expect(reads, 1);

    for (final phase in [ResourcePhase.updating, ResourcePhase.unchanged]) {
      harness.feeds.events.add([
        ResourceUpdateEvent(
          kind: ResourceKind.mitmModule,
          name: '7',
          phase: phase,
        ),
      ]);
      await tester.pump();
      await tester.pump();
    }
    expect(reads, 1);

    harness.feeds.events.add(const [
      ResourceUpdateEvent(
        kind: ResourceKind.mitmModule,
        name: '7',
        phase: ResourcePhase.updated,
      ),
    ]);
    await tester.pump();
    await tester.pump();
    expect(reads, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a geo update whose end the events lost stops showing as '
      'updating', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(
      tester,
      harness,
      overrides: [
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
      ],
    );
    final key = GeoResource.MMDB.updatingKey;
    final subscription = container.listen<bool>(
      isUpdatingProvider(key),
      (_, _) {},
    );
    addTearDown(subscription.close);
    when(() => harness.mocks.api.providers()).thenAnswer((_) async => const []);

    harness.feeds.events.add(const [
      ResourceUpdateEvent(
        kind: ResourceKind.geo,
        name: 'MMDB',
        phase: ResourcePhase.updating,
      ),
    ]);
    await tester.pump();
    expect(container.read(isUpdatingProvider(key)), isTrue);

    harness.feeds.events.add(const [EventsResynced()]);
    await tester.pump();
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Core error has a banner unless it is from before the app '
      'opened', (tester) async {
    final harness = _harness();
    final container = await _pumpConnected(tester, harness);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pump();
    final now = DateTime.now().millisecondsSinceEpoch;
    harness.feeds.logs.add([
      const LogEntry(level: 'error', time: 1, text: 'held back'),
      LogEntry(level: 'error', time: now, text: 'core failure'),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('held back'), findsNothing);
    expect(find.text('core failure'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}

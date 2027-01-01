import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/preferences.dart';
import '../helpers/record_host.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';

final JsonMap _shared =
    json.decode(File('services/host/tests/records.json').readAsStringSync())
        as JsonMap;

final _cases = (_shared['cases'] as List).cast<JsonMap>();

class _NoUsage extends UsageAction {
  @override
  Future<void> collect() async {}
}

final class _Bench {
  final WidgetTester tester;
  final RecordHost host;
  final ProviderContainer container;
  final StreamController<ConnectionUpdate> connections;
  final StreamController<ConnectionUpdate> counters;
  final StreamController<({List<DnsQuery> entries, int dropped})> dns;
  final StreamController<List<LogEntry>> logs;

  _Bench._(
    this.tester,
    this.host,
    this.container,
    this.connections,
    this.counters,
    this.dns,
    this.logs,
  );

  static Future<_Bench> pump(
    WidgetTester tester,
    CoreHosting hosting, {
    JsonMap? kept,
  }) async {
    final host = RecordHost();
    if (kept != null) {
      host.kept = kept;
    }
    final mocks = coreMocks();
    when(() => mocks.backend.hosting).thenReturn(hosting);
    stubSilentFeeds(mocks.api);
    final connections = StreamController<ConnectionUpdate>.broadcast();
    final counters = StreamController<ConnectionUpdate>.broadcast();
    final dns =
        StreamController<({List<DnsQuery> entries, int dropped})>.broadcast();
    final logs = StreamController<List<LogEntry>>.broadcast();
    addTearDown(connections.close);
    addTearDown(counters.close);
    addTearDown(dns.close);
    addTearDown(logs.close);
    for (final (counts, feed) in [(false, connections), (true, counters)]) {
      when(
        () => mocks.api.watchConnections(
          maxBatchMs: any(named: 'maxBatchMs'),
          counters: counts,
        ),
      ).thenAnswer((_) => feed.stream);
    }
    when(() => mocks.api.watchDns()).thenAnswer((_) => dns.stream);
    when(() => mocks.api.watchLogs()).thenAnswer((_) => logs.stream);
    when(() => mocks.api.providers()).thenAnswer((_) async => const []);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        runStateProvider.overrideWith(ShownRun.new),
        usageActionProvider.overrideWith(_NoUsage.new),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: CoreManager(child: SizedBox())),
      ),
    );
    final bench = _Bench._(
      tester,
      host,
      container,
      connections,
      counters,
      dns,
      logs,
    );
    await bench.settle();
    return bench;
  }

  Future<void> settle() async {
    for (var round = 0; round < 4; round++) {
      await tester.pump();
    }
  }

  Future<void> happen(JsonMap step) async {
    switch (step) {
      case {'session': _}:
        container.shownRun.showCore(CoreStatus.connected);
      case {'gone': _}:
        container.shownRun.showCore(CoreStatus.disconnected);
      case {'profile': _}:
        host.tell([
          {'kind': 'cleared'},
        ]);
      case {'listed': final JsonMap listed}:
        connections.add(ConnectionsReset(ConnectionSnapshot.fromJson(listed)));
      case {
        'changed': {
          'change': final JsonMap change,
          'dropped': final int dropped,
        },
      }:
        connections.add(
          ConnectionsChanged(
            ConnectionDelta.fromJson(change),
            dropped: dropped,
          ),
        );
      case {
        'queries': {
          'entries': final List entries,
          'dropped': final int dropped,
        },
      }:
        dns.add((
          entries: [for (final entry in entries) dnsQueryOf(entry)],
          dropped: dropped,
        ));
      case {'lines': final List lines}:
        logs.add([for (final line in lines) LogEntry.fromJson(line)]);
      case {'own': final JsonMap line}:
        host.tell([
          {
            'kind': 'lines',
            'entries': [line],
            'own': true,
          },
        ]);
      default:
        fail('$step');
    }
    await settle();
  }

  JsonMap get shown {
    final requests = container.read(requestsProvider).list;
    return {
      'open': [
        for (final request in requests)
          if (request.isActive) request.id,
      ],
      'closed': [
        for (final request in requests)
          if (!request.isActive) request.id,
      ],
      'queries': [
        for (final query in container.read(dnsQueriesProvider).list) query.id,
      ],
      'lines': [
        for (final log in container.read(logsProvider).list) log.payload,
      ],
      'connectionCount': container.read(requestCountProvider),
      'queryCount': container.read(dnsQueryCountProvider),
    };
  }

  Future<void> end() => tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
    await mockPreferences();
  });

  test('the host keeps as many as the app shows', () {
    expect(_shared['limits'], {
      'closed': maxRequestsLength,
      'queries': maxDnsQueriesLength,
      'lines': maxLogsLength,
      'gatheredMs': recordsGatheredMs,
    });
  });

  for (final shared in _cases) {
    final name = shared['name'];
    testWidgets('$name, as the host tells it', (tester) async {
      final bench = await _Bench.pump(tester, const ChildProcessHosting());
      bench.host.tell(shared['changes'] as List);
      await bench.settle();
      expect(bench.shown, shared['shown']);
      await bench.end();
    });

    testWidgets('$name, as the host has kept it', (tester) async {
      final kept = shared['snapshot'] as JsonMap;
      const hosting = ChildProcessHosting();
      final bench = await _Bench.pump(tester, hosting, kept: kept);
      expect(bench.shown, shared['shown']);
      await bench.end();
    });

    testWidgets('$name, as the Core of a phone tells it', (tester) async {
      final bench = await _Bench.pump(tester, androidHosting);
      for (final step in (shared['core'] as List).cast<JsonMap>()) {
        await bench.happen(step);
      }
      expect(bench.shown, shared['shown']);
      await bench.end();
    });
  }

  testWidgets('a hidden app reads nothing from the host, and all of it again '
      'once it is shown, without what a connection had counted going back', (
    tester,
  ) async {
    final first = _cases.first;
    final bench = await _Bench.pump(tester, const ChildProcessHosting());
    final book = bench.container.read(connectionBookProvider)..demand.acquire();
    bench.container.shownRun.showCore(CoreStatus.connected);
    bench.host.tell(first['changes'] as List);
    await bench.settle();
    expect(bench.connections.hasListener, isFalse);
    bench.counters.add(
      const ConnectionsChanged(
        ConnectionDelta(
          counters: [ConnectionCounter(id: 1, upload: 5, download: 6)],
        ),
      ),
    );
    await bench.settle();

    final visible = bench.container.read(appVisibleProvider.notifier);
    visible.shown = false;
    await bench.settle();
    expect(bench.host.isRead, isFalse);
    bench.host.kept = first['snapshot'] as JsonMap;
    visible.shown = true;
    await bench.settle();

    expect(bench.host.reads, 2);
    expect(bench.shown, first['shown']);
    final open = bench.container.read(requestsProvider)[1]!;
    expect((open.upload, open.download), (5, 6));
    final closed = bench.container.read(requestsProvider)[2]!;
    expect((closed.upload, closed.download), (10, 20));
    expect(closed.end!.reason, ConnectionEndReason.remote);
    book.demand.release();
    await bench.end();
  });

  testWidgets('the counters watch is dropped while the app is out of sight, '
      'and a new one goes on from the totals', (tester) async {
    ConnectionsReset total(int upload, int download) => ConnectionsReset(
      ConnectionSnapshot([
        trackerOf({
          'id': 1,
          'start': 1,
          'network': 'tcp',
          'sourceIp': '10.0.0.1',
          'sourcePort': 5001,
          'destinationPort': 443,
          'inboundType': 'http',
          'rule': 'MATCH',
          'upload': upload,
          'download': download,
        }),
      ]),
    );
    final bench = await _Bench.pump(tester, androidHosting);
    final demand = bench.container.read(connectionBookProvider).demand
      ..acquire();
    await bench.happen({'session': null});
    bench.connections.add(total(0, 0));
    bench.counters.add(total(5, 6));
    await bench.settle();
    (int, int) counted() {
      final request = bench.container.read(requestsProvider)[1]!;
      return (request.upload, request.download);
    }

    expect(counted(), (5, 6));

    final visible = bench.container.read(appVisibleProvider.notifier);
    visible.shown = false;
    await bench.settle();
    final counting = bench.counters.hasListener;
    final telling = bench.connections.hasListener;
    demand
      ..release()
      ..acquire();
    await bench.settle();
    final countingOnDemand = bench.counters.hasListener;
    visible.shown = true;
    await bench.settle();
    expect((counting, telling, countingOnDemand), (false, true, false));
    expect(bench.counters.hasListener, isTrue);
    expect(counted(), (5, 6));
    bench.counters.add(total(50, 60));
    await bench.settle();
    expect(counted(), (50, 60));

    demand.release();
    await bench.end();
  });

  testWidgets(
    'the lines the host kept without the app join those of the Core',
    (tester) async {
      JsonMap line(int time, String text) => {
        'level': 'info',
        'time': time,
        'text': text,
      };
      final none = _cases.first['snapshot'] as JsonMap;
      final bench = await _Bench.pump(
        tester,
        androidHosting,
        kept: {
          ...none,
          'lines': [line(1, 'tile'), line(2, 'boot')],
        },
      );
      await bench.happen({'session': null});
      await bench.happen({
        'lines': [line(3, 'core')],
      });
      expect(bench.shown['lines'], ['tile', 'boot', 'core']);
      expect(bench.shown['open'], isEmpty);

      final visible = bench.container.read(appVisibleProvider.notifier);
      visible.shown = false;
      await bench.happen({'own': line(4, 'hidden')});
      visible.shown = true;
      await bench.settle();
      expect(bench.host.reads, 1);
      expect(bench.shown['lines'], ['tile', 'boot', 'core', 'hidden']);

      bench.host.kept = {
        ...none,
        'lines': [line(2, 'boot'), line(5, 'missed')],
      };
      bench.host.resync();
      await bench.settle();
      await tester.pump(const Duration(seconds: 1));
      await bench.settle();
      expect(bench.host.reads, 2);
      expect(bench.shown['lines'], ['boot', 'core', 'missed']);
      await bench.end();
    },
  );

  testWidgets('a memory watchdog line is shown in words and logged as it is', (
    tester,
  ) async {
    const line =
        '[OOM] memory watchdog triggered; closed connections and released '
        'caches reason=threshold usage=Some(47185920)';
    final bench = await _Bench.pump(tester, androidHosting);
    await bench.happen({'session': null});
    await bench.happen({
      'lines': [
        {
          'level': 'error',
          'time': DateTime.now().millisecondsSinceEpoch,
          'text': line,
        },
      ],
    });

    expect(
      find.text(currentAppLocalizations.memoryLowDisconnected),
      findsOneWidget,
    );
    expect(find.text(line), findsNothing);
    expect(bench.shown['lines'], [line]);

    await bench.end();
    await tester.pump(const Duration(seconds: 3));
  });
}

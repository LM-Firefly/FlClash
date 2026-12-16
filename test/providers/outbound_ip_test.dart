import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/models/models.dart' show RouteSnapshot;
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/route_state.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/probe_dtos.dart';

final _answer = outboundIpOf(
  url: 'https://www.cloudflare.com/cdn-cgi/trace',
  body: 'ip=2.2.2.2\nloc=US\n',
  chains: const ['HK-01'],
);

void main() {
  late CoreMocks mocks;

  setUp(() => mocks = coreMocks());

  ProviderContainer build({bool proxied = true}) {
    final container = ProviderContainer(
      overrides: [
        routeTrackerProvider.overrideWithBuild(
          (_, _) => RouteState(
            coreEpoch: 1,
            routeVersion: 1,
            hostEpoch: 1,
            proxied: proxied,
            synced: true,
            live: true,
          ),
        ),
        coreHandlerProvider.overrideWithValue(mocks.controller),
      ],
    );
    addTearDown(container.dispose);
    container.listen(outboundIpProbeProvider, (_, _) {});
    return container;
  }

  late List<OutboundAsk> asks;

  setUp(() => asks = []);

  void answer(OutboundIp result) => stubOutboundIp(mocks.api, (ask) async {
    asks.add(ask);
    return result;
  });

  Future<OutboundAsk> asked() async {
    await pumpEventQueue();
    return asks.single;
  }

  group('target route stamps', () {
    late ProviderContainer container;
    late RouteTracker tracker;
    late OutboundIpProbe probe;
    late int version;
    late int epoch;
    late String token;

    OutboundIp result() => OutboundIp.fromJson({
      'url': _answer.url,
      'body': _answer.body,
      'delay': 1,
      'chains': ['HK-01'],
      'epoch': epoch,
      'version': version,
      'targetRouteStamp': token,
    });

    void move() => tracker.applySnapshot(
      RouteSnapshot(coreEpoch: epoch, routeVersion: ++version, running: true),
    );

    setUp(() {
      version = epoch = 1;
      token = 'initial';
      container = build();
      tracker = container.read(routeTrackerProvider.notifier);
      probe = container.read(outboundIpProbeProvider.notifier);
      stubOutboundIp(mocks.api, (ask) async {
        asks.add(ask);
        return result();
      });
      when(
        () => mocks.api.routeStamps(any(), any()),
      ).thenAnswer((_) async => [token]);
    });

    Future<void> settle(WidgetTester tester, int count) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(asks, hasLength(count));
      expect(
        container.read(outboundIpProbeProvider).entryOf(routedOutbound).phase,
        ProbePhase.fresh,
      );
    }

    for (final event in [
      'unrelated proxy provider',
      'unchanged rule match',
      'other group selection',
    ]) {
      testWidgets('keeps the answer after $event', (tester) async {
        probe.watch(routedOutbound);
        await settle(tester, 1);
        move();
        if (event == 'other group selection') tracker.markPicked();
        await settle(tester, 1);
        verify(
          () => mocks.api.routeStamps([
            routedOutbound,
          ], ipInfoSources.keys.toList()),
        ).called(1);
      });
    }

    testWidgets(
      'unrelated startup and periodic bursts cost one initial lookup',
      (tester) async {
        final start = tester.binding.clock.now();
        Future<void> at(int ms) => tester.pump(
          Duration(milliseconds: ms) -
              tester.binding.clock.now().difference(start),
        );
        probe.watch(routedOutbound);
        epoch++;
        move();
        for (final ms in [100, 200]) {
          await at(ms);
          move();
        }
        await at(300);
        expect(asks, hasLength(1));
        for (final ms in [800, 1300, 12000, 12100, 12200, 12700]) {
          await at(ms);
          move();
        }
        await settle(tester, 1);
      },
    );

    testWidgets('rechecks a late answer against the latest route', (
      tester,
    ) async {
      final pending = Completer<OutboundIp>();
      stubOutboundIp(mocks.api, (ask) {
        asks.add(ask);
        return pending.future;
      });
      probe.watch(routedOutbound);
      await tester.pump();
      final first = result();
      move();
      pending.complete(first);
      await settle(tester, 1);
    });

    Future<Completer<List<String>>> lateCheck(WidgetTester tester) async {
      final first = Completer<OutboundIp>();
      final checking = Completer<List<String>>();
      stubOutboundIp(mocks.api, (ask) {
        asks.add(ask);
        return asks.length == 1 ? first.future : Future.value(result());
      });
      when(() => mocks.api.routeStamps(any(), any())).thenAnswer(
        (_) => version == 2 ? checking.future : Future.value([token]),
      );
      probe.watch(routedOutbound);
      await tester.pump();
      final original = result();
      move();
      first.complete(original);
      await tester.pump();
      return checking;
    }

    testWidgets('a late answer survives a superseded mismatch', (tester) async {
      final checking = await lateCheck(tester);
      final latest = Completer<List<String>>();
      when(
        () => mocks.api.routeStamps(any(), any()),
      ).thenAnswer((_) => latest.future);
      move();
      checking.complete(['other']);
      await tester.pump();
      latest.complete([token]);
      await settle(tester, 1);
      expect(
        container
            .read(outboundIpProbeProvider)
            .entryOf(routedOutbound)
            .stamp
            ?.routeVersion,
        3,
      );
    });

    testWidgets('pending stamps hide both routed and pinned addresses', (
      tester,
    ) async {
      final checking = Completer<List<String>>();
      when(
        () => mocks.api.routeStamps(any(), any()),
      ).thenAnswer((_) => checking.future);
      probe.watch(routedOutbound);
      probe.watch('pinned');
      await settle(tester, 2);
      move();
      await tester.pump();
      final waiting = container.read(outboundIpProbeProvider);
      for (final target in [routedOutbound, 'pinned']) {
        expect(waiting.entryOf(target).phase, ProbePhase.probing);
        expect(waiting.entryOf(target).value, isNull);
        expect(waiting.valueOf(target), isNull);
      }
      checking.complete([token, token]);
      await settle(tester, 2);
      for (final target in [routedOutbound, 'pinned']) {
        expect(
          container.read(outboundIpProbeProvider).valueOf(target)?.ip,
          '2.2.2.2',
        );
      }
    });

    testWidgets('refresh replaces a late answer during stamp validation', (
      tester,
    ) async {
      final checking = await lateCheck(tester);
      token = 'refreshed';
      probe.refresh([routedOutbound]);
      await tester.pump();
      expect(asks, hasLength(2));
      checking.complete(['initial']);
      await settle(tester, 2);
      expect(
        container
            .read(outboundIpProbeProvider)
            .entryOf(routedOutbound)
            .stamp
            ?.targetRouteStamp,
        token,
      );
    });

    testWidgets('an earlier mismatch must wait for the latest check', (
      tester,
    ) async {
      final latest = Completer<List<String>>();
      when(() => mocks.api.routeStamps(any(), any())).thenAnswer(
        (_) => version == 2 ? Future.value(['other']) : latest.future,
      );
      probe.watch(routedOutbound);
      await settle(tester, 1);
      move();
      move();
      await tester.pump();
      latest.complete([token]);
      await settle(tester, 1);
    });

    testWidgets('a stale mismatch cannot evict a newer match', (tester) async {
      final pending = Completer<List<String>>();
      when(() => mocks.api.routeStamps(any(), any())).thenAnswer(
        (_) => version == 2 ? pending.future : Future.value([token]),
      );
      probe.watch(routedOutbound);
      await settle(tester, 1);
      move();
      await tester.pump();
      move();
      await tester.pump();
      pending.complete(['different']);
      await settle(tester, 1);
    });

    testWidgets('a batch only repeats the target whose stamp changed', (
      tester,
    ) async {
      probe.watch(routedOutbound);
      probe.watch('pinned');
      await settle(tester, 2);
      when(
        () => mocks.api.routeStamps(any(), any()),
      ).thenAnswer((_) async => [token, 'new']);
      move();
      await settle(tester, 3);
      expect(asks.last.proxy, 'pinned');
      verify(
        () => mocks.api.routeStamps([
          routedOutbound,
          'pinned',
        ], ipInfoSources.keys.toList()),
      ).called(1);
    });

    testWidgets('selection, mode, restart and network still refresh', (
      tester,
    ) async {
      probe.watch(routedOutbound);
      await settle(tester, 1);
      token = 'selected';
      move();
      tracker.markPicked();
      await settle(tester, 2);
      token = 'mode';
      move();
      move();
      await settle(tester, 3);
      epoch++;
      move();
      await settle(tester, 4);
      tracker.bumpHostEpoch();
      await settle(tester, 5);
      probe.refresh([routedOutbound]);
      await settle(tester, 6);
    });

    testWidgets('missing stamps and failed checks fall back to probing', (
      tester,
    ) async {
      token = '';
      probe.watch(routedOutbound);
      await settle(tester, 1);
      token = 'available';
      move();
      await settle(tester, 2);
      when(
        () => mocks.api.routeStamps(any(), any()),
      ).thenThrow(StateError('offline'));
      move();
      await settle(tester, 3);
    });
  });

  test(
    'asks the Core for the address the current route exits through',
    () async {
      answer(_answer);
      final container = build();

      container.read(outboundIpProbeProvider.notifier).watch(routedOutbound);

      final params = await asked();
      expect(params.proxy, isEmpty);
      expect(params.urls, ipInfoSources.keys.toList());
      final entry = container
          .read(outboundIpProbeProvider)
          .entryOf(routedOutbound);
      expect(entry.phase, ProbePhase.fresh);
      expect(entry.value?.ip, '2.2.2.2');
    },
  );

  test('pins the direct outbound while the proxy is off', () async {
    answer(_answer);
    final container = build(proxied: false);

    container.read(outboundIpProbeProvider.notifier).watch(routedOutbound);

    expect((await asked()).proxy, directOutbound);
  });

  test('looks a node up through itself', () async {
    answer(_answer);
    final container = build();

    container.read(outboundIpProbeProvider.notifier).watch('HK-01');

    expect((await asked()).proxy, 'HK-01');
    expect(
      container.read(outboundIpProbeProvider).valueOf('HK-01')?.countryCode,
      'US',
    );
  });

  test('the routed answer fills in the node it left through', () async {
    answer(
      outboundIpOf(
        url: 'https://www.cloudflare.com/cdn-cgi/trace',
        body: 'ip=2.2.2.2\nloc=US\n',
        chains: const ['HK-01', 'Balance', 'Proxy'],
      ),
    );
    final container = build();
    final probe = container.read(outboundIpProbeProvider.notifier);

    probe.watch(routedOutbound);
    await pumpEventQueue();
    probe.watch('HK-01');
    await pumpEventQueue();

    verifyOutboundIp(mocks.api).called(1);
    final entry = container.read(outboundIpProbeProvider).entryOf('HK-01');
    expect(entry.phase, ProbePhase.fresh);
    expect(entry.value?.ip, '2.2.2.2');
  });

  test('a Core error is a failure until it is refreshed', () async {
    answer(outboundIpOf(error: 'timeout'));
    final container = build();
    final probe = container.read(outboundIpProbeProvider.notifier);

    probe.watch(routedOutbound);
    await pumpEventQueue();

    expect(
      container.read(outboundIpProbeProvider).entryOf(routedOutbound).phase,
      ProbePhase.failed,
    );
    verifyOutboundIp(mocks.api).called(1);

    probe.refresh([routedOutbound]);
    await pumpEventQueue();

    verifyOutboundIp(mocks.api).called(1);
  });
}

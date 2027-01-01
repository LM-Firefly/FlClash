import 'dart:io';
import 'dart:math';

import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_tunnel.dart';

String _name(TunnelEvent event) => switch (event) {
  TunnelDisconnected() => 'down',
  TunnelConnecting() => 'connecting',
  TunnelConnected(:final endpoint) => 'up ${endpoint.epoch}',
  TunnelStopped(:final epoch) => 'stopped $epoch',
  TunnelLost(:final epoch, :final code) => 'lost $epoch $code',
  TunnelNetworkSeen(:final network) => 'network ${network?.kind}',
};

final class _Runs {
  final runs = TunnelRuns(address: 'c.sock');

  List<String> see(TunnelVpn vpn, [TunnelRecord? record, int? asked]) => [
    for (final event in runs.accept((
      vpn: vpn,
      record: record,
      ruled: null,
    ), askedToStop: asked))
      _name(event),
  ];
}

void main() {
  late _Runs runs;

  setUp(() => runs = _Runs());

  test('a run is reported as it comes up and as it ends', () {
    expect(runs.see(.disconnected), ['down']);
    expect(runs.see(.connecting), ['connecting']);
    expect(runs.see(.connected, recordOf(up: 5)), ['up 5']);
    expect(runs.see(.connected, recordOf(up: 5)), isEmpty);
    expect(runs.see(.disconnecting, recordOf(up: 5)), isEmpty);
    expect(runs.see(.disconnecting, recordOf(ends: {5: null})), [
      'stopped 5',
      'down',
    ]);
    expect(runs.see(.disconnected, recordOf(ends: {5: null})), isEmpty);
  });

  test('what connected says comes from the record', () {
    final event = runs.runs.accept((
      vpn: .connected,
      record: recordOf(up: 7),
      ruled: null,
    )).single;

    expect(
      event,
      isA<TunnelConnected>()
          .having((it) => it.endpoint, 'endpoint', (
            address: 'c.sock',
            token: 'token-7',
            epoch: 7,
          ))
          .having((it) => it.startedAt.millisecondsSinceEpoch, 'startedAt', 7),
    );
  });

  test('why MCP does not listen is told again as it changes', () {
    runs.see(.connected, recordOf(up: 5));
    final taken = recordOf(up: 5, mcpFault: 'port_taken');
    expect(runs.see(.connected, taken), ['up 5']);
    expect((runs.runs.status! as TunnelConnected).mcpFault, 'port_taken');
    expect(runs.see(.connected, taken), isEmpty);
    expect(runs.see(.connected, recordOf(up: 5)), ['up 5']);
  });

  test('the recorded reason wins over having been asked to stop', () {
    runs.see(.connected, recordOf(up: 5));
    expect(runs.see(.disconnected, recordOf(ends: {5: 'tun'}), 5), [
      'lost 5 tun',
      'down',
    ]);
  });

  test('with no record a run that was asked to stop is stopped', () {
    runs.see(.connected, recordOf(up: 5));
    expect(runs.see(.disconnected, recordOf(up: 5), 5), ['stopped 5', 'down']);
  });

  test('with no record any other run was killed', () {
    runs.see(.connected, recordOf(up: 5));
    expect(runs.see(.disconnected, recordOf(up: 5), 4), [
      'lost 5 killed',
      'down',
    ]);
  });

  test('changes missed while suspended still end every reported run', () {
    runs.see(.connected, recordOf(up: 5));
    expect(runs.see(.connected, recordOf(up: 9, ends: {5: null, 7: 'tun'})), [
      'stopped 5',
      'up 9',
    ]);
    expect(runs.see(.connecting, recordOf(up: 9)), [
      'lost 9 killed',
      'connecting',
    ]);
  });

  test('a tunnel up without a record of its run is not connected', () {
    expect(runs.see(.connected), ['down']);
    runs.see(.connected, recordOf(up: 5));
    expect(runs.see(.connected), ['lost 5 killed', 'down']);
  });

  test('text that is no record reads as none', () {
    for (final text in ['', '{', '[]', '{"run":{"epoch":"1"},"ends":[]}']) {
      expect(TunnelRecord.tryParse(text), isNull, reason: text);
    }
  });

  test('a record reads back what the extension writes', () {
    final sample = File('services/host/tests/wire/tunnel_run.json');
    final record = TunnelRecord.tryParse(sample.readAsStringSync())!;

    expect(record.run, (
      epoch: 3,
      request: 'a',
      token: 't',
      startedAt: DateTime.fromMillisecondsSinceEpoch(4),
      network: 'n',
      onDemand: (
        paused: true,
        network: (kind: 'wifi', ssid: 'Home'),
        resumed: false,
      ),
      mcpFault: 'port_taken',
    ));
    expect(record.endOf(1), (epoch: 1, stopped: true, code: null));
    expect(record.endOf(2), (epoch: 2, stopped: false, code: 'tun'));
    expect(record.failure, (
      request: '0123456789abcdef0123456789abcdef',
      code: 'replay',
      message: 'none',
    ));
  });

  test('any sequence ends each reported run once, before what follows', () {
    for (var seed = 0; seed < 400; seed++) {
      final random = Random(seed);
      final runs = TunnelRuns(address: '');
      final ends = <int, String?>{};
      final reported = <int>{};
      int? up;
      int? open;
      var epoch = 0;
      for (var step = 0; step < 60; step++) {
        switch (random.nextInt(4)) {
          case 0 when up == null:
            up = ++epoch;
          case 1 when up != null:
            ends[up] = random.nextBool() ? null : 'tun';
            up = null;
          case 2:
            up = null;
        }
        if (random.nextBool()) {
          continue;
        }
        final vpn = up == null
            ? TunnelVpn.values[random.nextInt(4)]
            : TunnelVpn.connected;
        final events = runs.accept((
          vpn: vpn,
          record: recordOf(up: up, ends: ends),
          ruled: null,
        ), askedToStop: random.nextInt(epoch + 1));
        for (final event in events) {
          switch (event) {
            case TunnelEnd(epoch: final ended):
              expect(ended, open, reason: 'seed $seed');
              open = null;
            case TunnelConnected(:final endpoint):
              expect(open, isNull, reason: 'seed $seed');
              expect(reported.add(endpoint.epoch), isTrue);
              open = endpoint.epoch;
            case TunnelStatus():
              expect(open, isNull, reason: 'seed $seed');
            case TunnelNetworkSeen():
              fail('no system judges here');
          }
        }
        expect(runs.open, open);
      }
    }
  });
  test('a system that judges says what it holds and what it sees', () {
    List<String> see(bool held, String? kind) => [
      for (final event in runs.runs.accept((
        vpn: .disconnected,
        record: null,
        ruled: (
          held: held,
          network: kind == null ? null : (kind: kind, ssid: null),
        ),
      )))
        _name(event),
    ];

    expect(see(false, 'wifi'), ['network wifi', 'down']);
    expect(see(true, 'wifi'), ['down']);
    expect(see(true, 'cellular'), ['network cellular']);
    expect(see(true, null), ['network null']);
    expect(runs.runs.status, const TunnelDisconnected(held: true));
  });
}

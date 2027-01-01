import 'dart:convert';

import 'host.dart';

enum TunnelVpn { disconnected, connecting, connected, disconnecting }

typedef TunnelRunRecord = ({
  int epoch,
  String? request,
  String token,
  DateTime startedAt,
  String network,
  TunnelPause? onDemand,
  String? mcpFault,
});

typedef TunnelEndRecord = ({int epoch, bool stopped, String? code});

typedef TunnelFailureRecord = ({String? request, String code, String message});

/// `run.json`, which the extension alone writes.
final class TunnelRecord {
  final TunnelRunRecord? run;
  final List<TunnelEndRecord> ends;
  final TunnelFailureRecord? failure;

  const TunnelRecord({this.run, this.ends = const [], this.failure});

  static TunnelRecord? tryParse(String text) {
    try {
      return TunnelRecord._of(json.decode(text) as Map<String, Object?>);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  factory TunnelRecord._of(Map<String, Object?> map) => TunnelRecord(
    run: switch (map['run']) {
      null => null,
      final Object value => _runOf(value as Map<String, Object?>),
    },
    ends: [
      for (final end in (map['ends'] as List<Object?>).cast<Map>())
        (
          epoch: end['epoch'] as int,
          stopped: end['reason'] == 'stopped',
          code: end['code'] as String?,
        ),
    ],
    failure: switch (map['failure']) {
      null => null,
      final Object value => _failureOf(value as Map<String, Object?>),
    },
  );

  static TunnelRunRecord _runOf(Map<String, Object?> run) => (
    epoch: run['epoch'] as int,
    request: run['request'] as String?,
    token: run['token'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(run['startedAt'] as int),
    network: run['network'] as String,
    onDemand: switch (run['onDemand']) {
      final Map<String, Object?> found => (
        paused: found['paused'] as bool,
        network: switch (found['network']) {
          final Map<String, Object?> network => (
            kind: network['kind'] as String,
            ssid: network['ssid'] as String?,
          ),
          _ => null,
        },
        resumed: found['resumed'] as bool,
      ),
      _ => null,
    },
    mcpFault: run['mcpFault'] as String?,
  );

  static TunnelFailureRecord _failureOf(Map<String, Object?> failure) => (
    request: failure['request'] as String?,
    code: failure['code'] as String,
    message: failure['message'] as String,
  );

  TunnelEndRecord? endOf(int epoch) =>
      ends.where((end) => end.epoch == epoch).firstOrNull;
}

/// The system's state, then the record: read in that order. The extension
/// writes the record before it lets the state change, so the other order shows
/// a run that stopped as one that was killed.
typedef TunnelSnapshot = ({
  TunnelVpn vpn,
  TunnelRecord? record,
  TunnelRuled? ruled,
});

/// What a system that judges the network says of it; null from any other.
typedef TunnelRuled = ({bool held, TunnelBelow? network});

/// Orders snapshots into what [TunnelHost.events] promises. A snapshot is the
/// present, so any number of changes may be missed between two.
final class TunnelRuns {
  final String address;
  TunnelStatus? _status;
  TunnelNetworkSeen? _seen;
  int? _open;

  TunnelRuns({required this.address});

  TunnelStatus? get status => _status;

  TunnelNetworkSeen? get seen => _seen;

  int? get open => _open;

  List<TunnelEvent> accept(TunnelSnapshot snapshot, {int? askedToStop}) {
    final (:vpn, :record, :ruled) = snapshot;
    final up = vpn == TunnelVpn.connected ? record?.run : null;
    final events = <TunnelEvent>[];
    if (ruled != null && ruled.network != _seen?.network) {
      events.add(_seen = TunnelNetworkSeen(ruled.network));
    }
    if (_open case final open? when open != up?.epoch) {
      if (vpn == TunnelVpn.disconnecting && record?.endOf(open) == null) {
        return events;
      }
      events.add(_endOf(open, record, askedToStop));
      _open = null;
    }
    final status = switch (vpn) {
      _ when up != null => switch (_status) {
        final TunnelConnected held
            when up.epoch == _open &&
                held.onDemand == up.onDemand &&
                held.mcpFault == up.mcpFault =>
          held,
        _ => _connected(up),
      },
      TunnelVpn.connecting => const TunnelConnecting(),
      _ => TunnelDisconnected(held: ruled?.held ?? false),
    };
    if (status != _status) {
      events.add(status);
    }
    _status = status;
    _open = up?.epoch;
    return events;
  }

  TunnelConnected _connected(TunnelRunRecord run) => TunnelConnected(
    (address: address, token: run.token, epoch: run.epoch),
    startedAt: run.startedAt,
    networkRevision: run.network,
    onDemand: run.onDemand,
    mcpFault: run.mcpFault,
  );

  static TunnelEnd _endOf(int epoch, TunnelRecord? record, int? asked) =>
      switch (record?.endOf(epoch)) {
        (stopped: true, epoch: _, code: _) => TunnelStopped(epoch),
        (:final code, stopped: false, epoch: _) => TunnelLost(
          epoch,
          code: code,
        ),
        null when epoch == asked => TunnelStopped(epoch),
        null => TunnelLost(epoch, code: 'killed'),
      };
}

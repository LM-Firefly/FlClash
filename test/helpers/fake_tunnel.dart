import 'dart:async';

import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/network.dart';
import 'package:fl_clash/core/tunnel/snapshot.dart';
import 'package:fl_clash/core/tunnel/snapshot_host.dart';
import 'package:fl_clash/core/usage_spool.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

TunnelConnected connectedAt(int epoch, {String network = ''}) =>
    TunnelConnected(
      (address: 'c.sock', token: 'token-$epoch', epoch: epoch),
      startedAt: DateTime.fromMillisecondsSinceEpoch(epoch),
      networkRevision: network,
    );

TunnelStanding standingOf({
  int mtu = 1500,
  bool statistics = true,
  String? mcp,
}) => TunnelStanding(
  network: TunnelNetwork(
    addresses: const ['198.18.0.1/30'],
    dns: const ['198.18.0.2'],
    routes: const ['0.0.0.0/0'],
    mtu: mtu,
    hijackedDns: const ['0.0.0.0'],
    congestionController: '',
  ),
  httpProxyBypass: null,
  statistics: statistics,
  onDemand: (rules: null, mode: Mode.rule),
  mcp: mcp,
);

TunnelStanding refusedStanding({required Mode mode}) => TunnelStanding(
  network: null,
  httpProxyBypass: null,
  statistics: true,
  onDemand: (rules: null, mode: mode),
);

TunnelRecord recordOf({
  int? up,
  String? request,
  Map<int, String?> ends = const {},
  TunnelFailureRecord? failure,
  String? mcpFault,
}) => TunnelRecord(
  run: up == null
      ? null
      : (
          epoch: up,
          request: request,
          token: 'token-$up',
          startedAt: DateTime.fromMillisecondsSinceEpoch(up),
          network: '',
          onDemand: null,
          mcpFault: mcpFault,
        ),
  ends: [
    for (final MapEntry(key: epoch, value: code) in ends.entries)
      (epoch: epoch, stopped: code == null, code: code),
  ],
  failure: failure,
);

/// Reports only what a test tells it to.
class FakeTunnelPlatform implements TunnelPlatform {
  final String shared;
  // ignore: close_sinks
  final _snapshots = StreamController<TunnelSnapshot>();
  final calls = <String>[];
  final requests = <String>[];
  void Function(String request)? onStart;
  Completer<String> _asked = Completer();
  void Function()? onStop;
  Object? stopError;
  Object? standingError;

  @override
  bool systemJudges = false;

  FakeTunnelPlatform(this.shared, [TunnelVpn vpn = TunnelVpn.disconnected]) {
    report(vpn);
  }

  /// The next start that reaches the system.
  Future<String> get asked => _asked.future;

  void report(TunnelVpn vpn, [TunnelRecord? record, TunnelRuled? ruled]) =>
      _snapshots.add((vpn: vpn, record: record, ruled: ruled));

  @override
  Stream<TunnelSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<String> sharedDirectory() async => shared;

  @override
  Future<void> start(String request, {bool held = false}) async {
    calls.add(held ? 'hold' : 'start');
    requests.add(request);
    _asked.complete(request);
    _asked = Completer();
    onStart?.call(request);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    if (stopError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    onStop?.call();
  }

  @override
  Future<void> resume({required bool on}) async => calls.add('resume $on');

  @override
  Future<void> standingChanged() async {
    calls.add('standing');
    if (standingError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  @override
  Future<void> takeUsage() async => calls.add('usage');

  @override
  Future<ConcordLibrary> openOfflineCore() async =>
      const ConcordLibrary(open: 0, send: 0, close: 0);
}

class FakeUsageSpool implements UsageSpool {
  final kept = <String>[];
  int takes = 0;
  Future<void> Function()? onTake;

  @override
  Future<String> usageDirectory() async => '';

  @override
  Future<void> collectUsage() async {
    takes++;
    await onTake?.call();
  }

  @override
  Future<List<String>> listUsage() async => [...kept];
}

/// Keeps what [TunnelHost] promises about a start and a stop.
class FakeTunnelHost implements TunnelHost {
  final _changes = StreamController<TunnelEvent>.broadcast(sync: true);
  TunnelStatus current;
  int stops = 0;
  int clears = 0;
  final started = <Map<String, Object?>>[];
  final kept = <TunnelStanding>[];
  int nextEpoch = 1;

  /// Holds the starts, as a question to the user does.
  Completer<void>? hold;
  Object? startError;
  Object? stopError;
  Completer<void>? _cancel;

  FakeTunnelHost([this.current = const TunnelDisconnected()]);

  @override
  bool systemJudges = false;

  final resumed = <bool>[];
  final holds = <bool>[];
  final left = <Map<String, Object?>>[];

  void report(TunnelStatus status) {
    current = status;
    _changes.add(status);
  }

  void end(TunnelEnd end) => _changes.add(end);

  void seen(TunnelNetworkSeen seen) => _changes.add(seen);

  void endRun([TunnelEnd Function(int epoch) of = TunnelStopped.new]) {
    if (current case TunnelConnected(:final endpoint)) {
      end(of(endpoint.epoch));
    }
    report(const TunnelDisconnected());
  }

  @override
  Stream<TunnelEvent> get events => Stream.multi((listener) {
    listener.add(current);
    final changes = _changes.stream.listen(listener.addSync);
    listener.onCancel = changes.cancel;
  });

  @override
  Future<void> leave(Future<Map<String, Object?>> Function() compose) async {
    if (current case TunnelDisconnected(held: true)) left.add(await compose());
  }

  @override
  Future<int?> start(Map<String, Object?> apply, {bool held = false}) async {
    started.add(apply);
    holds.add(held);
    if (held) {
      current = const TunnelDisconnected(held: true);
      return null;
    }
    if (current is TunnelConnected) endRun();
    if (hold case final hold?) {
      final cancel = _cancel = Completer();
      report(const TunnelConnecting());
      await Future.any([hold.future, cancel.future]);
      _cancel = null;
      if (cancel.isCompleted) {
        report(const TunnelDisconnected());
        throw const TunnelStartException(
          TunnelStartException.cancelledCode,
          'cancelled',
        );
      }
    }
    if (startError case final error?) {
      report(const TunnelDisconnected());
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    final epoch = nextEpoch++;
    report(connectedAt(epoch, network: kept.last.revision!));
    return epoch;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (stopError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    _cancel?.complete();
    if (current is TunnelConnected) endRun();
  }

  @override
  Future<void> resume({required bool on}) async => resumed.add(on);

  @override
  Future<void> keep(TunnelStanding standing) async => kept.add(standing);

  @override
  Future<void> clear() async {
    await stop();
    kept.clear();
    clears++;
  }

  @override
  final FakeUsageSpool usage = FakeUsageSpool();

  @override
  Future<ConcordLibrary> openOfflineCore() async =>
      const ConcordLibrary(open: 0, send: 0, close: 0);
}

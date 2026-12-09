part of '../action.dart';

const usageLastTimeout = Duration(seconds: 1);

@Riverpod(keepAlive: true)
class UsageAction extends _$UsageAction {
  Future<void> _queue = Future.value();
  bool _closed = false;

  /// A close accepted and not yet delivered: no take is sent before it.
  bool _stopOwed = false;

  @override
  void build() {}

  /// One answer holds only part of what the Core has, and a moving connection never empties it.
  Future<void> collect() {
    final step = _serviceStep();
    if (step != null) {
      return step;
    }
    final session = _readySession;
    return _enqueue(() => _collect(session: session));
  }

  /// On Android an exit leaves the Core running and a run's end has the service take.
  Future<void> collectLast() {
    final spool = service;
    final session = spool == null ? _readySession : null;
    return _enqueue(
      () => spool != null ? _storeKept(spool) : _takeTwice(session),
    ).timeout(usageLastTimeout, onTimeout: () {});
  }

  /// With a session ready as the close is accepted, the two takes are for it and end with it.
  Future<void> end() {
    final step = _serviceStep();
    if (step != null) {
      return step;
    }
    final session = _readySession;
    if (session == null) {
      return stop();
    }
    var ran = false;
    return _enqueue(() async {
      ran = true;
      try {
        await _collect(session: session, closing: true);
        await _collect(session: session, closing: true);
      } finally {
        _stopOwed = true;
        await _deliverStop();
      }
    }).whenComplete(() {
      _stopOwed = _stopOwed || !ran;
    });
  }

  Future<void> stop() {
    final step = _serviceStep();
    if (step != null) {
      return step;
    }
    _stopOwed = true;
    return _enqueue(_deliverStop);
  }

  Future<void> close() => _queue = _queue.then((_) => _closed = true);

  /// The first may only answer a batch left over from before.
  Future<void> _takeTwice(int? session) async {
    await _collect(session: session);
    await _collect(session: session);
  }

  int? get _readySession => ref.read(coreStatusProvider) == CoreStatus.connected
      ? ref.read(coreHandlerProvider).api.readySession
      : null;

  Future<void> _enqueue(Future<void> Function() step) {
    return _queue = _queue.then((_) async {
      if (_closed ||
          !ref.mounted ||
          ref.read(coreStatusProvider) != CoreStatus.connected) {
        return;
      }
      try {
        await step();
      } catch (error) {
        commonPrint.log(
          'usage collection failed: ${compactError(error)}',
          logLevel: coreFailureLogLevel(error),
        );
      }
    });
  }

  Future<void> _collect({int? session, bool closing = false}) async {
    await _deliverStop();
    final api = ref.read(coreHandlerProvider).api;
    if (!(closing || ref.read(appSettingProvider).trafficStatistics) ||
        (session != null && api.readySession != session)) {
      return;
    }
    final batch = await api.takeUsage();
    if (batch.id != 0) {
      await usageDatabase.ingest(batch.id, _samples(batch));
      await api.ackUsage(batch.id);
    }
  }

  Future<void>? _serviceStep() {
    final spool = service;
    return spool == null ? null : _enqueue(() => _collectKept(spool));
  }

  Future<void> _collectKept(Service spool) async {
    try {
      await spool.collectUsage();
    } finally {
      await _storeKept(spool);
    }
  }

  Future<void> _deliverStop() async {
    if (!_stopOwed) {
      return;
    }
    _stopOwed = false;
    try {
      await ref.read(coreHandlerProvider).api.stopUsage();
    } catch (_) {
      _stopOwed = true;
      rethrow;
    }
  }

  Future<void> _storeKept(Service spool) async {
    for (
      var kept = await spool.headUsage();
      kept != null;
      kept = await spool.headUsage()
    ) {
      final batch = await _parse(kept);
      if (batch != null) {
        await usageDatabase.ingest(batch.id, batch.samples);
      }
      await spool.dropUsage(kept.file);
    }
  }

  Future<_Kept?> _parse(SpooledUsage kept) async {
    try {
      return kept.batch.length < coreOffloadBytes
          ? _decode(kept.batch)
          : await Isolate.run(() => _decode(kept.batch));
    } catch (error) {
      commonPrint.log(
        'usage batch ${kept.file} dropped: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      return null;
    }
  }
}

typedef _Kept = ({int id, List<UsageSample> samples});

_Kept _decode(String text) {
  final batch = UsageBatch.fromJson(json.decode(text) as Map<String, Object?>);
  return (id: batch.id, samples: _samples(batch));
}

List<UsageSample> _samples(UsageBatch batch) => [
  for (final entry in batch.entries)
    UsageSample(
      slot: DateTime.fromMillisecondsSinceEpoch(entry.slot, isUtc: true),
      app: entry.app,
      domain: entry.domain,
      host: entry.host,
      node: entry.node,
      direct: entry.direct,
      up: entry.up,
      down: entry.down,
    ),
];

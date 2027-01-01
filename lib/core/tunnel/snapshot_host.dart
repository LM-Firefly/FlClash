import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/usage_spool.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:path/path.dart' as p;

import 'host.dart';
import 'network.dart';
import 'snapshot.dart';
import 'usage.dart';

/// Longer than the extension allows itself, so its own reason arrives first.
const tunnelStartTimeout = Duration(seconds: 70);
const tunnelStopTimeout = Duration(seconds: 15);
const _lastUsageTimeout = Duration(seconds: 5);

/// Reports facts and draws no conclusion from them.
abstract interface class TunnelPlatform {
  /// The present first, then again after every change, read on one queue.
  Stream<TunnelSnapshot> get snapshots;

  bool get systemJudges;

  /// Returns once the system took the request, after any consent it asks for.
  /// Fails with a [TunnelStartException] only.
  /// [request] is what a start or failure record then carries.
  /// A snapshot read after the request was taken comes before this returns, or
  /// a stop would go by the one from before it.
  Future<void> start(String request, {bool held = false});

  /// Also ends a start under way. Does not wait.
  Future<void> stop();

  /// Returns once the extension was told.
  Future<void> resume({required bool on});

  Future<String> sharedDirectory();

  Future<void> standingChanged();

  /// Returns once the extension has kept what its Core had.
  Future<void> takeUsage();

  Future<ConcordLibrary> openOfflineCore();
}

/// The files the app hands to the extension. Each appears whole or not at all.
final class TunnelFiles {
  static const _startPrefix = 'start-';

  final Directory _directory;
  final _writes = SerialTaskScheduler();
  String? _standing;

  TunnelFiles(String shared) : _directory = Directory(p.join(shared, 'tunnel'));

  Directory get usage => Directory(p.join(_directory.path, 'usage'));

  File get standing => File(p.join(_directory.path, 'standing.json'));

  File start(String request) =>
      File(p.join(_directory.path, '$_startPrefix$request.json'));

  Future<void> keep(TunnelStanding value) => _writes.run(() async {
    var made = value.toJson();
    if (value.network == null) {
      if (!await standing.exists()) return;
      final kept = json.decode(await standing.readAsString()) as Map;
      made = {
        'network': kept['network'],
        'revision': kept['revision'],
        ...made,
      };
    }
    final text = json.encode(made);
    if (text == _standing) {
      return;
    }
    await standing.writeAsStringAtomically(text);
    _standing = text;
  });

  Future<void> clear() => _writes.run(() async {
    _standing = null;
    await _directory.safeDelete(recursive: true);
  });

  /// Only the id of a file already in place is returned, so the extension
  /// cannot be sent to one that is not. Inputs no start took are removed.
  Future<String> offer(Map<String, Object?> apply) => _writes.run(() async {
    final random = Random.secure();
    final request = [
      for (var index = 0; index < 16; index++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    await _withdraw();
    await start(request).writeAsStringAtomically(json.encode({'apply': apply}));
    return request;
  });

  Future<void> withdraw() => _writes.run(_withdraw);

  Future<void> _withdraw() async {
    if (!await _directory.exists()) return;
    await for (final entry in _directory.list()) {
      if (entry is File && p.basename(entry.path).startsWith(_startPrefix)) {
        await entry.safeDelete();
      }
    }
  }
}

final class SnapshotTunnelHost implements TunnelHost {
  final TunnelPlatform _platform;
  final Duration _startTimeout;
  final Duration _stopTimeout;
  final _commands = SerialTaskScheduler();
  // ignore: close_sinks
  final _events = StreamController<TunnelEvent>.broadcast(sync: true);
  // ignore: close_sinks
  final _snapshots = StreamController<TunnelSnapshot>.broadcast(sync: true);
  late final Future<({TunnelRuns runs, TunnelFiles files})> _attached =
      _attach();
  TunnelRuns? _runs;
  TunnelSnapshot? _last;
  int? _askedToStop;

  String? _told;

  final _cancels = <Completer<void>>{};

  SnapshotTunnelHost(
    this._platform, {
    Duration startTimeout = tunnelStartTimeout,
    Duration stopTimeout = tunnelStopTimeout,
  }) : _startTimeout = startTimeout,
       _stopTimeout = stopTimeout;

  Future<({TunnelRuns runs, TunnelFiles files})> _attach() async {
    final shared = await _platform.sharedDirectory();
    final runs = _runs = TunnelRuns(address: p.join(shared, 'c.sock'));
    final files = TunnelFiles(shared);
    _platform.snapshots.listen((snapshot) {
      final wasUp = _last?.vpn == TunnelVpn.connected;
      _accept(runs, snapshot);
      // An extension on its way up reads what is kept, but cannot be told yet
      // that it changed since.
      if (!wasUp && snapshot.vpn == TunnelVpn.connected) _told = null;
      unawaited(_tell(files).catchError(_logged));
    });
    return (runs: runs, files: files);
  }

  void _accept(TunnelRuns runs, TunnelSnapshot snapshot) {
    final events = runs.accept(snapshot, askedToStop: _askedToStop);
    _last = snapshot;
    events.forEach(_events.add);
    _snapshots.add(snapshot);
    final ended = snapshot.record != null && events.any((e) => e is TunnelEnd);
    if (snapshot.vpn == TunnelVpn.connected && runs.open == null && !ended) {
      commonPrint.log(
        'The tunnel is up with no record of its run',
        logLevel: LogLevel.error,
      );
      unawaited(_platform.stop().catchError(_logged));
    }
  }

  Future<void> _tell(TunnelFiles files) async {
    final standing = files._standing;
    // A system that judges holds the rules, whether or not anything runs.
    final isHeard = systemJudges || _last?.vpn == TunnelVpn.connected;
    if (standing == null || standing == _told || !isHeard) return;
    _told = standing;
    try {
      await _platform.standingChanged();
    } catch (_) {
      if (_told == standing) _told = null;
      rethrow;
    }
  }

  static void _logged(Object error) => commonPrint.log(
    'Asking the system of the tunnel: ${compactError(error)}',
    logLevel: LogLevel.warning,
  );

  @override
  Stream<TunnelEvent> get events => Stream.multi((listener) {
    if (_runs?.seen case final seen?) {
      listener.add(seen);
    }
    if (_runs?.status case final status?) {
      listener.add(status);
    }
    final events = _events.stream.listen(listener.addSync);
    listener.onCancel = events.cancel;
    _attached.then((_) {}, onError: listener.addError).ignore();
  });

  Future<void> _until(bool Function(TunnelSnapshot snapshot) reached) async {
    await _attached;
    if (_last case final last? when reached(last)) {
      return;
    }
    await _snapshots.stream.firstWhere(reached);
  }

  /// One the system holds down still has to be stopped, or it starts again.
  static bool _isDown(TunnelSnapshot snapshot) =>
      snapshot.vpn == TunnelVpn.disconnected && !_isHeld(snapshot);

  static bool _isHeld(TunnelSnapshot snapshot) => snapshot.ruled?.held ?? false;

  @override
  bool get systemJudges => _platform.systemJudges;

  @override
  Future<int?> start(Map<String, Object?> apply, {bool held = false}) {
    final cancel = Completer<void>();
    _cancels.add(cancel);
    return _commands
        .run(() => _start(apply, cancel, held: held))
        .whenComplete(() => _cancels.remove(cancel));
  }

  static const _cancelled = TunnelStartException(
    TunnelStartException.cancelledCode,
    'The start was cancelled',
  );

  /// A run the system began may be seen only once a start reaches it instead.
  Future<int?> _start(
    Map<String, Object?> apply,
    Completer<void> cancel, {
    required bool held,
  }) async {
    final (runs: _, :files) = await _attached;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (cancel.isCompleted) {
        throw _cancelled;
      }
      await _takeDown();
      final id = await files.offer(apply);
      if (cancel.isCompleted) {
        throw _cancelled;
      }
      if (held) {
        await _platform.start(id, held: true);
        return null;
      }
      if (await _ask(id, cancel) case (:final epoch)) {
        return epoch;
      }
    }
    throw const TunnelStartException('ended', 'Another run took its place');
  }

  /// One that fails leaves nothing: what is there is older than the choice.
  @override
  Future<void> leave(Future<Map<String, Object?>> Function() compose) {
    final cancel = Completer<void>();
    _cancels.add(cancel);
    bool isWanted() => !cancel.isCompleted && _isHeld(_last!);
    return _commands
        .run(() async {
          final (runs: _, :files) = await _attached;
          await _until((_) => true);
          if (!isWanted()) return;
          try {
            final apply = await Future.any([
              compose(),
              cancel.future.then((_) => null),
            ]);
            if (apply != null && isWanted()) await files.offer(apply);
          } catch (_) {
            await files.withdraw();
            rethrow;
          }
        })
        .whenComplete(() => _cancels.remove(cancel));
  }

  /// Null when the run that came up answers another request.
  Future<({int? epoch})?> _ask(String id, Completer<void> cancel) async {
    final outcome = _outcomeOf(id);
    try {
      await _platform.start(id);
      final run = await Future.any([
        outcome.run,
        cancel.future.then((_) => null),
      ]).timeout(_startTimeout);
      if (!cancel.isCompleted || run?.epoch != null) {
        return run;
      }
      await _end();
      throw _cancelled;
    } on TunnelStartException catch (error) {
      if (systemJudges && !error.cancelled) {
        await _platform.stop().catchError(_logged);
      }
      rethrow;
    } on TimeoutException {
      await _platform.stop().catchError(_logged);
      throw const TunnelStartException(
        TunnelStartException.timeoutCode,
        'The system did not answer in time',
      );
    } finally {
      await outcome.cancel();
    }
  }

  /// A system that was down when asked still says so for a moment, so being
  /// down counts as a failure only after it was seen connecting.
  ({Future<({int? epoch})?> run, Future<void> Function() cancel}) _outcomeOf(
    String id,
  ) {
    final outcome = Completer<({int? epoch})?>()..future.ignore();
    var connecting = false;
    final subscription = _snapshots.stream.listen((snapshot) {
      if (outcome.isCompleted) {
        return;
      }
      final (:vpn, :record, ruled: _) = snapshot;
      connecting = connecting || vpn == TunnelVpn.connecting;
      if (record?.failure case final failure? when failure.request == id) {
        outcome.completeError(
          TunnelStartException(failure.code, failure.message),
          StackTrace.current,
        );
      } else if (record?.run case final run? when vpn == TunnelVpn.connected) {
        outcome.complete(run.request == id ? (epoch: run.epoch) : null);
      } else if (connecting && _isHeld(snapshot)) {
        outcome.complete((epoch: null));
      } else if (connecting && _isDown(snapshot)) {
        outcome.completeError(
          const TunnelStartException('ended', 'The tunnel did not come up'),
          StackTrace.current,
        );
      }
    });
    return (run: outcome.future, cancel: subscription.cancel);
  }

  /// A start under way holds the queue, so it is cancelled from outside it.
  @override
  Future<void> stop() => _afterStarts(_takeDown);

  Future<void> _afterStarts(Future<void> Function() command) {
    for (final start in _cancels) {
      if (!start.isCompleted) {
        start.complete();
      }
    }
    return _commands.run(command);
  }

  @override
  Future<void> clear() => _afterStarts(() async {
    await _takeDown();
    await (await _attached).files.clear();
    _told = null;
  });

  Future<void> _takeDown() async {
    await _until((_) => true);
    if (!_isDown(_last!)) {
      await _end();
    }
  }

  Future<void> _end() async {
    _askedToStop = (await _attached).runs.open;
    try {
      await _platform.stop();
    } catch (_) {
      _askedToStop = null;
      rethrow;
    }
    await _untilDown();
  }

  Future<void> _untilDown() => _until(
    _isDown,
  ).timeout(_stopTimeout, onTimeout: () => throw const TunnelStopTimeout());

  @override
  Future<void> resume({required bool on}) => _platform.resume(on: on);

  @override
  Future<void> keep(TunnelStanding standing) async {
    final (runs: _, :files) = await _attached;
    await files.keep(standing);
    await _tell(files);
  }

  @override
  late final UsageSpool usage = TunnelUsage(
    directory: () async => TunnelFiles(await _platform.sharedDirectory()).usage,
    take: _platform.takeUsage,
    untilLastKept: () => _until(
      (snapshot) => snapshot.vpn != TunnelVpn.disconnecting,
    ).timeout(_lastUsageTimeout, onTimeout: () {}),
  );

  @override
  Future<ConcordLibrary> openOfflineCore() => _platform.openOfflineCore();
}

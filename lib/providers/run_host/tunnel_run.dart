import 'dart:async';

import 'package:fl_clash/host/here.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/network.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/run_host/run_host.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The run of a Core in a VPN extension. The system says what runs, which the
/// app tells the host; during a start or a stop, only once that is over, and
/// until then the host is told which of the two was asked.
final class TunnelRun implements RunHost {
  TunnelRun(
    this._ref,
    this._host,
    this._here, {
    required void Function(String? code) onLost,
  }) : _onLost = onLost;

  final Ref _ref;
  final TunnelHost _host;

  /// Answers what is asked of a Core while the extension's does not run.
  final CoreHere _here;
  final void Function(String? code) _onLost;
  Future<void>? _observing;
  bool _connecting = false;

  /// The system holds the tunnel down on demand.
  bool _held = false;

  _Command? _command;

  ({int epoch, int number})? _started;

  TunnelConnected? get _up => _ref.read(tunnelUpProvider);

  /// Completes with the first status, which may be a run to take over.
  Future<void> _observe() => _observing ??= () {
    final first = Completer<void>();
    final events = _host.events.listen(
      (event) {
        if (!first.isCompleted) first.complete();
        _onEvent(event);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!first.isCompleted) first.completeError(error, stackTrace);
      },
    );
    // The connection may be dead by the time the app is back.
    final lifecycle = AppLifecycleListener(
      onResume: () {
        _report();
        _keep(_ref.read(tunnelStandingProvider));
      },
    );
    _ref
      ..listen(
        runStateProvider.select((run) => run.configEdits),
        (_, _) => _leaveAgain(),
      )
      ..onDispose(events.cancel)
      ..onDispose(lifecycle.dispose)
      ..listen(
        tunnelStandingProvider,
        (_, next) => _keep(next),
        fireImmediately: true,
      );
    return first.future;
  }();

  void _keep(AsyncValue<TunnelStanding?> standing) {
    if (standing case AsyncData(:final value?)) {
      unawaited(globalState.safeRun(() => _host.keep(value)));
    }
  }

  void _onEvent(TunnelEvent event) {
    if (!_ref.mounted) return;
    if (event case TunnelNetworkSeen(:final network)) {
      final told = host.client.reportNetwork(network);
      unawaited(globalState.safeRun(() => told));
      return;
    }
    _connecting = event is TunnelConnecting;
    if (event is TunnelStatus) {
      _held = event is TunnelDisconnected && event.held;
    }
    switch (event) {
      case TunnelConnected():
        _ref.read(tunnelUpProvider.notifier).value = event;
        _report();
      case TunnelEnd(:final epoch) when epoch == _up?.endpoint.epoch:
        _ref.read(tunnelUpProvider.notifier).value = null;
        unawaited(_ref.read(usageActionProvider.notifier).storeKept());
        // The status after it says whether the system now holds the tunnel.
        _host.systemJudges ? scheduleMicrotask(_report) : _report();
        if (event case TunnelLost(:final code)) _onLost(code);
      case TunnelEnd() || TunnelDisconnected():
        _report();
      case TunnelConnecting() || TunnelNetworkSeen():
    }
  }

  void _leaveAgain() {
    if (!_host.systemJudges) return;
    final left = _host.leave(() async {
      await _here.attach();
      return (await host.client.composeConfig()).apply;
    });
    unawaited(globalState.safeRun(() => left));
  }

  void _report() {
    if (!_ref.mounted || _command != null) return;
    final up = _up;
    final started = _started;
    final told = host.client.reportRun(
      startedAt: up?.startedAt,
      tunnelUp: up != null,
      startedWith: started != null && started.epoch == up?.endpoint.epoch
          ? started.number
          : null,
      endpoint: up == null
          ? null
          : TunnelAddress(
              address: up.endpoint.address,
              token: up.endpoint.token,
            ),
      onDemand: up?.onDemand,
      held: _host.systemJudges ? _held : null,
    );
    unawaited(globalState.safeRun(() => told));
  }

  @override
  Future<void> open() async {
    await globalState.safeRun(_observe);
    await _here.attach();
  }

  /// A start may wait for the user's consent, so the app does not wait for it.
  @override
  Future<void> restore({required bool autoRun}) async {
    if (_up != null) return;
    unawaited(_ref.read(usageActionProvider.notifier).storeKept());
    if (autoRun && !_connecting && !_held) {
      unawaited(globalState.safeRun(() => setRunning(true)));
    }
  }

  @override
  Future<void> setRunning(bool running) async {
    await _observe();
    if (!running) return _run(_host.stop, isStart: false);
    if (_command?.isStart ?? (_up != null || _held)) return;
    await _begin();
  }

  @override
  Future<void> resume({required bool on}) =>
      _host.systemJudges ? host.client.resumeRun(on: on) : _host.resume(on: on);

  /// The host ends the run there is before it starts the next.
  @override
  Future<void> restartCore() async {
    await _observe();
    await _begin();
  }

  Future<void> restartFrom(TunnelRestartTarget target) async {
    if (_up?.endpoint.epoch == target.epoch && _command == null) await _begin();
  }

  Future<void> _begin() => _run(isStart: true, () async {
    final command = _command;
    await _here.attach();
    final edits = _ref.read(runStateProvider).configEdits;
    final (:number, :apply, :options, :pausesHere) = await host.client
        .composeConfig();
    if (tunnelRefusalOf(options.tunnel) case final refusal?) throw refusal;
    await _host.keep(standingOf(_ref.read, options));
    if (!identical(_command, command)) return;
    try {
      final epoch = await _host.start(
        apply,
        held: _host.systemJudges && pausesHere,
      );
      _started = epoch == null ? null : (epoch: epoch, number: number);
      if (epoch == null && _ref.read(runStateProvider).configEdits != edits) {
        _leaveAgain();
      }
    } on TunnelStartException catch (error) {
      if (identical(_command, command) && !error.cancelled) rethrow;
    }
  });

  Future<void> _run(
    Future<void> Function() act, {
    required bool isStart,
  }) async {
    final command = _command = _Command(isStart: isStart);
    _ref.read(coreStopReasonProvider.notifier).value = null;
    final told = host.client.reportPendingRun(running: isStart);
    unawaited(globalState.safeRun(() => told));
    try {
      await act();
    } finally {
      if (identical(_command, command) && _ref.mounted) {
        _command = null;
        _report();
      }
    }
  }
}

/// Told apart by identity: a later one takes over from one still under way.
final class _Command {
  _Command({required this.isStart});

  final bool isStart;
}

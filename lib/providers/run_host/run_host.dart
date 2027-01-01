import 'package:fl_clash/host/here.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';

typedef TunnelRestartTarget = ({int epoch, String network});

abstract interface class RunHost {
  Future<void> open();

  /// Takes over the run the system kept, or starts one with [autoRun].
  Future<void> restore({required bool autoRun});

  Future<void> setRunning(bool running);

  Future<void> resume({required bool on});

  Future<void> restartCore();
}

final class ListenerRun implements RunHost {
  final CoreHere? _core;

  const ListenerRun([this._core]);

  @override
  Future<void> open() async => _core?.attach();

  @override
  Future<void> restore({required bool autoRun}) async {}

  @override
  Future<void> setRunning(bool running) =>
      running ? host.client.startRun() : host.client.stopRun();

  @override
  Future<void> resume({required bool on}) => host.client.resumeRun(on: on);

  @override
  Future<void> restartCore() => _core?.restart() ?? host.client.restartCore();
}

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host.dart' show idleRun;

/// An idle run but for [changes].
RunStatus runWith(JsonMap changes) =>
    RunStatus.fromJson({...idleRun, ...changes});

/// The run a test shows, with no host behind it.
class ShownRun extends RunState {
  int _session = 0;

  @override
  RunStatus build() => RunStatus.fromJson(idleRun);

  /// Shows an idle run but for [changes].
  void show(JsonMap changes) => state = runWith(changes);

  /// Each time it is connected is another session.
  void showCore(CoreStatus core, [JsonMap changes = const {}]) => show({
    'core': core.name,
    'session': core == CoreStatus.connected ? ++_session : _session,
    ...changes,
  });
}

extension ShownRunOf on ProviderContainer {
  /// Shows a run that has lasted [time], or none.
  void showRunTime(int? time, {CoreStatus? core}) {
    final run = read(runStateProvider.notifier);
    run.state = runWith({
      'core': run.state.core.name,
      'session': run.state.session,
      'running': time != null,
    });
    read(runTimeProvider.notifier).value = time;
    if (core != null) read(coreStatusProvider.notifier).value = core;
  }

  ShownRun get shownRun => read(runStateProvider.notifier) as ShownRun;
}

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CorePhase { stopped, starting, idle, paused, unconfigured, running }

final corePhaseProvider = Provider.autoDispose<CorePhase>((ref) {
  final pendingRun = ref.watch(
    runStateProvider.select((run) => run.pendingRun),
  );
  if (pendingRun == false) return CorePhase.idle;
  final isStartPending = pendingRun ?? false;
  return switch (ref.watch(heldCoreStatusProvider)) {
    // With its Core in an extension the app has none before a start, which is
    // no failure unless a run was lost; one that is up is being connected to.
    CoreStatus.disconnected
        when ref.watch(coreHostingProvider) is TunnelHosting =>
      isStartPending || ref.watch(tunnelUpProvider) != null
          ? CorePhase.starting
          : ref.watch(coreStopReasonProvider) == null
          ? CorePhase.idle
          : CorePhase.stopped,
    CoreStatus.disconnected => CorePhase.stopped,
    CoreStatus.connecting => CorePhase.starting,
    CoreStatus.connected when !ref.watch(isStartProvider) =>
      isStartPending ? CorePhase.starting : CorePhase.idle,
    CoreStatus.connected when ref.watch(runPausedProvider) => CorePhase.paused,
    CoreStatus.connected =>
      ref.watch(
            runStateProvider.select((run) => run.applied is AppliedFallback),
          )
          ? CorePhase.unconfigured
          : CorePhase.running,
  };
});

enum TakeoverKind {
  proxy,
  tun;

  DashboardSwitchKind get switchKind => switch (this) {
    proxy => DashboardSwitchKind.systemProxy,
    tun => DashboardSwitchKind.tun,
  };

  Takeover of(RunStatus run) => switch (this) {
    proxy => run.proxy,
    tun => run.tun,
  };

  Future<void> retry() => switch (this) {
    proxy => host.client.retryProxy(),
    tun => host.client.retryTun(),
  };
}

/// Whether the system goes by FlClash, whatever the switch says; the ones
/// after [failed] are switched on and wait for the Core.
enum TakeoverPhase { off, pending, on, failed, unstarted, paused, unconfigured }

final takeoverWantedProvider = Provider.autoDispose.family<bool, TakeoverKind>(
  (ref, kind) => switch (kind) {
    TakeoverKind.proxy => ref.watch(
      networkSettingProvider.select((state) => state.systemProxy),
    ),
    TakeoverKind.tun => ref.watch(
      patchClashConfigProvider.select((state) => state.tun.enable),
    ),
  },
);

final takeoverPhaseProvider = Provider.autoDispose
    .family<TakeoverPhase, TakeoverKind>((ref, kind) {
      final wanted = ref.watch(takeoverWantedProvider(kind));
      // The host leaves a takeover pending while the Core runs the empty
      // config, so the Core's phase comes before it.
      final core = ref.watch(corePhaseProvider);
      if (core != CorePhase.running) {
        return switch (core) {
          _ when !wanted => TakeoverPhase.off,
          CorePhase.paused => TakeoverPhase.paused,
          CorePhase.unconfigured => TakeoverPhase.unconfigured,
          _ => TakeoverPhase.unstarted,
        };
      }
      final (state, ready) = ref.watch(
        runStateProvider.select((run) => (kind.of(run), run.ready)),
      );
      return switch (state) {
        TakeoverOn() when ready => TakeoverPhase.on,
        _ when !wanted => TakeoverPhase.off,
        TakeoverOff() => TakeoverPhase.off,
        TakeoverOn() || TakeoverPending() => TakeoverPhase.pending,
        TakeoverFailed() => TakeoverPhase.failed,
      };
    });

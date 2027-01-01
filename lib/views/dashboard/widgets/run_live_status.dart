import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/on_demand.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_builtin.dart';
import 'live_status_figure.dart';
import 'run_phase.dart';
import 'switch_kind.dart';

final _connectionCountProvider = Provider.autoDispose<int>((ref) {
  ref.refreshWhileVisible(const Duration(seconds: 1));
  return ref.read(connectionBookProvider).count;
});

final _coreMemoryProvider = FutureProvider.autoDispose<int>((ref) async {
  final api = ref.watch(coreHandlerProvider).api;
  try {
    return (await api.stats(view: StatsView.summary)).rss;
  } finally {
    if (ref.mounted) ref.refreshWhileVisible(const Duration(seconds: 2));
  }
}, retry: (_, _) => null);

/// The apps whose connections came in through the TUN, or how many those
/// connections are where the system names no app.
final _tunUseProvider = Provider.autoDispose<({bool named, int count})>((ref) {
  ref.refreshWhileVisible(const Duration(seconds: 1));
  final apps = <String>{};
  var connections = 0;
  for (final tracker in ref.read(connectionBookProvider).open) {
    final metadata = tracker.metadata;
    if (metadata.inboundType != 'Tun') continue;
    connections++;
    final app = metadata.processPath.isEmpty
        ? metadata.process
        : metadata.processPath;
    if (app.isNotEmpty) apps.add(app);
  }
  return apps.isEmpty && connections > 0
      ? (named: false, count: connections)
      : (named: true, count: apps.length);
});

LiveStatusMark _markOf(
  FigureTone tone,
  String text,
  ColorScheme colorScheme,
  Color neutral,
) => (
  text: text,
  dot: tone.dotOf(colorScheme, neutral),
  ink: tone.markInkOf(colorScheme),
);

LiveStatusAction _neutralAction(
  BuildContext context,
  LiveStatusCardScope scope,
  String label,
  VoidCallback onPressed,
) => (
  label: label,
  onPressed: onPressed,
  background: scope.neutral,
  foreground: context.colorScheme.onSurface,
);

LiveStatusAction _primaryAction(
  BuildContext context,
  LiveStatusCardScope scope,
  String label,
  VoidCallback onPressed,
) => (
  label: label,
  onPressed: onPressed,
  background: context.colorScheme.primary,
  foreground: context.colorScheme.onPrimary,
);

/// The system proxy or the TUN as it is in effect, whatever its switch says.
final class TakeoverStatus extends LiveStatus {
  const TakeoverStatus(this.kind, this.phase);

  final TakeoverKind kind;
  final TakeoverPhase phase;

  @override
  Object get key => kind;

  FigureTone get _tone => switch (phase) {
    TakeoverPhase.on => FigureTone.on,
    TakeoverPhase.pending => FigureTone.pending,
    TakeoverPhase.failed => FigureTone.failed,
    TakeoverPhase.off ||
    TakeoverPhase.unstarted ||
    TakeoverPhase.paused ||
    TakeoverPhase.unconfigured => FigureTone.off,
  };

  String nameOf(BuildContext context) => phase != TakeoverPhase.failed
      ? kind.switchKind.label(context)
      : switch (kind) {
          TakeoverKind.proxy => context.appLocalizations.systemProxyDown,
          TakeoverKind.tun => context.appLocalizations.tunDown,
        };

  String stateOf(AppLocalizations appLocalizations) => switch (phase) {
    TakeoverPhase.off => appLocalizations.disabled,
    TakeoverPhase.pending => appLocalizations.turningOn,
    TakeoverPhase.on => appLocalizations.inEffect,
    TakeoverPhase.failed when kind == TakeoverKind.tun =>
      appLocalizations.notRunning,
    TakeoverPhase.failed ||
    TakeoverPhase.unstarted ||
    TakeoverPhase.paused ||
    TakeoverPhase.unconfigured => appLocalizations.notInEffect,
  };

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.warningFill,
      content: colorScheme.onWarningFill,
      label: nameOf(context),
      glyph: GlyphIcon(switch (kind) {
        TakeoverKind.proxy => AppGlyphs.warning,
        TakeoverKind.tun => AppGlyphs.tunFailed,
      }, fill: 1),
    );
  }

  @override
  LiveStatusMark markOf(BuildContext context, Color neutral) => _markOf(
    _tone,
    stateOf(context.appLocalizations),
    context.colorScheme,
    neutral,
  );

  String _bodyOf(AppLocalizations appLocalizations, Takeover takeover) {
    final tun = kind == TakeoverKind.tun;
    return switch (phase) {
      TakeoverPhase.on =>
        tun ? appLocalizations.tunOnDesc : appLocalizations.systemProxyOnDesc,
      TakeoverPhase.off =>
        tun ? appLocalizations.tunOffDesc : appLocalizations.systemProxyOffDesc,
      TakeoverPhase.pending =>
        tun
            ? appLocalizations.tunPendingDesc
            : appLocalizations.systemProxyPendingDesc,
      TakeoverPhase.failed => _reasonOf(appLocalizations, takeover),
      TakeoverPhase.unstarted => appLocalizations.onAfterStartDesc,
      TakeoverPhase.paused => appLocalizations.onWhilePausedDesc,
      TakeoverPhase.unconfigured => appLocalizations.onWithoutConfigDesc,
    };
  }

  String _reasonOf(AppLocalizations appLocalizations, Takeover takeover) {
    final why = takeover.why;
    return switch (kind) {
      TakeoverKind.proxy when why?.code == 'proxy_needs_admin' =>
        appLocalizations.systemProxyAdminDesc,
      TakeoverKind.proxy => appLocalizations.systemProxyFailed(
        why?.message ?? '',
      ),
      TakeoverKind.tun => switch (why) {
        RunFailure(:final fault?) => fault.reasonLabel,
        RunFailure(code: 'damaged_install') =>
          appLocalizations.tunHelperMissingDesc,
        RunFailure(code: 'not_own_data') => appLocalizations.tunNotOwnDataDesc,
        _ => appLocalizations.tunRefusedDesc,
      },
    };
  }

  LiveStatusAction? _action(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
    Takeover takeover,
  ) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    if (phase == TakeoverPhase.pending) return null;
    if (phase == TakeoverPhase.failed) {
      final refused = takeover.why?.code == 'not_authorized';
      return (
        label: refused
            ? appLocalizations.authorizeAgain
            : appLocalizations.retry,
        onPressed: () => unawaited(globalState.safeRun(kind.retry)),
        background: colorScheme.warningFill,
        foreground: colorScheme.onWarningFill,
      );
    }
    return ref.watch(takeoverWantedProvider(kind))
        ? _neutralAction(
            context,
            scope,
            appLocalizations.turnOff,
            () => kind.switchKind.change(ref, false),
          )
        : _primaryAction(
            context,
            scope,
            appLocalizations.turnOn,
            () => kind.switchKind.change(ref, true),
          );
  }

  @override
  LiveStatusLanding landingOf(BuildContext context, Color neutral) =>
      switch (kind) {
        TakeoverKind.proxy => FigureArt.proxy,
        TakeoverKind.tun => FigureArt.tunnel,
      }.landingOf(
        _tone,
        context.colorScheme,
        neutral,
        tall: phase == TakeoverPhase.pending,
      );

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final appLocalizations = context.appLocalizations;
    final takeover = ref.watch(runStateProvider.select(kind.of));
    return (
      hero: _TakeoverHero(kind: kind, tone: _tone, neutral: scope.neutral),
      title: kind.switchKind.label(context),
      body: _bodyOf(appLocalizations, takeover),
      action: _action(context, ref, scope, takeover),
      ask: null,
    );
  }
}

class _TakeoverHero extends ConsumerWidget {
  const _TakeoverHero({
    required this.kind,
    required this.tone,
    required this.neutral,
  });

  final TakeoverKind kind;
  final FigureTone tone;
  final Color neutral;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    if (kind == TakeoverKind.proxy) {
      return LiveStatusFigureHero(
        art: FigureArt.proxy,
        tone: tone,
        neutral: neutral,
        label: appLocalizations.port,
        value:
            '${ref.watch(patchClashConfigProvider.select((s) => s.mixedPort))}',
      );
    }
    final (:named, :count) = tone == FigureTone.on
        ? ref.watch(_tunUseProvider)
        : (named: true, count: 0);
    return LiveStatusFigureHero(
      art: FigureArt.tunnel,
      tone: tone,
      neutral: neutral,
      label: named
          ? appLocalizations.appsThrough
          : appLocalizations.connections,
      value: dashboardCount(count),
    );
  }
}

/// The Core's own status, one card through all it does.
final class CoreRunStatus extends LiveStatus {
  const CoreRunStatus(this.phase, [this.art = FigureArt.core]);

  /// None until the Core is started.
  static CoreRunStatus? watch(WidgetRef ref) {
    final phase = ref.watch(corePhaseProvider);
    if (phase == CorePhase.idle) return null;
    final wifi = ref.watch(
      runStateProvider.select(
        (run) => (run.network?.kind ?? NetworkKind.wifi) == NetworkKind.wifi,
      ),
    );
    return CoreRunStatus(
      phase,
      phase == CorePhase.paused && wifi ? FigureArt.wifi : FigureArt.core,
    );
  }

  final CorePhase phase;
  final FigureArt art;

  @override
  bool get confirms => phase == CorePhase.running;

  FigureTone get _tone => switch (phase) {
    CorePhase.running => FigureTone.on,
    CorePhase.unconfigured => FigureTone.failed,
    CorePhase.stopped => FigureTone.stopped,
    CorePhase.starting => FigureTone.pending,
    CorePhase.idle || CorePhase.paused => FigureTone.off,
  };

  String nameOf(AppLocalizations appLocalizations) => switch (phase) {
    CorePhase.running => appLocalizations.coreRunning,
    CorePhase.unconfigured => appLocalizations.configInvalid,
    CorePhase.stopped => appLocalizations.coreStopped,
    CorePhase.idle || CorePhase.paused => appLocalizations.suspended,
    CorePhase.starting => appLocalizations.coreStarting,
  };

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    final label = nameOf(context.appLocalizations);
    return switch (phase) {
      CorePhase.running => (
        fill: colorScheme.successFill,
        content: colorScheme.onSuccessFill,
        label: label,
        glyph: const GlyphIcon(AppGlyphs.check, fill: 1),
      ),
      CorePhase.stopped => (
        fill: colorScheme.errorFill,
        content: colorScheme.onErrorFill,
        label: label,
        glyph: const GlyphIcon(AppGlyphs.error, fill: 1),
      ),
      CorePhase.unconfigured => (
        fill: colorScheme.warningFill,
        content: colorScheme.onWarningFill,
        label: label,
        glyph: const GlyphIcon(AppGlyphs.warning, fill: 1),
      ),
      CorePhase.starting => (
        fill: null,
        content: null,
        label: label,
        glyph: liveStatusSpinner,
      ),
      CorePhase.idle || CorePhase.paused => (
        fill: null,
        content: null,
        label: label,
        glyph: const GlyphIcon(AppGlyphs.onDemandPaused),
      ),
    };
  }

  @override
  LiveStatusMark markOf(BuildContext context, Color neutral) {
    final appLocalizations = context.appLocalizations;
    return _markOf(
      _tone,
      switch (phase) {
        CorePhase.running => appLocalizations.running,
        CorePhase.starting => appLocalizations.starting,
        CorePhase.stopped => appLocalizations.stopped,
        CorePhase.idle ||
        CorePhase.paused ||
        CorePhase.unconfigured => nameOf(appLocalizations),
      },
      context.colorScheme,
      neutral,
    );
  }

  String _bodyOf(AppLocalizations appLocalizations, WidgetRef ref) {
    switch (phase) {
      case CorePhase.running:
        final memory = ref.watch(_coreMemoryProvider).value;
        if (memory == null || memory == 0) {
          return appLocalizations.coreRunningDesc;
        }
        return appLocalizations.coreMemoryUsed(dashboardTraffic(memory));
      case CorePhase.stopped:
        return ref.watch(coreStopReasonProvider) ??
            appLocalizations.coreStoppedDesc;
      case CorePhase.starting:
        return appLocalizations.coreStartingDesc;
      case CorePhase.idle || CorePhase.paused:
        return appLocalizations.corePausedDesc;
      case CorePhase.unconfigured:
        return appLocalizations.coreWithoutConfigDesc;
    }
  }

  LiveStatusAction? _action(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return switch (phase) {
      CorePhase.running => (
        label: appLocalizations.forceRestartCore,
        onPressed: scope.ask,
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      CorePhase.paused => _neutralAction(
        context,
        scope,
        appLocalizations.onDemand,
        () {
          Navigator.of(context).pop();
          unawaited(BaseNavigator.push(context, const OnDemandView()));
        },
      ),
      CorePhase.stopped => (
        label: appLocalizations.restartCore,
        onPressed: () => _restart(ref),
        background: colorScheme.errorFill,
        foreground: colorScheme.onErrorFill,
      ),
      CorePhase.unconfigured => _neutralAction(
        context,
        scope,
        appLocalizations.profiles,
        () {
          ref.read(currentPageLabelProvider.notifier).toProfiles();
          Navigator.of(context).pop();
        },
      ),
      CorePhase.starting || CorePhase.idle => null,
    };
  }

  void _restart(WidgetRef ref) =>
      unawaited(ref.read(coreActionProvider.notifier).restartCore());

  @override
  LiveStatusLanding landingOf(BuildContext context, Color neutral) =>
      art.landingOf(
        _tone,
        context.colorScheme,
        neutral,
        tall: phase == CorePhase.starting,
      );

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final appLocalizations = context.appLocalizations;
    return (
      hero: _CoreRunHero(
        phase: phase,
        art: art,
        tone: _tone,
        neutral: scope.neutral,
      ),
      title: appLocalizations.coreTitle,
      body: _bodyOf(appLocalizations, ref),
      action: _action(context, ref, scope),
      ask: phase != CorePhase.running
          ? null
          : (
              title: appLocalizations.forceRestartCoreAsk,
              body: appLocalizations.forceRestartDrops(
                ref.watch(_connectionCountProvider),
              ),
              label: appLocalizations.restart,
              run: () => _restart(ref),
            ),
    );
  }
}

class _CoreRunHero extends ConsumerWidget {
  const _CoreRunHero({
    required this.phase,
    required this.art,
    required this.tone,
    required this.neutral,
  });

  final CorePhase phase;
  final FigureArt art;
  final FigureTone tone;
  final Color neutral;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    if (phase == CorePhase.paused) {
      final network = ref.watch(runStateProvider.select((run) => run.network));
      return LiveStatusFigureHero(
        art: art,
        tone: tone,
        neutral: neutral,
        label: art == FigureArt.wifi
            ? appLocalizations.currentWifi
            : appLocalizations.currentNetwork,
        value: network?.labelOf(context) ?? '',
        named: true,
      );
    }
    final running = phase == CorePhase.running;
    return LiveStatusFigureHero(
      art: art,
      tone: tone,
      neutral: neutral,
      label: appLocalizations.connections,
      value: dashboardCount(running ? ref.watch(_connectionCountProvider) : 0),
    );
  }
}

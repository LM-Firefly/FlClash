import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:prism_ui/banner.dart';

/// Other options are offered anew.
final _vpnRestartTargetProvider = Provider.autoDispose<VpnOptions?>(
  (ref) => ref.watch(runStateProvider.select((run) => run.stale && run.ready))
      ? ref.watch(vpnOptionsStateProvider)
      : null,
);

final _tunnelRestartTargetProvider = Provider.autoDispose<TunnelRestartTarget?>(
  (ref) {
    final up = ref.watch(tunnelUpProvider);
    if (up == null) return null;
    final wanted = ref.watch(tunnelStandingProvider).value?.revision;
    if (wanted == null || wanted == up.networkRevision) return null;
    return (epoch: up.endpoint.epoch, network: wanted);
  },
);

/// What the settings hold that a tunnel which is up cannot be restarted with.
final _tunnelRefusedProvider = Provider.autoDispose<VpnTunnel?>((ref) {
  if (!ref.watch(tunnelUpProvider.select((up) => up != null))) return null;
  final tunnel = ref.watch(
    vpnOptionsStateProvider.select((options) => options?.tunnel),
  );
  return tunnel is TunnelNetwork ? null : tunnel;
});

class VpnManager extends ConsumerStatefulWidget {
  final Widget child;

  const VpnManager({super.key, required this.child});

  @override
  ConsumerState<VpnManager> createState() => _VpnContainerState();
}

class _VpnContainerState extends ConsumerState<VpnManager> {
  @override
  void initState() {
    super.initState();
    // No banner can be shown before the navigator is there.
    runAfterFrame(_offerRestarts);
  }

  void _offerRestarts() {
    if (!mounted) return;
    _offerRestart(
      _vpnRestartTargetProvider,
      (_) => ref.read(setupActionProvider.notifier).restartVpn(),
    );
    _offerRestart(
      _tunnelRestartTargetProvider,
      (target) => ref.read(setupActionProvider.notifier).restartTunnel(target),
    );
    ref.listenManual(_tunnelRefusedProvider, (prev, next) {
      if (next == null || prev == next) return;
      final refusal = tunnelRefusalOf(next);
      if (refusal == null) return;
      dialogs.showBanner(refusal.message, level: BannerLevel.error);
    }, fireImmediately: true);
  }

  void _offerRestart<T extends Object>(
    ProviderListenable<T?> provider,
    Future<void> Function(T target) restart,
  ) {
    ref.listenManual(provider, (prev, next) {
      if (next == null || prev == next) return;
      dialogs.showBanner(
        currentAppLocalizations.vpnConfigChangeDetected,
        level: BannerLevel.warning,
        onTap: () {
          if (!mounted || ref.read(provider) != next) return;
          unawaited(restart(next));
        },
      );
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

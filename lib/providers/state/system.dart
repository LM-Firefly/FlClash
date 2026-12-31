part of '../state.dart';

@riverpod
HotKeyAction getHotKeyAction(Ref ref, HotAction hotAction) {
  return ref.watch(
    hotKeyActionsProvider.select((state) {
      final index = state.indexWhere((item) => item.action == hotAction);
      return index != -1 ? state[index] : HotKeyAction(action: hotAction);
    }),
  );
}

/// Only for a platform whose Core is in a VPN extension. Null until the host has
/// made the options.
@Riverpod(keepAlive: true, retry: _noRetry)
Future<TunnelStanding?> tunnelStanding(Ref ref) async {
  final options = ref.watch(vpnOptionsStateProvider);
  return options == null ? null : standingOf(ref.watch, options);
}

/// Why the system would not take a VPN of [tunnel].
MessageException? tunnelRefusalOf(VpnTunnel tunnel) => switch (tunnel) {
  TunnelNetwork() => null,
  TunnelAddressRefused(:final address) => MessageException(
    currentAppLocalizations.tunnelAddressRefused(address),
  ),
  TunnelRoutesRefused(:final limit, :final count) => MessageException(
    currentAppLocalizations.tunnelRoutesExceeded(limit, count),
  ),
};

TunnelStanding standingOf(
  T Function<T>(ProviderListenable<T> provider) get,
  VpnOptions options,
) => TunnelStanding(
  network: switch (options.tunnel) {
    final TunnelNetwork network => network,
    _ => null,
  },
  httpProxyBypass:
      options.systemProxy &&
          get(hostFeaturesProvider).contains(HostFeature.vpnHttpProxy)
      ? options.bypassDomain
      : null,
  statistics: get(
    appSettingProvider.select((state) => state.trafficStatistics),
  ),
  onDemand: (
    rules: get(onDemandRulesProvider)?.rules,
    mode: get(patchClashConfigProvider.select((state) => state.mode)),
  ),
  paused: switch (get(coreHostingProvider)) {
    TunnelHosting(:final host) when host.systemJudges =>
      get(onDemandRulesProvider)?.paused ?? false,
    _ => null,
  },
  mcp: system.hasTunnelExtension ? get(mcpHandedStateProvider) : null,
);

@riverpod
class AccessControlState extends _$AccessControlState
    with AutoDisposeNotifierMixin {
  /// A draft of the saved props, which the access page edits until it saves.
  @override
  AccessControlProps build() =>
      ref.read(vpnSettingProvider.select((state) => state.accessControlProps));
}

@riverpod
bool suspend(Ref ref) =>
    ref.watch(runStateProvider.select((run) => run.suspended));

/// Keeps a start on screen for [minimumStart] so a fast restart does not flash.
@riverpod
class HeldCoreStatus extends _$HeldCoreStatus {
  static const minimumStart = Duration(milliseconds: 1500);

  Timer? _hold;

  @override
  CoreStatus build() {
    ref.onDispose(() => _hold?.cancel());
    ref.listen(coreStatusProvider, (_, next) {
      switch (next) {
        case CoreStatus.connecting:
          _hold ??= Timer(minimumStart, () {
            _hold = null;
            state = ref.read(coreStatusProvider);
          });
          state = next;
        case CoreStatus.disconnected:
          _hold?.cancel();
          _hold = null;
          state = next;
        case CoreStatus.connected:
          if (_hold == null) state = next;
      }
    });
    return ref.read(coreStatusProvider);
  }
}

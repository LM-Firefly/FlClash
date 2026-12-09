import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'state.dart';

part 'generated/tailnet.g.dart';

@riverpod
bool tailnetEnabled(Ref ref) {
  return ref.watch(tailscaleSettingProvider.select((state) => state.enable));
}

/// The outbounds the Core adds for the joined networks.
@riverpod
List<String> meshOutbounds(Ref ref) {
  return [if (ref.watch(tailnetEnabledProvider)) tailscaleOutbound];
}

@riverpod
List<String> ruleBaseTargets(Ref ref) {
  return [...RuleTarget.baseTargetNames, ...ref.watch(meshOutboundsProvider)];
}

@Riverpod(keepAlive: true)
Future<String> tailnetDefaultHostname(Ref ref) async {
  return defaultTailscaleHostname(await readDeviceNames());
}

@riverpod
Stream<MeshStatus?> tailnetStatus(Ref ref) {
  final watching =
      ref.watch(tailnetEnabledProvider) &&
      ref.watch(isStartProvider) &&
      ref.watch(coreStatusProvider) == CoreStatus.connected;
  if (!watching) {
    return Stream.value(null);
  }
  return ref.read(coreHandlerProvider).api.watchTailnet();
}

@riverpod
TailnetPhase tailnetPhase(Ref ref) {
  if (!ref.watch(tailnetEnabledProvider)) {
    return TailnetPhase.off;
  }
  if (!ref.watch(isStartProvider)) {
    return TailnetPhase.idle;
  }
  return switch (ref.watch(tailnetStatusProvider).value?.state) {
    null || MeshState.starting || MeshState.stopped => TailnetPhase.connecting,
    MeshState.needsLogin => TailnetPhase.needsLogin,
    MeshState.needsApproval => TailnetPhase.needsApproval,
    MeshState.running => TailnetPhase.connected,
    MeshState.failed => TailnetPhase.failed,
  };
}

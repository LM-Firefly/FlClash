import 'package:fl_clash/common/mixin.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'config.dart';
import 'probes.dart';

part 'generated/service_status.g.dart';

@Riverpod(keepAlive: true)
class ServiceStatus extends _$ServiceStatus
    with RoutedProbe<ServiceTarget, ServiceEntry> {
  @override
  Map<String, ServiceEntry> build() => follow();

  @override
  ProbeKind get kind => ProbeKind.services;

  @override
  String idOf(ServiceTarget target) => target.id;

  @override
  Map<String, ServiceEntry> stateOf(Probes probes) => probes.services;
}

extension CheckedServices on Map<String, ServiceEntry> {
  bool isChecking(ServiceTarget target) =>
      this[target.id]?.state == ProbeState.asking;
}

/// How many of [enabledServiceTargets] the dashboard card has room for, which
/// its sheet marks as shown there.
@Riverpod(keepAlive: true)
class ShownServiceCount extends _$ShownServiceCount
    with AutoDisposeNotifierMixin {
  @override
  int build() => 2;
}

@riverpod
List<ServiceTarget> serviceTargets(Ref ref) {
  final order = ref.watch(
    appSettingProvider.select((state) => SelectValue(state.serviceOrder)),
  );
  return orderServiceTargets(order.value);
}

@riverpod
List<ServiceTarget> enabledServiceTargets(Ref ref) {
  final targets = ref.watch(serviceTargetsProvider);
  final disabled = ref.watch(
    appSettingProvider.select((state) => SelectValue(state.disabledServices)),
  );
  final enabled = [
    for (final target in targets)
      if (!disabled.value.contains(target.id)) target,
  ];
  return enabled.isEmpty ? targets : enabled;
}

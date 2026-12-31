import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'config.dart';
import 'probes.dart';

part 'generated/ip_quality.g.dart';

@Riverpod(name: 'ipQualityProvider')
class IpQualityState extends _$IpQualityState {
  @override
  IpQualityCheck build(String ip) {
    final watched = ref.read(watchedProbesProvider)
      ..watch(ProbeKind.qualities, ip);
    ref.onDispose(() => watched.unwatch(ProbeKind.qualities, ip));
    final probes = followTopic(
      ref,
      probesTopic,
      usual: Probes.initial,
      show: (probes) => state = _of(probes),
    );
    return _of(probes);
  }

  IpQualityCheck _of(Probes probes) =>
      probes.qualities[ip] ??
      const IpQualityCheck(state: IpQualityCheckStateAsking());

  /// Asks the sources again, whatever is stored.
  void refresh() =>
      ref.read(watchedProbesProvider).refresh(ProbeKind.qualities, [ip]);
}

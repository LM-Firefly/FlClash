import 'package:fl_clash/host/probes.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'probes.dart';

part 'generated/outbound_ip.g.dart';

/// Keyed by the outbound a lookup pins: a node name, or [routedOutbound] for
/// whatever the rules pick right now.
@Riverpod(keepAlive: true)
class OutboundIpProbe extends _$OutboundIpProbe
    with RoutedProbe<String, ExitEntry> {
  @override
  Map<String, ExitEntry> build() => follow();

  @override
  ProbeKind get kind => ProbeKind.outbounds;

  @override
  String idOf(String target) => target;

  @override
  Map<String, ExitEntry> stateOf(Probes probes) => probes.outbounds;
}

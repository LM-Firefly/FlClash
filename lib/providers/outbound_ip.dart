import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'core.dart';
import 'route_state.dart';
import 'routed_probe.dart';

part 'generated/outbound_ip.g.dart';

/// Keyed by the outbound a lookup pins: a node name, `DIRECT`, or
/// [routedOutbound] for whatever the rules pick right now.
@Riverpod(keepAlive: true)
class OutboundIpProbe extends _$OutboundIpProbe
    with RoutedProbe<String, IpInfo> {
  @override
  RoutedProbeState<String, IpInfo> build() => buildProbe();

  String _proxy(String target, RouteState route) =>
      target == routedOutbound && !route.proxied ? directOutbound : target;

  @override
  Future<List<String>> targetStamps(List<String> targets, RouteState route) =>
      ref.read(coreHandlerProvider).api.routeStamps([
        for (final target in targets) _proxy(target, route),
      ], ipInfoSources.keys.toList());

  @override
  Future<Map<String, ProbeAnswer<IpInfo>>> probe(
    String target,
    RouteState route,
  ) async {
    final result = await lookupOutboundIp(
      ref.read(coreHandlerProvider),
      _proxy(target, route),
    );
    final value = parseOutboundIp(result);
    final exit = result.chains.firstOrNull;
    return {
      target: ProbeAnswer(
        value: value,
        coreEpoch: result.coreEpoch,
        routeVersion: result.routeVersion,
        targetRouteStamp: result.targetRouteStamp,
        timedOut: result.error == probeErrorTimeout,
      ),
      // A node leaves through the same address whatever it is asked for.
      if (value != null && exit != null && exit != target)
        exit: ProbeAnswer(
          value: value,
          coreEpoch: result.coreEpoch,
          routeVersion: result.routeVersion,
        ),
    };
  }
}

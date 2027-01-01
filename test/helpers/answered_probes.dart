import 'dart:async';

import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/host/ip_quality.dart' show IpInfo;
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/probes.dart';
import 'package:fl_clash/providers/service_status.dart';

ExitEntry foundExit(String ip, String country) => ExitEntry(
  state: ProbeState.found,
  found: IpInfo(ip: ip, countryCode: country),
);

ServiceItem serviceItem(
  String name,
  ServiceProbeStatus status, {
  int? delay,
  List<String> chains = const [],
  String? region,
  String? ip,
}) => ServiceItem(
  name: name,
  status: status.id,
  delay: delay,
  chains: chains,
  region: region,
  ip: ip,
  checkedAt: 0,
  epoch: 0,
  version: 0,
);

typedef Answer<K, E> = FutureOr<E> Function(K target);

/// Answers for the host: a target as it is first watched or asked again.
mixin _Answered<K, E> on RoutedProbe<K, E> {
  Answer<K, E> get answer;

  E askedAgain(E? last);

  final watched = <K>{};

  @override
  void watch(K target) {
    if (watched.add(target) && !state.containsKey(idOf(target))) {
      scheduleMicrotask(() => refresh([target]));
    }
  }

  @override
  void unwatch(K target) => watched.remove(target);

  @override
  void refresh(Iterable<K> targets) {
    for (final target in targets) {
      _show(target, askedAgain(state[idOf(target)]));
      unawaited(Future(() => answer(target)).then((it) => _show(target, it)));
    }
  }

  void _show(K target, E entry) {
    if (ref.mounted) {
      state = {...state, idOf(target): entry};
    }
  }
}

class AnsweredServices extends ServiceStatus
    with _Answered<ServiceTarget, ServiceEntry> {
  AnsweredServices(this.answer);

  @override
  final Answer<ServiceTarget, ServiceEntry> answer;

  @override
  Map<String, ServiceEntry> build() => const {};

  @override
  ServiceEntry askedAgain(ServiceEntry? last) =>
      ServiceEntry(state: ProbeState.asking, found: last?.found);
}

class AnsweredExits extends OutboundIpProbe with _Answered<String, ExitEntry> {
  AnsweredExits(this.answer);

  @override
  final Answer<String, ExitEntry> answer;

  @override
  Map<String, ExitEntry> build() => const {};

  @override
  ExitEntry askedAgain(ExitEntry? last) =>
      ExitEntry(state: ProbeState.asking, found: last?.found);
}

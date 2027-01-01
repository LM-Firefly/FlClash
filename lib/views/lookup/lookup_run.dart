import 'package:fl_clash/common/lookup_target.dart';
import 'package:fl_clash/core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LookupRun {
  LookupRun(this.text, this.target);

  /// What was typed for it.
  final String text;
  final LookupTarget target;

  /// Whether it has taken long enough to show what is still missing.
  bool slow = false;
  AsyncValue<RuleMatch> route = const AsyncLoading();
  AsyncValue<List<String>> addresses = const AsyncLoading();

  void start(CoreApi api, void Function(void Function() change) answer) {
    AsyncValue.guard(
      () => api.matchRule(target.host, port: target.port),
    ).then((value) => answer(() => route = value));
    if (!target.isAddress) {
      AsyncValue.guard(
        () => _resolve(api, target.host),
      ).then((value) => answer(() => addresses = value));
    }
  }
}

class DnsCodeException implements Exception {
  const DnsCodeException(this.rcode);

  final String rcode;

  @override
  String toString() => rcode;
}

/// A failure counts only once neither family has an address.
Future<List<String>> _resolve(CoreApi api, String name) async {
  final answers = await Future.wait([
    for (final type in const ['A', 'AAAA'])
      AsyncValue.guard(() => api.queryDns(name, type: type)),
  ]);
  final addresses = [for (final answer in answers) ...?answer.value?.addresses];
  if (addresses.isEmpty) {
    for (final answer in answers) {
      switch (answer) {
        case AsyncError(:final error, :final stackTrace):
          Error.throwWithStackTrace(error, stackTrace);
        case AsyncData(value: DnsLookup(failed: true, :final rcode)):
          throw DnsCodeException(rcode);
        default:
      }
    }
  }
  return addresses;
}

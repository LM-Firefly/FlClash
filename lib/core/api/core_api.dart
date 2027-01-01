import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'dto.dart';

sealed class ConnectionUpdate {
  const ConnectionUpdate();
}

/// The whole set, on subscribing and after a resync.
final class ConnectionsReset extends ConnectionUpdate {
  final ConnectionSnapshot snapshot;

  const ConnectionsReset(this.snapshot);
}

final class ConnectionsChanged extends ConnectionUpdate {
  final ConnectionDelta delta;

  /// Connections that opened and closed without the Core telling of them.
  final int dropped;

  const ConnectionsChanged(this.delta, {this.dropped = 0});
}

sealed class ProxyUpdate {
  const ProxyUpdate();
}

/// The whole listing, on subscribing and after a resync. One from the Core
/// decodes when [groups] is first read, which is left to the proxy worker.
abstract base class ProxiesReset extends ProxyUpdate {
  const ProxiesReset();

  ProxyGroupsDto get groups;
}

final class ProxiesChanged extends ProxyUpdate {
  final ProxyDelta delta;

  const ProxiesChanged(this.delta);
}

/// The Core as the app sees it: typed methods and streams, no transport.
/// A method answers its result or throws a `CoreMethodException` for what the
/// Core reports or a Core out of reach, and a `TimeoutException` for no answer
/// (the call is cancelled in the Core first). A stream is subscribed when
/// listened to and unsubscribed when cancelled; pausing it withholds credit, so
/// the Core stops producing for it.
abstract interface class CoreApi {
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies);

  Future<Map<int, String>> validateFilters(List<String> filters);

  Future<List<String>> encodeLinks(List<JsonMap> proxies);

  Future<List<List<JsonMap>>> decodeLinks(List<String> lines);

  Future<String> dumpRuleSet(String profilePath);

  Future<JsonMap?> mitmCertificate();

  Future<JsonMap> validateMitm(JsonMap config);

  Future<String> issueMitmCertificate(String host);

  /// [read] runs where the answer is decoded, which for a large module is
  /// another isolate, so it may only hold what an isolate can receive.
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    String systemVersion = '',
    required T Function(JsonMap answer) read,
  });

  Future<void> releaseMemory();

  Future<CoreMemoryStats> stats({StatsView? view});

  Future<CoreCapabilities> capabilities();

  Future<void> debugCrash();

  /// The tailnet as it stands, with traffic counters, which change without a
  /// [watchTailnet] event.
  Future<MeshStatus> tailnetStatus();

  Stream<MeshStatus> watchTailnet();

  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout});

  Stream<ProxyUpdate> watchProxies();

  Future<JsonMap?> proxyDefinition(String name);

  Future<List<ExternalProvider>> providers();

  Future<ExternalProvider?> provider(String name, ProviderKind kind);

  Future<Object?> ruleList();

  /// The route a new TCP connection to [host] would take; none is opened.
  Future<RuleMatch> matchRule(String host, {required int port});

  Stream<TrafficSample> watchTraffic({int? intervalMs, bool onlyProxy = false});

  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  });

  Future<void> closeConnections({List<int>? ids});

  Future<void> clearDnsCache();

  Future<DnsLookup> queryDns(String name, {required String type});

  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug});

  /// Each batch with how many queries the Core dropped before it, which a
  /// paused or slow reader loses past the Core's queue.
  Stream<({List<DnsQuery> entries, int dropped})> watchDns();

  Stream<List<CoreEventDto>> watchEvents({bool delays = false});

  Future<Object?> runMitmScript(String name, {Duration? guard});

  Future<Object?> mitmExchanges(int connectionId);

  Future<MitmQueryPage> mitmQuery({int? before, int? since, int? limit});

  Future<Object?> mitmExchange(int id);

  Future<Object?> mitmBody(int id, {required bool response});

  Future<JsonMap> mitmModuleStatus();
}

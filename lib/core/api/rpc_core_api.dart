import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'core_api.dart';
import 'core_client.dart';
import 'dto.dart';
import 'errors.dart';

JsonMap _object(Object? value) => value as JsonMap;

const _tailnet = {'network': 'tailscale'};

/// [CoreApi] over a JSON-RPC session.
final class RpcCoreApi implements CoreApi {
  final RpcClient<SessionHello> client;

  RpcCoreApi(this.client);

  Future<T> _call<T>(
    String method,
    Decoder<T> decode, {
    Object? params,
    Duration? timeout,
  }) {
    return client.call<T>(
      method,
      params: params,
      decode: decode,
      timeout: timeout,
    );
  }

  Future<void> _command(String method, {Object? params, Duration? timeout}) =>
      _call<void>(method, (_) {}, params: params, timeout: timeout);

  Future<T?> _find<T>(
    String method,
    Decoder<T> decode, {
    Object? params,
  }) async {
    try {
      return await _call<T>(method, decode, params: params);
    } on CoreMethodException catch (error) {
      if (error.code == 'not_found') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<void> releaseMemory() => _command('core.releaseMemory');

  @override
  Future<CoreMemoryStats> stats({StatsView? view}) => _call(
    'core.stats',
    (r) => memoryOf(_object(r)),
    params: view == null ? null : {'view': view.name},
  );

  @override
  Future<CoreCapabilities> capabilities() =>
      _call('core.capabilities', (r) => capabilitiesOf(_object(r)));

  @override
  Future<void> debugCrash() => _command('debug.crash');

  @override
  Future<MeshStatus> tailnetStatus() => _call(
    'mesh.status',
    (r) => MeshStatus.fromJson(_object(r)),
    params: _tailnet,
  );

  @override
  Stream<MeshStatus> watchTailnet() {
    return client
        .watch<MeshStatus, MeshStatus>(
          'mesh.watch',
          params: _tailnet,
          decodeSnapshot: (r) => MeshStatus.fromJson(_object(r)),
          decodeEvent: MeshStatus.fromJson,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout}) =>
      _call(
        'mesh.ping',
        (r) => MeshPingResult.fromJson(_object(r)),
        params: {
          ..._tailnet,
          'addr': addr,
          'timeoutMs': timeout.inMilliseconds,
        },
      );

  @override
  Stream<ProxyUpdate> watchProxies() {
    return client
        .watchEncoded<ProxyDelta>(
          'proxy.watch',
          decodeEvent: ProxyDelta.fromJson,
        )
        .expand(
          (frame) => [
            if (frame.snapshot case final snapshot?)
              _EncodedProxiesReset(snapshot),
            for (final delta in frame.events) ProxiesChanged(delta),
          ],
        );
  }

  @override
  Future<JsonMap?> proxyDefinition(String name) => _find(
    'proxy.definition',
    (r) => _object(_object(r)['proxy']),
    params: {'name': name},
  );

  @override
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies) => _call(
    'validate.proxies',
    (r) => indexedIssuesOf(_object(r)),
    params: {'proxies': proxies},
  );

  @override
  Future<Map<int, String>> validateFilters(List<String> filters) => _call(
    'validate.filters',
    (r) => indexedIssuesOf(_object(r)),
    params: {'filters': filters},
  );

  @override
  Future<List<String>> encodeLinks(List<JsonMap> proxies) => _call(
    'convert.encodeLinks',
    (r) => [for (final item in _object(r)['links'] as List) item as String],
    params: {'proxies': proxies},
  );

  @override
  Future<List<List<JsonMap>>> decodeLinks(List<String> lines) => _call(
    'convert.decodeLinks',
    (r) => [
      for (final line in _object(r)['results'] as List)
        [for (final proxy in line as List) _object(proxy)],
    ],
    params: {'lines': lines},
  );

  @override
  Future<List<ExternalProvider>> providers() => _call(
    'provider.list',
    (r) => [
      for (final item in _object(r)['providers'] as List)
        providerOf(_object(item)),
    ],
  );

  @override
  Future<ExternalProvider?> provider(String name, ProviderKind kind) => _find(
    'provider.get',
    (r) => providerOf(_object(r)),
    params: {'name': name, 'type': kind.wire},
  );

  @override
  Future<String> dumpRuleSet(String profilePath) => _call(
    'ruleSet.dump',
    (r) => _object(r)['text'] as String,
    params: {
      'profile': {'path': profilePath},
    },
  );

  @override
  Future<Object?> ruleList() => _call('rule.list', (r) => _object(r));

  @override
  Future<RuleMatch> matchRule(String host, {required int port}) => _call(
    'rule.match',
    (r) => RuleMatch.fromJson(_object(r)),
    params: {'host': host, 'port': port},
  );

  @override
  Stream<TrafficSample> watchTraffic({
    int? intervalMs,
    bool onlyProxy = false,
  }) {
    return client
        .watch<TrafficSample, TrafficSample>(
          'traffic.watch',
          params: {'intervalMs': ?intervalMs, 'onlyProxy': onlyProxy},
          decodeSnapshot: (r) => TrafficSample.fromJson(_object(r)),
          decodeEvent: TrafficSample.fromJson,
          maxBatchMs: 0,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) {
    return client
        .watch<ConnectionSnapshot, ConnectionDelta>(
          'connection.watch',
          params: {if (!counters) 'counters': false},
          decodeSnapshot: (r) => ConnectionSnapshot.fromJson(_object(r)),
          decodeEvent: ConnectionDelta.fromJson,
          maxBatchMs: maxBatchMs,
        )
        .expand(
          (frame) => [
            if (frame.snapshot case final snapshot?) ConnectionsReset(snapshot),
            for (final (index, delta) in frame.events.indexed)
              ConnectionsChanged(
                delta,
                dropped: index == 0 ? frame.dropped : 0,
              ),
          ],
        );
  }

  @override
  Future<void> closeConnections({List<int>? ids}) => _command(
    'connection.close',
    params: ids == null ? {'all': true} : {'ids': ids},
  );

  @override
  Future<void> clearDnsCache() => _command('dns.clearCache');

  @override
  Future<DnsLookup> queryDns(String name, {required String type}) => _call(
    'dns.query',
    (r) => DnsLookup.fromJson(_object(r)),
    params: {'name': name, 'qtype': type},
  );

  @override
  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) {
    return client
        .watch<Object?, LogEntry>(
          'log.watch',
          params: {'level': level.name},
          decodeEvent: LogEntry.fromJson,
          maxBatchMs: recordsGatheredMs,
        )
        .map((frame) => frame.events)
        .where((events) => events.isNotEmpty);
  }

  @override
  Stream<({List<DnsQuery> entries, int dropped})> watchDns() {
    return client
        .watch<Object?, DnsQuery>(
          'dns.watch',
          decodeEvent: dnsQueryOf,
          maxBatchMs: recordsGatheredMs,
        )
        .where((frame) => frame.events.isNotEmpty || frame.dropped > 0)
        .map((frame) => (entries: frame.events, dropped: frame.dropped));
  }

  @override
  Stream<List<CoreEventDto>> watchEvents({bool delays = false}) {
    return client
        .watch<Object?, CoreEventDto>(
          'events.watch',
          params: {'delays': delays},
          decodeEvent: CoreEventDto.fromJson,
        )
        .map(
          (frame) => [
            if (frame.resynced) const EventsResynced(),
            ...frame.events,
          ],
        )
        .where((events) => events.isNotEmpty);
  }

  @override
  Future<JsonMap?> mitmCertificate() => _call(
    'mitm.certificate',
    (r) => _object(r)['certificate'] == null
        ? null
        : _object(_object(r)['certificate']),
  );

  @override
  Future<JsonMap> validateMitm(JsonMap config) =>
      _call('mitm.validate', (r) => _object(r), params: {'config': config});

  @override
  Future<String> issueMitmCertificate(String host) => _call(
    'mitm.issueCertificate',
    (r) => _object(r)['pem'] as String,
    params: {'host': host},
  );

  @override
  Future<Object?> runMitmScript(String name, {Duration? guard}) => _call(
    'mitm.runScript',
    _resultOrNull,
    params: {'name': name},
    timeout: guard,
  );

  @override
  Future<Object?> mitmExchanges(int connectionId) => _call(
    'mitm.exchanges',
    _resultOrNull,
    params: {'connection': connectionId},
  );

  @override
  Future<MitmQueryPage> mitmQuery({int? before, int? since, int? limit}) =>
      _call(
        'mitm.query',
        (r) => MitmQueryPage.fromJson(_object(r)),
        params: {'before': ?before, 'since': ?since, 'limit': ?limit},
      );

  @override
  Future<Object?> mitmExchange(int id) =>
      _find<Object?>('mitm.exchange', _resultOrNull, params: {'id': id});

  @override
  Future<Object?> mitmBody(int id, {required bool response}) => _find<Object?>(
    'mitm.body',
    _resultOrNull,
    params: {'id': id, 'response': response},
  );

  @override
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    String systemVersion = '',
    required T Function(JsonMap answer) read,
  }) async {
    final mapped = await _call(
      'mitm.readModule',
      _carrying(read),
      params: {
        'text': text,
        'arguments': arguments,
        'attachments': attachments,
        'language': language,
        'systemVersion': systemVersion,
      },
    );
    if (mapped.error case final error?) {
      return Future.error(error, mapped.stack);
    }
    return mapped.value as T;
  }

  /// Made outside an async body, whose frame the closure would carry; the
  /// stack goes back as text, which any isolate can send.
  static ({T? value, Object? error, StackTrace? stack}) Function(Object? result)
  _carrying<T>(T Function(JsonMap answer) read) => (result) {
    final answer = _object(result);
    try {
      return (value: read(answer), error: null, stack: null);
    } catch (error, stack) {
      return (
        value: null,
        error: error,
        stack: StackTrace.fromString('$stack'),
      );
    }
  };

  @override
  Future<JsonMap> mitmModuleStatus() =>
      _call('mitm.moduleStatus', (r) => _object(r));
}

Object? _resultOrNull(Object? result) => _object(result)['result'];

final class _EncodedProxiesReset extends ProxiesReset {
  final EncodedSnapshot _snapshot;

  _EncodedProxiesReset(this._snapshot);

  @override
  late final ProxyGroupsDto groups = ProxyGroupsDto.fromJson(
    _object(_snapshot.decode()),
  );
}

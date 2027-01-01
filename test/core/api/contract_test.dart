import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

import 'schema_core.dart';

/// Methods of the schema this app never calls: the Kotlin service, the views of
/// a dashboard on the external controller and `services/host` do, and the app
/// follows `proxy.watch` rather than ask for `proxy.groups`.
const _notCalledByDart = {
  'ruleSet.inspect',
  'config.validate',
  'traffic.reset',
  'core.setPressure',
  'tun.start',
  'tun.stop',
  'usage.take',
  'usage.ack',
  'usage.stop',
  'dns.flushFakeIp',
  'proxy.states',
  'proxy.groups',
  'mesh.login',
  'mesh.logout',
  'provider.update',
  'provider.sideLoad',
  'geo.update',
  'mitm.fetchModule',
  'mitm.generateCertificate',
  'config.apply',
  'config.patch',
  'proxy.select',
  'delay.test',
  'network.reset',
  'network.update',
  'network.closeIdle',
  'core.init',
  'core.lastWarnings',
  'engine.state',
  'engine.start',
  'engine.stop',
  'config.general',
  'route.watch',
  'probe.outboundIp',
  'probe.services',
};

/// Listed by a Core older than its removal and by none after it.
const _retired = {'probe.routeStamps'};

typedef _Call = Future<Object?> Function(CoreApi api);

Future<Object?> _first<T>(Stream<T> stream) =>
    stream.first.timeout(const Duration(seconds: 2));

/// One call per `CoreApi` method, with arguments that exercise every optional
/// parameter the Dart side can send.
final Map<String, _Call> _calls = {
  'core.hello': (api) => (api as RpcCoreApi).client.ready(),
  'core.releaseMemory': (api) => api.releaseMemory(),
  'core.stats': (api) async {
    await api.stats();
    await api.stats(view: StatsView.summary);
    return api.stats(view: StatsView.detail);
  },
  'core.capabilities': (api) => api.capabilities(),
  'debug.crash': (api) => api.debugCrash(),
  'mesh.status': (api) => api.tailnetStatus(),
  'mesh.watch': (api) => _first(api.watchTailnet()),
  'mesh.ping': (api) =>
      api.pingPeer('100.64.0.1', timeout: const Duration(seconds: 5)),
  'proxy.watch': (api) async =>
      (await api.watchProxies().first.timeout(const Duration(seconds: 2))
              as ProxiesReset)
          .groups,
  'proxy.definition': (api) => api.proxyDefinition('p'),
  'validate.proxies': (api) => api.validateProxies([
    {'name': 'a'},
  ]),
  'validate.filters': (api) => api.validateFilters(['x']),
  'convert.encodeLinks': (api) => api.encodeLinks([
    {'name': 'a'},
  ]),
  'convert.decodeLinks': (api) => api.decodeLinks(['ss://x']),
  'provider.list': (api) => api.providers(),
  'provider.get': (api) => api.provider('p', ProviderKind.rule),
  'ruleSet.dump': (api) => api.dumpRuleSet('/p.yaml'),
  'rule.list': (api) => api.ruleList(),
  'rule.match': (api) => api.matchRule('a.test', port: 443),
  'traffic.watch': (api) =>
      _first(api.watchTraffic(intervalMs: 1000, onlyProxy: true)),
  'connection.watch': (api) => _first(api.watchConnections(maxBatchMs: 250)),
  'connection.close': (api) async {
    await api.closeConnections(ids: [1, 2]);
    return api.closeConnections();
  },
  'dns.clearCache': (api) => api.clearDnsCache(),
  'dns.query': (api) => api.queryDns('a.test', type: 'AAAA'),
  'log.watch': (api) => _first(api.watchLogs(level: LogLevel.info)),
  'dns.watch': (api) => _first(api.watchDns()),
  'events.watch': (api) =>
      api.watchEvents(delays: true).first.timeout(const Duration(seconds: 2)),
  'mitm.certificate': (api) => api.mitmCertificate(),
  'mitm.validate': (api) => api.validateMitm({'hostname': <String>[]}),
  'mitm.issueCertificate': (api) => api.issueMitmCertificate('h'),
  'mitm.runScript': (api) =>
      api.runMitmScript('s', guard: const Duration(seconds: 5)),
  'mitm.exchanges': (api) => api.mitmExchanges(1),
  'mitm.query': (api) => api.mitmQuery(before: 1, limit: 1, since: 1),
  'mitm.exchange': (api) => api.mitmExchange(1),
  'mitm.body': (api) async {
    await api.mitmBody(1, response: true);
    return api.mitmBody(1, response: false);
  },
  'mitm.readModule': (api) => api.readMitmModule(
    '[Rule]',
    arguments: const {'a': '1'},
    attachments: const {'a.js': 'f.js'},
    language: 'zh-Hans',
    systemVersion: 'Version 17.4.1 (Build 21E236)',
    read: (answer) => answer,
  ),
  'mitm.moduleStatus': (api) => api.mitmModuleStatus(),
};

void main() {
  final schema = ApiSchema.load();

  test('every method of the schema is called by Dart or named as not', () {
    final names = schema.methods.map((method) => method['name']).toSet();
    expect(
      names.difference({..._calls.keys, ..._notCalledByDart, ..._retired}),
      isEmpty,
      reason: 'a method the schema gained that Dart neither calls nor lists',
    );
    expect(
      {..._calls.keys}.difference(names),
      isEmpty,
      reason: 'a call for a method the schema does not have',
    );
    expect(_notCalledByDart.difference(names), isEmpty);
  });

  test('the host lets through what Dart calls, and nothing else', () {
    final source = File('services/host/src/relay.rs').readAsStringSync();
    final name = RegExp(r'"([^"]+)"|\b([A-Z_]+)\b');
    final constants = {
      for (final match in RegExp(
        r'const ([A-Z_]+): &str = "([^"]+)";',
      ).allMatches(source))
        match[1]!: match[2]!,
    };
    final listed = {
      for (final list in ['EITHER', 'DIRECT'])
        ...name
            .allMatches(
              RegExp(
                'const $list: [^=]+= \\[([^\\]]+)\\];',
              ).firstMatch(source)![1]!,
            )
            .map((match) => match[1] ?? constants[match[2]]!),
    };
    expect(
      {..._calls.keys}.difference(listed),
      isEmpty,
      reason:
          'the host refuses these: see Calling The Core From Dart in '
          '.agents/ownership.md',
    );
    expect(listed.difference({..._calls.keys}), isEmpty);
  });

  for (final full in [true, false]) {
    group(full ? 'against full answers' : 'against minimal answers', () {
      for (final MapEntry(key: name, value: call) in _calls.entries) {
        test(name, () async {
          await answerEveryChoice(
            schema,
            call,
            full: full,
            adjust: coreFills(schema),
            check: (_, core) {
              expect(core.problems, isEmpty);
              expect(
                core.called,
                contains(name),
                reason: 'the call did not reach $name',
              );
            },
          );
        });
      }
    });
  }

  test('an answer that breaks the schema is noticed', () {
    expect(
      schema.validate(
        {'state': 'nonsense'},
        {r'$ref': '#/\$defs/EngineStatus'},
      ),
      isNotEmpty,
    );
    expect(
      schema.validate({'extra': 1}, {r'$ref': '#/\$defs/ConnectionCounter'}),
      isNotEmpty,
    );
  });
}

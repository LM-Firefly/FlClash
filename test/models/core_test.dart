import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

void main() {
  test('old VPN settings and snapshots retain defaults', () {
    expect(VpnProps.fromJson({}).inet4Address, '');
    expect(VpnProps.fromJson({}).inet6Address, '');
  });

  group('ExternalProvider', () {
    test('updatingKey uses provider_ prefix', () {
      final provider = ExternalProvider(
        name: 'MyProvider',
        type: 'Proxy',
        count: 5,
        vehicleType: 'HTTP',
        updateAt: DateTime.now(),
      );
      expect(provider.updatingKey, 'provider_Proxy_MyProvider');
    });
  });

  group('MitmExchange', () {
    test('reads a request still waiting on its response', () {
      final exchange = MitmExchange.fromJson({
        'id': 3,
        'start': '2026-10-28T00:00:00Z',
        'pending': true,
        'duration': 40,
        'method': 'POST',
        'url': 'https://a.test/new',
        'status': 0,
        'request-size': 7,
        'response-size': 0,
        'connection': 'connection-1',
        'original-url': 'https://a.test/old',
        'proto': 'HTTP/2.0',
        'ttfb': 0,
        'request-header': {
          'Host': ['a.test'],
          'Accept': ['a', 'b'],
        },
        'response-header': null,
        'actions': [
          {'kind': 'url-rewrite', 'detail': 'header'},
          {'kind': 'script', 'phase': 'request', 'detail': 'sign'},
        ],
        'route': {
          'rule': 'URLRegex',
          'rule-payload': '^https://a\\.test/new',
          'chains': ['A', 'G'],
        },
      });

      expect(exchange.originalUrl, 'https://a.test/old');
      expect(exchange.requestHeader['Accept'], ['a', 'b']);
      expect(exchange.responseHeader, isEmpty);
      expect(exchange.actions.last.phase, 'request');
      expect(exchange.error, isEmpty);
      expect(
        exchange.route,
        const MitmRoute(
          rule: 'URLRegex',
          rulePayload: r'^https://a\.test/new',
          chains: ['A', 'G'],
        ),
      );
      expect(
        MitmExchange.fromJson({'id': 4, 'start': '2026-10-28T00:00:00Z'}).route,
        isNull,
      );
    });

    test('a body reads with its flags left out', () {
      expect(
        MitmBody.fromJson(const {'data': 'aGk='}),
        const MitmBody(data: 'aGk='),
      );
      expect(
        MitmBody.fromJson(const {
          'data': '',
          'truncated': true,
          'encoding': 'compress',
        }),
        const MitmBody(truncated: true, encoding: 'compress'),
      );
    });
  });
}

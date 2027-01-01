import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

const _concord = CoreCapabilities(
  implementation: 'concord',
  version: '0.1.0',
  proxyTypes: {'direct', 'reject', 'ss', 'vmess', 'tuic'},
  transports: {'ws', 'grpc', 'h2', 'http'},
  ruleTypes: {'DOMAIN', 'MATCH'},
  ssPlugins: {'obfs', 'v2ray-plugin', 'shadow-tls'},
  congestionControllers: {'cubic', 'reno'},
);

CoreCapabilities _with({
  required Set<String> ssPlugins,
  required Set<String> congestionControllers,
}) => CoreCapabilities(
  implementation: _concord.implementation,
  version: _concord.version,
  proxyTypes: _concord.proxyTypes,
  transports: _concord.transports,
  ruleTypes: _concord.ruleTypes,
  ssPlugins: ssPlugins,
  congestionControllers: congestionControllers,
);

void main() {
  group('before a Core has reported', () {
    const capabilities = CoreCapabilities.everything();

    test('supports everything', () {
      expect(capabilities.restricted, isFalse);
      expect(capabilities.supportsProxyType('tailscale'), isTrue);
      expect(capabilities.supportsNetwork('mkcp'), isTrue);
      expect(capabilities.supportsSsPlugin('kcptun'), isTrue);
      expect(capabilities.supportsTunCongestionController('bbr3'), isTrue);
    });

    test('keeps every choice', () {
      const choices = ['tcp', 'mkcp'];

      expect(capabilities.supportedChoices(ProxyField.network, choices), [
        'tcp',
        'mkcp',
      ]);
    });
  });

  group('a Core that lists what it runs', () {
    const capabilities = _concord;

    test('is read as restricted to the report', () {
      expect(capabilities.restricted, isTrue);
      expect(capabilities.implementation, 'concord');
      expect(capabilities.version, '0.1.0');
      expect(capabilities.ruleTypes, {'DOMAIN', 'MATCH'});
    });

    test('hides the proxy types it does not list', () {
      expect(capabilities.supportsProxyType('vmess'), isTrue);
      expect(capabilities.supportsProxyType('tailscale'), isFalse);
      expect(capabilities.supportsProxyType('easytier'), isFalse);
    });

    test('keeps tcp and drops transports it does not list', () {
      final choices = ['tcp', 'ws', 'http', 'h2', 'grpc', 'mekya', 'mkcp'];

      expect(capabilities.supportedChoices(ProxyField.network, choices), [
        'tcp',
        'ws',
        'http',
        'h2',
        'grpc',
      ]);
    });

    test('drops the ss plugins of the tier it does not run', () {
      final choices = [
        'obfs',
        'v2ray-plugin',
        'gost-plugin',
        'shadow-tls',
        'restls',
        'jls',
        'kcptun',
      ];

      expect(capabilities.supportedChoices(ProxyField.plugin, choices), [
        'obfs',
        'v2ray-plugin',
        'shadow-tls',
      ]);
    });

    test('leaves other fields alone', () {
      const choices = ['a', 'b'];

      expect(capabilities.supportedChoices(ProxyField.obfs, choices), choices);
    });

    test('offers the congestion controls its TUN stack has', () {
      expect(capabilities.supportsTunCongestionController('cubic'), isTrue);
      expect(capabilities.supportsTunCongestionController('reno'), isTrue);
      expect(capabilities.supportsTunCongestionController('bbr'), isFalse);
    });
  });

  group('ss plugins and congestion controllers', () {
    test('follow what the Core reports', () {
      final capabilities = _with(
        ssPlugins: {'obfs', 'kcptun'},
        congestionControllers: {'cubic', 'bbr'},
      );

      expect(capabilities.supportsSsPlugin('kcptun'), isTrue);
      expect(capabilities.supportsSsPlugin('v2ray-plugin'), isFalse);
      expect(capabilities.supportsTunCongestionController('bbr'), isTrue);
      expect(capabilities.supportsTunCongestionController('reno'), isFalse);
    });

    test('an empty report means none', () {
      final capabilities = _with(ssPlugins: {}, congestionControllers: {});

      expect(capabilities.supportsSsPlugin('obfs'), isFalse);
      expect(capabilities.supportsTunCongestionController('cubic'), isFalse);
    });
  });
}

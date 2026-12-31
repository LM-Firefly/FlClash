import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a stored snell mode the core lacks is kept but not offered', () {
    const proxy = CustomProxy(
      id: 0,
      definition: {
        'type': 'snell',
        'obfs-opts': {'mode': 'restls'},
      },
    );
    expect(proxy.valueOf(ProxyField.obfsMode), 'restls');
    expect(proxy.choicesOf(ProxyField.obfsMode), [
      'http',
      'tls',
      'shadow-tls',
      'jls',
    ]);
  });

  group('MASQUE mode', () {
    const cloudflare = CustomProxy(
      id: 0,
      definition: {
        'name': 'warp',
        'type': 'masque',
        'server': 'a.example',
        'port': 443,
        'private-key': 'device',
        'public-key': 'endpoint',
        'ip': '172.16.0.2',
        'uri': 'https://a.example',
        'network': 'h3',
        'sni': 'b.example',
        'congestion-controller': 'bbr',
        'mtu': 1280,
        'dns': ['1.1.1.1'],
      },
    );
    const standard = CustomProxy(
      id: 0,
      definition: {
        'name': 'ip',
        'type': 'masque',
        'protocol': 'connect-ip',
        'server': 'a.example',
        'port': 443,
        'username': 'u',
        'password': 'p',
        'path': '/ip',
        'headers': {'X-A': '1'},
        'network': 'h1',
        'sni': 'b.example',
        'certificate': 'cert',
        'private-key': 'client',
        'mtu': 1280,
      },
    );

    test('without a protocol asks for the keys of Cloudflare', () {
      expect(cloudflare.requiredKeys, {
        'server',
        'port',
        'private-key',
        'public-key',
      });
      expect(cloudflare.fields, [
        ProxyField.masqueMode,
        ProxyField.privateKey,
        ProxyField.publicKey,
      ]);
      expect(cloudflare.options, contains(ProxyField.masqueUri));
      expect(cloudflare.options, isNot(contains(ProxyField.masquePath)));
      expect(cloudflare.choicesOf(ProxyField.masqueNetwork), [
        'h3',
        'h2',
        'h3-l4proxy',
      ]);
    });

    test('picked again leaves the node as it is', () {
      for (final (node, mode) in [(cloudflare, ''), (standard, 'connect-ip')]) {
        final written = node
            .withValue('tfo', true)
            .withValue('name-cert-verify', 'c.example')
            .withValue('alpn', ['h3']);
        expect(
          written.withField(ProxyField.masqueMode, mode).definition,
          written.definition,
        );
      }
    });

    test('connect-ip asks for no key and offers its own options', () {
      expect(standard.requiredKeys, {'server', 'port'});
      expect(standard.fields, [
        ProxyField.masqueMode,
        ProxyField.username,
        ProxyField.password,
      ]);
      expect(
        standard.options,
        containsAll([
          ProxyField.masquePath,
          ProxyField.headers,
          ProxyField.certificate,
          ProxyField.clientPrivateKey,
        ]),
      );
      for (final field in const [
        ProxyField.publicKey,
        ProxyField.masqueUri,
        ProxyField.ip,
        ProxyField.congestionController,
      ]) {
        expect(standard.options, isNot(contains(field)));
      }
      expect(standard.choicesOf(ProxyField.masqueNetwork), ['h3', 'h2', 'h1']);
    });

    test('keeps on a switch only what both modes read alike', () {
      final toStandard = cloudflare.withField(
        ProxyField.masqueMode,
        'connect-ip',
      );
      expect(toStandard.definition, {
        'name': 'warp',
        'type': 'masque',
        'protocol': 'connect-ip',
        'server': 'a.example',
        'port': 443,
        'network': 'h3',
        'sni': 'b.example',
        'mtu': 1280,
        'dns': ['1.1.1.1'],
      });
      expect(standard.withField(ProxyField.masqueMode, '').definition, {
        'name': 'ip',
        'type': 'masque',
        'server': 'a.example',
        'port': 443,
        'sni': 'b.example',
        'mtu': 1280,
      });
    });
  });
}

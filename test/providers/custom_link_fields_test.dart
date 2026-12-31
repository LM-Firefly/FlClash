import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const w = CustomProxy(id: 2, definition: {'name': 'W', 'type': 'wireguard'});

  group('what a link cannot say', () {
    Map<String, dynamic> socks(
      String name,
      String server, {
      int port = 1,
      bool? tls,
      bool? skip,
    }) => {
      'name': name,
      'type': 'socks5',
      'server': server,
      'port': port,
      'tls': ?tls,
      'skip-cert-verify': ?skip,
    };
    // Read back, each says to skip the check, and none says TLS.
    Map<String, dynamic> read(String name, String server, {int port = 1}) =>
        socks(name, server, port: port, skip: true);
    final one = CustomProxy(id: 1, definition: socks('A', 'a', tls: true));
    final other = CustomProxy(
      id: 3,
      definition: socks('B', 'b', tls: true, skip: true),
    );
    List<CustomProxy> apply(String text, List<Map<String, dynamic>> lines) =>
        ShareLinkEdit.read(
          text,
          previous: [one, w, other],
          links: ['a#A', '', 'b#B'],
        ).apply(
          groupNames: const {},
          linked: {1: read('A', 'a'), 3: read('B', 'b')},
          {
            for (final (index, line) in lines.indexed) index + 1: [line],
          },
        );

    test('stays with a renamed proxy, and one without a link stays', () {
      final proxies = apply('a#C\nb#B', [read('C', 'a')]);
      expect(proxies.map((proxy) => proxy.definition), [
        w.definition,
        socks('C', 'a', tls: true),
        other.definition,
      ]);
    });

    test('stays with its server when two names trade', () {
      final proxies = apply('a#B\nb#A', [read('B', 'a'), read('A', 'b')]);
      expect(proxies.where((proxy) => proxy.id != w.id), [
        CustomProxy(id: 3, definition: socks('B', 'a', tls: true)),
        CustomProxy(id: 1, definition: socks('A', 'b', tls: true, skip: true)),
      ]);
    });

    test('goes to one line alone', () {
      final added = read('A', 'c', port: 2);
      final proxies = apply('a#C\nc:2#A\nb#B', [read('C', 'a'), added]);
      expect(
        proxies.singleWhere((proxy) => proxy.name == 'C').definition,
        socks('C', 'a', tls: true),
      );
      expect(
        proxies.singleWhere((proxy) => proxy.name == 'A').definition,
        added,
      );
    });
  });
}

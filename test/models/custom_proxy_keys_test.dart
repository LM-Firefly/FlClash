import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/editor/clash_schema.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/concord_config.dart';

void main() {
  test('the editor completes every key the form offers', () {
    final proxy = clashConfigSchema.fields['proxies']!.entry!;
    final missing = <String, Set<String>>{};
    for (final type in customProxyTypes) {
      var all = CustomProxy(id: 0, definition: {'type': type});
      for (final field in ProxyField.values) {
        if (field.kind == ProxyFieldKind.toggle) {
          all = all.withValueAt(field.path, true);
        }
      }
      final offered = {
        for (final field in [...all.fields, ...all.options]) field.path.first,
      };
      final left = offered.difference(proxy.fields.keys.toSet()).difference({
        ...?proxy.variants[type]?.keys,
      });
      if (left.isNotEmpty) missing[type] = left;
    }
    expect(missing, isEmpty);
  });

  test('every key the form offers is one the core parses for that type', () {
    final functions = concordProxyReaders();
    Set<String> topKeys(Iterable<String> names) => {
      for (final name in names) ...functions[name]!.top,
    };
    Set<String> nestedKeys(Iterable<String> names) => {
      for (final name in names) ...functions[name]!.nested,
    };
    const tls = ['tls_fields', 'certificates', 'ech_opts'];
    const congestion = ['congestion_controller', 'bbr_profile'];
    const covers = ['tls_opts', 'reality_opts', 'shadow_tls_layer', 'jls_opts'];
    const v2ray = [
      ...tls,
      ...covers,
      'network_transport',
      'ws_opts',
      'xhttp_opts',
    ];
    const masqueStack = ['ip_stack', 'remote_dns'];
    const parsers = {
      'ss': ['parse_ss'],
      'ssr': ['parse_ssr'],
      'socks5': ['parse_socks5', 'plain_tls', 'certificates'],
      'http': ['parse_http', 'plain_tls', 'certificates'],
      'vmess': ['parse_vmess', 'packet_fields', ...v2ray],
      'vless': ['parse_vless', 'packet_fields', ...v2ray],
      'trojan': ['parse_trojan', ...v2ray],
      'anytls': ['parse_anytls', ...tls, 'shadow_tls_layer', 'jls_opts'],
      'naive': ['naive', ...tls],
      'snell': ['parse_snell'],
      'hysteria': ['parse_hysteria', ...tls],
      'hysteria2': ['parse_hysteria2', 'bbr_profile', ...tls],
      'tuic': ['parse_tuic', ...congestion, ...tls],
      'wireguard': ['parse_wireguard', 'ip_stack', 'remote_dns'],
      'shadowquic': ['parse_shadowquic', ...congestion],
      'trusttunnel': ['trusttunnel', ...congestion, ...tls],
      'gost-relay': ['gost_relay_opts', 'certificates'],
      'ssh': ['parse_ssh'],
      'mieru': ['parse_mieru'],
      'easytier': ['easytier'],
      'masque': ['kind', 'cloudflare', ...masqueStack, ...congestion],
      'openvpn': ['openvpn', 'ip_stack', 'remote_dns'],
      'rematch': ['rematch'],
      'direct': <String>[],
      'dns': <String>[],
      'reject': <String>[],
    };
    const connectIp = ['kind', 'connect_ip', ...masqueStack, 'certificates'];
    const nested = {
      'ws-opts': ['ws_opts'],
      'xhttp-opts': ['xhttp_opts'],
      'http-opts': ['network_transport'],
      'h2-opts': ['network_transport'],
      'grpc-opts': ['network_transport'],
      'reality-opts': ['reality_opts'],
      'ech-opts': ['ech_opts'],
      'shadow-tls-opts': ['shadow_tls_layer'],
      'jls-opts': ['jls_auth'],
      'ss-opts': ['parse_trojan'],
      'realm-opts': ['hysteria2_realm'],
      'smux': ['smux_opts'],
      'brutal-opts': ['smux_opts'],
    };
    const pluginParsers = {
      'obfs': ['parse_ss'],
      'v2ray-plugin': ['websocket_plugin'],
      'gost-plugin': ['websocket_plugin'],
      'shadow-tls': ['shadow_tls_opts'],
      'jls': ['jls_plugin'],
    };
    const obfsParsers = {
      'http': ['parse_snell'],
      'tls': ['parse_snell'],
      'shadow-tls': ['parse_snell', 'shadow_tls_opts'],
      'jls': ['parse_snell', 'jls_plugin'],
    };
    expect(
      topKeys(['easytier']),
      containsAll([
        'network-name',
        'network-secret',
        'peers',
        'ipv4',
        'hostname',
        'exit-nodes',
      ]),
      reason: 'the editor lays these out in a section outside ProxyField',
    );

    expect(
      parsers.keys.toSet(),
      customProxyTypes.toSet().intersection(
        concordSupportedKeys('proxy-types'),
      ),
    );
    final checked = <ProxyField>{};
    for (final MapEntry(key: type, value: names) in parsers.entries) {
      var all = CustomProxy(id: 0, definition: {'type': type});
      for (final field in ProxyField.values) {
        if (field.kind == ProxyFieldKind.toggle) {
          all = all.withValueAt(field.path, true);
        }
      }
      final variants = [
        all,
        for (final selector in const [
          ProxyField.network,
          ProxyField.plugin,
          ProxyField.obfsMode,
          ProxyField.obfs,
        ])
          for (final choice in all.choicesOf(selector))
            all.withValueAt(selector.path, choice),
        if (type == 'masque')
          all.withValueAt(ProxyField.masqueMode.path, 'connect-ip'),
      ];
      for (final proxy in variants) {
        final ownReaders = proxy.definition['protocol'] == 'connect-ip'
            ? connectIp
            : names;
        final top = topKeys([...ownReaders, 'common_opts', 'smux_opts']);
        final offered = {...proxy.fields, ...proxy.options};
        expect(
          {for (final field in offered) field.path.join('.')},
          hasLength(offered.length),
          reason: '$type offers one key in two rows',
        );
        for (final field in offered) {
          checked.add(field);
          final path = field.path;
          expect(
            top,
            contains(path.first.toLowerCase()),
            reason: '$type $field',
          );
          if (path.length == 1 || path.last == 'Host') continue;
          final parent = path[path.length - 2];
          final readers = switch (parent) {
            'plugin-opts' =>
              pluginParsers[proxy.valueOf(ProxyField.plugin)] ?? const [],
            'obfs-opts' =>
              obfsParsers[proxy.valueOf(ProxyField.obfsMode)] ?? names,
            _ => nested[parent] ?? ownReaders,
          };
          expect(
            nestedKeys(readers),
            contains(path.last),
            reason: '$type $field',
          );
        }
      }
    }
    expect(ProxyField.values.toSet().difference(checked), isEmpty);
  });
}

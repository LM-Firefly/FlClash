import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxy_fields.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/concord_config.dart';

/// The keys each function of the core's proxy parser reads, by function name,
/// with the `parse` of a file of its own named after the file.
Map<String, ({Set<String> top, Set<String> nested})> _parserFunctions() {
  const root = 'concord/crates/config/src';
  final function = RegExp(
    r'^(?:pub(?:\([^)]*\))? )?fn (\w+)[\s\S]*?^\}',
    multiLine: true,
  );
  final read = RegExp(
    r'(?:\b(\w+)\s*\.(?:req_string|string|strings|boolean|opt_bool|opt_string|'
    r'opt_u16|u16|req_u16|u32|u64|i64|loose|string_map|list_map|u8_list|sub|'
    r'object|mark|has|raw)\(\s*'
    r'|\b(?:headers|seconds|reuse_settings|tls_opts|tls_without_reality|'
    r'uot_version|placement)'
    r'\((?:&mut )?(\w+),\s*'
    r'|\bport_or_ports\(f, port, '
    r'|\bnon_negative\('
    r'|\blet\s+\w+\s*=\s*'
    r')"([\w-]+)"',
  );
  final functions = <String, ({Set<String> top, Set<String> nested})>{};
  for (final file in const [
    'proxy/parse',
    'proxy/parse/easytier',
    'proxy/parse/gost_relay',
    'proxy/parse/masque',
    'proxy/parse/naive',
    'proxy/parse/ss',
    'proxy/parse/tls',
    'proxy/parse/transport',
    'proxy/parse/trusttunnel',
    'proxy/parse/wireguard',
    'proxy/openvpn',
    'proxy/rematch',
    'congestion',
  ]) {
    final source = File('$root/$file.rs').readAsStringSync();
    for (final match in function.allMatches(source)) {
      final name = match.group(1)!;
      final body = match.group(0)!;
      final takesSubMap = body.contains('(mut f: Fields<');
      final top = <String>{};
      final nested = <String>{};
      for (final key in read.allMatches(body)) {
        final receiver = key.group(1) ?? key.group(2) ?? 'f';
        const nodeMapNames = {'f', 'fields'};
        final ofNode = nodeMapNames.contains(receiver) && !takesSubMap;
        (ofNode ? top : nested).add(key.group(3)!);
      }
      functions[name == 'parse' ? file.split('/').last : name] = (
        top: top,
        nested: nested,
      );
    }
  }
  return functions;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('customProxyTypes names only types the core knows', () {
    expect(concordProxyTypes(), containsAll(customProxyTypes));
  });

  test('a plugin offers only the plugin-opts keys it reads', () {
    List<ProxyField> optionsOf(String plugin) => CustomProxy(
      id: 0,
      definition: {'type': 'ss', 'plugin': plugin},
    ).options;
    expect(optionsOf('kcptun'), contains(ProxyField.pluginMode));
    expect(optionsOf('kcptun'), isNot(contains(ProxyField.pluginHost)));
    expect(optionsOf('shadow-tls'), contains(ProxyField.pluginHost));
    expect(optionsOf('shadow-tls'), isNot(contains(ProxyField.pluginMode)));
    expect(
      optionsOf('shadow-tls'),
      containsAll([ProxyField.pluginPassword, ProxyField.pluginVersion]),
    );
    expect(
      optionsOf('restls'),
      containsAll([ProxyField.pluginPassword, ProxyField.pluginVersionHint]),
    );
    expect(
      optionsOf('jls'),
      containsAll([ProxyField.pluginUsername, ProxyField.pluginPassword]),
    );
    expect(
      [
        'obfs',
        'v2ray-plugin',
        'gost-plugin',
        'shadow-tls',
        'restls',
        'jls',
        'kcptun',
      ],
      const CustomProxy(
        id: 0,
        definition: {'type': 'ss'},
      ).choicesOf(ProxyField.plugin),
    );
  });

  test('a node keeps the keys the form has no row for', () {
    const node = CustomProxy(
      id: 0,
      definition: {
        'type': 'wireguard',
        'allowed-ips': ['0.0.0.0/0'],
        'reduce-rtt': true,
      },
    );

    final definition = node.withType('tuic').withType('wireguard').definition;
    expect(definition['allowed-ips'], ['0.0.0.0/0']);
    expect(definition['reduce-rtt'], isTrue);
  });

  test('choosing a plugin fills a mode that plugin takes', () {
    CustomProxy pick(CustomProxy proxy, String plugin) =>
        proxy.withField(ProxyField.plugin, plugin);
    Object? modeOf(CustomProxy proxy) => proxy.valueOf(ProxyField.pluginMode);

    expect(ProxyField.pluginMode.kind, ProxyFieldKind.choice);
    final obfs = pick(
      const CustomProxy(id: 0, definition: {'type': 'ss'}),
      'obfs',
    );
    expect(modeOf(obfs), 'http');
    final overTls = obfs.withField(ProxyField.pluginMode, 'tls');
    expect(modeOf(pick(overTls, 'obfs')), 'tls');
    expect(modeOf(pick(overTls, 'v2ray-plugin')), 'websocket');
    expect(modeOf(pick(overTls, 'gost-plugin')), 'websocket');
    expect(modeOf(pick(overTls, 'shadow-tls')), isNull);
  });

  test('naive offers no key the core refuses or ignores on it', () {
    const overH2 = CustomProxy(id: 0, definition: {'type': 'naive'});
    final overQuic = overH2.withField(ProxyField.quic, true);

    expect(
      {
        for (final field in overQuic.options) field.path.first,
      }.intersection(const {
        'alpn',
        'certificate',
        'client-fingerprint',
        'private-key',
        'reality-opts',
      }),
      isEmpty,
    );
    const quicOnly = [
      ProxyField.quicCongestionControl,
      ProxyField.quicSessionReceiveWindow,
    ];
    for (final field in quicOnly) {
      expect(overH2.options, isNot(contains(field)));
      expect(overQuic.options, contains(field));
    }
  });

  test('gost-plugin offers ECH only over TLS', () {
    List<ProxyField> offered(String plugin, {required bool tls}) => CustomProxy(
      id: 0,
      definition: {
        'type': 'ss',
        'plugin': plugin,
        'plugin-opts': {'tls': tls},
      },
    ).options;

    expect(
      offered('gost-plugin', tls: false),
      isNot(contains(ProxyField.pluginEch)),
    );
    expect(offered('gost-plugin', tls: true), contains(ProxyField.pluginEch));
    expect(offered('v2ray-plugin', tls: false), contains(ProxyField.pluginEch));
  });

  test('every key the form offers is one the core parses for that type', () {
    final functions = _parserFunctions();
    Set<String> topKeys(Iterable<String> names) => {
      for (final name in names) ...functions[name]!.top,
    };
    Set<String> nestedKeys(Iterable<String> names) => {
      for (final name in names) ...functions[name]!.nested,
    };
    const tls = ['tls_fields', 'ech_opts', 'certificates'];
    const covers = ['tls_opts', 'reality_opts', 'shadow_tls_layer', 'jls_opts'];
    const v2ray = [
      ...tls,
      ...covers,
      'network_transport',
      'ws_opts',
      'xhttp_opts',
    ];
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
      'hysteria2': ['parse_hysteria2', ...tls, 'bbr_profile'],
      'tuic': ['parse_tuic', ...tls, 'congestion_controller', 'bbr_profile'],
      'wireguard': ['parse_wireguard'],
      'shadowquic': [
        'parse_shadowquic',
        'congestion_controller',
        'bbr_profile',
      ],
      'gost-relay': ['gost_relay_opts', 'certificates'],
      'ssh': ['parse_ssh'],
      'mieru': ['parse_mieru'],
      'easytier': ['easytier'],
      'masque': ['masque', 'congestion_controller', 'bbr_profile'],
      'trusttunnel': [
        'trusttunnel',
        ...tls,
        'congestion_controller',
        'bbr_profile',
      ],
      'openvpn': ['openvpn'],
      'rematch': ['rematch'],
      'direct': <String>[],
      'dns': <String>[],
      'reject': <String>[],
    };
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
      'realm-opts': ['parse_hysteria2', 'hysteria2_realm'],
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
    // Choices the core sets the whole node aside for.
    const unsupported = {'mkcp', 'mekya', 'restls', 'kcptun'};

    expect(
      parsers.keys.toSet(),
      customProxyTypes.toSet().intersection(
        concordSupportedKeys('proxy-types'),
      ),
    );
    final checked = <ProxyField>{};
    for (final MapEntry(key: type, value: names) in parsers.entries) {
      final top = topKeys([...names, 'common_opts', 'smux_opts']);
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
            if (!unsupported.contains(choice))
              all.withValueAt(selector.path, choice),
      ];
      for (final proxy in variants) {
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
          if (path.length == 1 || path.last == 'Host') {
            continue;
          }
          final parent = path[path.length - 2];
          final readers = switch (parent) {
            'plugin-opts' =>
              pluginParsers[proxy.valueOf(ProxyField.plugin)] ?? const [],
            'obfs-opts' =>
              obfsParsers[proxy.valueOf(ProxyField.obfsMode)] ?? names,
            _ => nested[parent] ?? names,
          };
          expect(
            nestedKeys(readers),
            contains(path.last),
            reason: '$type $field',
          );
        }
      }
    }
    // The rest belong to transports and plugins the core does not have, or
    // to types it sets aside.
    expect(ProxyField.values.toSet().difference(checked), {
      ProxyField.key,
      ProxyField.mkcpSeed,
      ProxyField.mkcpHeader,
      ProxyField.mekyaUrl,
      ProxyField.pluginVersionHint,
      ProxyField.pluginRestlsScript,
      ProxyField.pluginKey,
      ProxyField.pluginCrypt,
      ProxyField.smuxStatistic,
    });
  });

  test('a key two types name differently follows the type that wrote it', () {
    CustomProxy of(Map<String, dynamic> definition) =>
        CustomProxy(id: 0, definition: definition);

    final signIn = of({'type': 'ssh', 'private-key': 'pem'});
    expect(signIn.options, contains(ProxyField.sshPrivateKey));
    expect(signIn.withType('trojan').definition, {'type': 'trojan'});
    final clientAuth = of({'type': 'trojan', 'private-key': 'pem'});
    expect(clientAuth.withType('vless').definition['private-key'], 'pem');
    expect(clientAuth.withType('wireguard').definition, {'type': 'wireguard'});
    expect(
      of({
        'type': 'vless',
        'reserved': [162, 162, 5],
      }).withType('wireguard').definition['reserved'],
      [162, 162, 5],
    );
    expect(
      of({'type': 'vless', 'network': 'ws'}).withType('vmess').definition,
      {'type': 'vmess', 'network': 'ws', 'cipher': 'auto', 'alterId': 0},
    );
    expect(
      of({'type': 'wireguard', 'ip': '10.0.0.2'}).withType('masque').definition,
      {'type': 'masque', 'ip': '10.0.0.2'},
    );
    expect(
      of({'type': 'tuic', 'ip': '192.0.2.1'}).withType('wireguard').definition,
      {'type': 'wireguard'},
    );
    expect(
      of({'type': 'hysteria', 'auth': 'YWJj'}).withType('openvpn').definition,
      {'type': 'openvpn'},
    );
    expect(
      of({'type': 'vless', 'ip': '10.0.0.2'}).withType('wireguard').definition,
      {'type': 'wireguard', 'ip': '10.0.0.2'},
    );
    expect(of({'type': 'ss', 'network': 'tcp'}).withType('vmess').definition, {
      'type': 'vmess',
      'network': 'tcp',
      'cipher': 'auto',
      'alterId': 0,
    });
    expect(
      of({'type': 'trojan', 'auth': 'YWJj'}).withType('hysteria').definition,
      {'type': 'hysteria', 'auth': 'YWJj'},
    );
  });

  test('every form field has a label', () {
    for (final field in ProxyField.values) {
      expect(field.label(currentAppLocalizations), isNotEmpty);
    }
  });

  test('the form always shows every key a type requires', () {
    const notInProtocolFields = {
      'zerotier': {'network'},
      'easytier': {'network-name', 'peers'},
    };
    for (final type in customProxyTypes) {
      final proxy = CustomProxy(id: 0, definition: {'type': type});
      expect(
        {for (final field in proxy.fields) field.path.single},
        containsAll(
          proxy.requiredKeys.difference({
            'server',
            'port',
            ...?notInProtocolFields[type],
          }),
        ),
        reason: type,
      );
    }
  });

  test('an easytier proxy marks peers required only without listeners', () {
    Set<String> requiredWith(Map<String, dynamic> keys) => CustomProxy(
      id: 0,
      definition: {'type': 'easytier', ...keys},
    ).requiredKeys;

    expect(requiredWith({}), {'network-name', 'peers'});
    expect(
      requiredWith({
        'listeners': ['tcp://0.0.0.0:11010'],
      }),
      {'network-name'},
    );
  });

  test('a nested field adds and drops the maps that hold it, in any case the '
      'core reads', () {
    const proxy = CustomProxy(
      id: 0,
      definition: {'type': 'vless', 'network': 'ws'},
    );
    final withHost = proxy.withField(ProxyField.wsHost, 'cdn.example');

    expect(withHost.definition['ws-opts'], {
      'headers': {'Host': 'cdn.example'},
    });
    expect(withHost.valueOf(ProxyField.wsHost), 'cdn.example');
    expect(
      withHost.withField(ProxyField.wsHost, null).definition,
      proxy.definition,
    );

    const lower = CustomProxy(
      id: 0,
      definition: {
        'type': 'vless',
        'network': 'ws',
        'ws-opts': {
          'headers': {'host': 'a.example'},
        },
      },
    );
    expect(lower.valueOf(ProxyField.wsHost), 'a.example');
    expect(
      lower.withField(ProxyField.wsHost, 'b.example').definition['ws-opts'],
      {
        'headers': {'host': 'b.example'},
      },
    );
  });

  test('a header map leaves Host to its own field and keeps listed values', () {
    const proxy = CustomProxy(
      id: 0,
      definition: {
        'type': 'vmess',
        'network': 'http',
        'http-opts': {
          'headers': {
            'Host': ['a.example', 'b.example'],
            'Accept': ['text/html', 'application/xml'],
          },
        },
      },
    );

    expect(proxy.stringMapOf(ProxyField.httpHeaders), {
      'Accept': 'text/html, application/xml',
    });
    expect(
      proxy.withEntries(ProxyField.httpHeaders, {
        'Accept': 'text/html, application/xml',
        'Connection': 'keep-alive',
      }).definition['http-opts'],
      {
        'headers': {
          'Host': ['a.example', 'b.example'],
          'Accept': ['text/html', 'application/xml'],
          'Connection': ['keep-alive'],
        },
      },
    );
    expect(
      proxy.withEntries(ProxyField.httpHeaders, {}).definition['http-opts'],
      {
        'headers': {
          'Host': ['a.example', 'b.example'],
        },
      },
    );

    const ws = CustomProxy(
      id: 0,
      definition: {
        'type': 'vless',
        'network': 'ws',
        'ws-opts': {
          'headers': {'host': 'a.example', 'User-Agent': 'a'},
        },
      },
    );
    expect(ws.stringMapOf(ProxyField.wsHeaders), {'User-Agent': 'a'});
    expect(
      ws.withEntries(ProxyField.wsHeaders, {
        'User-Agent': 'b',
      }).definition['ws-opts'],
      {
        'headers': {'host': 'a.example', 'User-Agent': 'b'},
      },
    );
  });

  test('a changed value drops the options only the old one made available', () {
    const proxy = CustomProxy(
      id: 0,
      definition: {
        'type': 'vless',
        'network': 'ws',
        'packet-encoding': 'xudp',
        'ws-opts': {
          'path': '/a',
          'headers': {'Host': 'a.example'},
          'max-early-data': 2048,
        },
      },
    );

    expect(proxy.withField(ProxyField.network, 'grpc').definition, {
      'type': 'vless',
      'network': 'grpc',
      'packet-encoding': 'xudp',
    });
    expect(
      const CustomProxy(
        id: 0,
        definition: {
          'type': 'hysteria2',
          'obfs': 'salamander',
          'obfs-password': 'pw',
        },
      ).withField(ProxyField.obfs, null).definition,
      {'type': 'hysteria2'},
    );
  });

  test('a new type keeps what it reads alike and starts from the values '
      'nearly every server takes', () {
    const proxy = CustomProxy(
      id: 0,
      definition: {
        'name': 'a',
        'type': 'ss',
        'cipher': 'aes-256-gcm',
        'password': 'pw',
        'udp-over-tcp': true,
      },
    );

    final vmess = proxy.withType('vmess');
    expect(vmess.definition, {
      'name': 'a',
      'type': 'vmess',
      'cipher': 'auto',
      'alterId': 0,
    });
    expect(vmess.definition.keys.first, 'name');
    expect(vmess.withType('ss').definition, {'name': 'a', 'type': 'ss'});
    expect(
      proxy
          .withField(ProxyField.cipher, 'aes-128-gcm')
          .withType('vmess')
          .definition['cipher'],
      'aes-128-gcm',
    );
    expect(proxy.withType('trojan').definition, {
      'name': 'a',
      'type': 'trojan',
      'password': 'pw',
    });
    expect(proxy.withType('ss'), same(proxy));
  });
}

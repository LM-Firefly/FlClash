import 'package:fl_clash/models/generated/concord_tiers.dart';
import 'package:fl_clash/models/proxy_values.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

enum YamlKind { scalar, map, list }

/// Where a scalar's completions come from besides [YamlSchema.values].
enum YamlScalar {
  plain,
  rule,
  rulePayload,
  policy,

  /// A policy the core looks up once the config is loaded, when GLOBAL exists.
  outbound,
  proxyProvider,
  ruleProvider,
  subRule,
}

const _appliedTiers = {ConcordTier.t0, ConcordTier.t1};

bool _concordApplies(String section, String name) =>
    _appliedTiers.contains(concordKeyTiers[section]![name]);

final _offered = Expando<Object>();

/// The part of the Clash configuration the editor completes against. A map
/// lists its [fields], plus [variants] keyed by the value of its `type`; a map
/// with free keys and a list both describe their members with [entry].
///
/// A node naming a [concordSection] offers only what Concord applies of its
/// variants, or else of its fields or values.
class YamlSchema {
  final YamlKind kind;
  final Map<String, YamlSchema> _fields;
  final Map<String, Map<String, YamlSchema>> _variants;

  /// By `type` and then `protocol`, the fields read in place of the variant's.
  final Map<String, Map<String, Map<String, YamlSchema>>> protocols;
  final YamlSchema? entry;
  final List<String> _values;
  final YamlScalar scalar;
  final String? concordSection;

  const YamlSchema.scalar([List<String> values = const []])
    : this.of(YamlScalar.plain, values);

  const YamlSchema.of(this.scalar, [List<String> values = const []])
    : kind = YamlKind.scalar,
      _fields = const {},
      _variants = const {},
      protocols = const {},
      entry = null,
      _values = values,
      concordSection = null;

  const YamlSchema.concordValues(
    String this.concordSection,
    List<String> values,
  ) : kind = YamlKind.scalar,
      _fields = const {},
      _variants = const {},
      protocols = const {},
      entry = null,
      _values = values,
      scalar = YamlScalar.plain;

  const YamlSchema.map(
    Map<String, YamlSchema> fields, {
    Map<String, Map<String, YamlSchema>> variants = const {},
    this.protocols = const {},
    this.concordSection,
  }) : kind = YamlKind.map,
       _fields = fields,
       _variants = variants,
       entry = null,
       _values = const [],
       scalar = YamlScalar.plain;

  const YamlSchema.dict(YamlSchema this.entry)
    : kind = YamlKind.map,
      _fields = const {},
      _variants = const {},
      protocols = const {},
      _values = const [],
      scalar = YamlScalar.plain,
      concordSection = null;

  const YamlSchema.list(YamlSchema this.entry)
    : kind = YamlKind.list,
      _fields = const {},
      _variants = const {},
      protocols = const {},
      _values = const [],
      scalar = YamlScalar.plain,
      concordSection = null;

  T _applied<T extends Object>(T all, T Function(String section) pick) {
    final section = concordSection;
    if (section == null) {
      return all;
    }
    return (_offered[this] ??= pick(section)) as T;
  }

  Map<String, YamlSchema> get fields =>
      kind == YamlKind.map && _variants.isEmpty
      ? _applied(_fields, (section) => _appliedOf(section, _fields))
      : _fields;

  Map<String, Map<String, YamlSchema>> get variants => _variants.isEmpty
      ? _variants
      : _applied(_variants, (section) => _appliedOf(section, _variants));

  List<String> get values => kind == YamlKind.scalar
      ? _applied(
          _values,
          (section) => [
            for (final value in _values)
              if (_concordApplies(section, value)) value,
          ],
        )
      : _values;

  /// Every field this map describes, Concord's tiers aside.
  @visibleForTesting
  Iterable<String> get listedFields => _fields.keys;

  static Map<String, V> _appliedOf<V>(String section, Map<String, V> all) => {
    for (final MapEntry(:key, :value) in all.entries)
      if (_concordApplies(section, key)) key: value,
  };

  String get hint => switch (kind) {
    YamlKind.map => '{…}',
    YamlKind.list => '[…]',
    YamlKind.scalar when values.length > 3 =>
      '${values.take(3).join(' | ')} | …',
    YamlKind.scalar => values.join(' | '),
  };

  /// The fields of a map whose `type` is [type], all variants when unknown.
  Map<String, YamlSchema> fieldsFor(String? type, [String? protocol]) {
    if (variants.isEmpty) {
      return fields;
    }
    final variant = protocols[type]?[protocol] ?? variants[type];
    return {
      ...fields,
      if (variant != null)
        ...variant
      else ...{
        for (final fields in protocolFields) ...fields,
        for (final fields in variants.values) ...fields,
      },
    };
  }

  Iterable<Map<String, YamlSchema>> get protocolFields =>
      protocols.values.expand((byProtocol) => byProtocol.values);
}

enum EditorSchema {
  config(clashConfigSchema),
  dns(_dns, 'dns'),
  ntp(_ntp, 'ntp'),
  sniffer(_sniffer, 'sniffer'),
  proxy(_proxy),
  proxyGroup(_customProxyGroup, 'proxy-groups'),
  rules(_rules),
  shareLinks(_str),
  provider(_providerFile);

  final YamlSchema root;

  /// The configuration key that holds this part, which a pasted fragment may
  /// still carry.
  final String? section;

  const EditorSchema(this.root, [this.section]);
}

const _str = YamlSchema.scalar();
const _bool = YamlSchema.scalar(['true', 'false']);
const _strList = YamlSchema.list(_str);
const _policy = YamlSchema.of(YamlScalar.policy);
const _outbound = YamlSchema.of(YamlScalar.outbound);
const _headers = YamlSchema.dict(_strList);

const _ruleExamples = {
  'DOMAIN': 'example.com',
  'DOMAIN-SUFFIX': 'example.com',
  'DOMAIN-KEYWORD': 'example',
  'DOMAIN-WILDCARD': '*.example.com',
  'DOMAIN-REGEX': r'^.*\.example\.com$',
  'GEOSITE': 'cn',
  'IP-CIDR': '192.168.0.0/16',
  'IP-CIDR6': 'fc00::/7',
  'IP-SUFFIX': '8.8.8.8/24',
  'IP-ASN': '13335',
  'GEOIP': 'CN',
  'SRC-GEOIP': 'CN',
  'SRC-IP-ASN': '13335',
  'SRC-IP-CIDR': '192.168.1.0/24',
  'SRC-IP-SUFFIX': '192.168.1.1/24',
  'DST-PORT': '443',
  'SRC-PORT': '7777',
  'IN-PORT': '7890',
  'IN-TYPE': 'SOCKS/HTTP',
  'IN-USER': 'user',
  'IN-NAME': 'listener',
  'REMATCH-NAME': 'rematch',
  'PROCESS-NAME': 'curl',
  'PROCESS-NAME-REGEX': '.*telegram.*',
  'PROCESS-NAME-WILDCARD': '*telegram*',
  'PROCESS-PATH': '/usr/bin/curl',
  'PROCESS-PATH-REGEX': '.*bin/curl',
  'PROCESS-PATH-WILDCARD': '/usr/bin/*',
  'UID': '1001',
  'NETWORK': 'udp',
  'DSCP': '4',
  'URL-REGEX': r'^https?://example\.com/',
  'USER-AGENT': 'curl*',
  'SCRIPT': 'name',
  'RULE-SET': 'provider',
  'SUB-RULE': '(NETWORK,tcp)',
  'AND': '((DOMAIN,…),(NETWORK,udp))',
  'OR': '((DOMAIN,…),(NETWORK,udp))',
  'NOT': '((DOMAIN,…))',
  'MATCH': '',
};

final ruleTypes = {
  for (final MapEntry(:key, :value) in _ruleExamples.entries)
    if (_concordApplies('rule-types', key)) key: value,
};

const rulePayloadValues = {
  'GEOSITE': [
    'cn',
    'geolocation-!cn',
    'geolocation-cn',
    'private',
    'category-ads-all',
    'gfw',
    'google',
    'youtube',
    'github',
    'microsoft',
    'apple',
    'openai',
    'anthropic',
    'telegram',
    'twitter',
    'facebook',
    'netflix',
    'spotify',
    'steam',
    'tiktok',
    'bilibili',
  ],
  'GEOIP': [
    'CN',
    'private',
    'LAN',
    'telegram',
    'google',
    'netflix',
    'facebook',
    'twitter',
    'cloudflare',
  ],
  'SRC-GEOIP': ['CN', 'private', 'LAN'],
  'NETWORK': ['tcp', 'udp'],
  'IN-TYPE': [
    'HTTP',
    'HTTPS',
    'SOCKS4',
    'SOCKS5',
    'REDIR',
    'TPROXY',
    'TUN',
    'INNER',
    'SOCKS',
    'SHADOWSOCKS',
    'SNELL',
    'VMESS',
    'VLESS',
    'TROJAN',
    'TUNNEL',
    'TUIC',
    'HYSTERIA2',
    'ANYTLS',
    'MIERU',
    'SUDOKU',
    'TRUSTTUNNEL',
    'SHADOWQUIC',
    'NAIVE',
    'MASQUE',
  ],
};

const ruleOptions = ['no-resolve', 'src'];

const _nameserver = YamlSchema.list(
  YamlSchema.scalar([
    'https://dns.alidns.com/dns-query',
    'https://doh.pub/dns-query',
    'https://dns.google/dns-query',
    'https://cloudflare-dns.com/dns-query',
    'tls://dns.alidns.com',
    'tls://1.1.1.1',
    'quic://dns.adguard-dns.com',
    '223.5.5.5',
    '119.29.29.29',
    '8.8.8.8',
    '1.1.1.1',
    'system',
    'dhcp://en0',
  ]),
);

const _clientFingerprint = YamlSchema.scalar(clientFingerprints);

const _ipVersion = YamlSchema.scalar([
  'dual',
  'ipv4',
  'ipv6',
  'ipv4-prefer',
  'ipv6-prefer',
]);

const _smux = YamlSchema.map({
  'enabled': _bool,
  'protocol': YamlSchema.scalar(smuxProtocols),
  'max-connections': _str,
  'min-streams': _str,
  'max-streams': _str,
  'padding': _bool,
  'statistic': _bool,
  'only-tcp': _bool,
  'brutal-opts': YamlSchema.map({'enabled': _bool, 'up': _str, 'down': _str}),
});

const _congestionController = YamlSchema.scalar(quicCongestionControls);

const _bbrProfile = YamlSchema.scalar(bbrProfiles);

const _ech = YamlSchema.map({
  'enable': _bool,
  'config': _str,
  'query-server-name': _str,
});

const _ipStack = YamlSchema.map({
  'congestion-controller': YamlSchema.scalar(
    concordProxyIpStackCongestionController,
  ),
});

const _proxyCommon = {
  'name': _str,
  'type': YamlSchema.concordValues('proxy-types', customProxyTypes),
};

const _server = {'server': _str, 'port': _str};

const _dial = {
  'ip-version': _ipVersion,
  'interface-name': _str,
  'routing-mark': _str,
  'dialer-proxy': _outbound,
};

/// Only the types that hand these to their dialer list them.
const _tcpDial = {'tfo': _bool, 'mptcp': _bool, ..._dial};

const _tls = {
  'alpn': YamlSchema.list(YamlSchema.scalar(['h2', 'http/1.1', 'h3'])),
  'skip-cert-verify': _bool,
  'name-cert-verify': _str,
  'fingerprint': _str,
  'certificate': _str,
  'private-key': _str,
  'ech-opts': _ech,
};

/// vmess and vless switch TLS on with `tls` and name the server `servername`,
/// where the types that always use TLS call it `sni`.
const _optionalTls = {
  'tls': _bool,
  'servername': _str,
  'client-fingerprint': _clientFingerprint,
  ..._tls,
};

const _sniTls = {'sni': _str, ..._tls};

const _tlsLayers = {
  'shadow-tls-opts': YamlSchema.map({
    'host': _str,
    'password': _str,
    'version': YamlSchema.scalar(['1', '2', '3']),
    'fingerprint': _str,
    'skip-cert-verify': _bool,
    'alpn': YamlSchema.list(YamlSchema.scalar(['h2', 'http/1.1', 'h3'])),
    'certificate': _str,
    'private-key': _str,
    'name-cert-verify': _str,
  }),
  'jls-opts': YamlSchema.map({'username': _str, 'password': _str}),
};

const _reality = {
  'reality-opts': YamlSchema.map({
    'public-key': _str,
    'short-id': _str,
    'support-x25519mlkem768': _bool,
  }),
};

const _wsOpts = YamlSchema.map({
  'path': _str,
  'headers': YamlSchema.dict(_str),
  'max-early-data': _str,
  'early-data-header-name': _str,
  'v2ray-http-upgrade': _bool,
  'v2ray-http-upgrade-fast-open': _bool,
});

const _httpOpts = YamlSchema.map({
  'method': YamlSchema.scalar(['GET', 'POST']),
  'path': _strList,
  'headers': _headers,
});

const _h2Opts = YamlSchema.map({'host': _strList, 'path': _str});

const _grpcOpts = YamlSchema.map({
  'grpc-service-name': _str,
  'grpc-user-agent': _str,
  'ping-interval': _str,
  'max-connections': _str,
  'min-streams': _str,
  'max-streams': _str,
});

const _vmessTransport = {
  'network': YamlSchema.scalar(vmessNetworks),
  'ws-opts': _wsOpts,
  'http-opts': _httpOpts,
  'h2-opts': _h2Opts,
  'grpc-opts': _grpcOpts,
  'smux': _smux,
};

const _vlessTransport = {
  'network': YamlSchema.scalar(vlessNetworks),
  'ws-opts': _wsOpts,
  'http-opts': _httpOpts,
  'h2-opts': _h2Opts,
  'grpc-opts': _grpcOpts,
  'xhttp-opts': YamlSchema.map({
    'path': _str,
    'host': _str,
    'mode': YamlSchema.scalar(xhttpModes),
    'headers': YamlSchema.dict(_str),
    'no-grpc-header': _bool,
    'x-padding-bytes': _str,
    'x-padding-obfs-mode': _bool,
    'x-padding-key': _str,
    'x-padding-header': _str,
    'x-padding-placement': YamlSchema.scalar([
      'queryInHeader',
      'header',
      'cookie',
      'query',
    ]),
    'x-padding-method': YamlSchema.scalar(['repeat-x', 'tokenish']),
    'uplink-http-method': _str,
    'session-placement': _xhttpPlacement,
    'session-key': _str,
    'session-table': YamlSchema.scalar([
      'uuid',
      'number',
      'hex',
      'HEX',
      'alphabet',
      'Alphabet',
      'ALPHABET',
      'base36',
      'BASE36',
      'Base62',
    ]),
    'session-length': _str,
    'seq-placement': _xhttpPlacement,
    'seq-key': _str,
    'uplink-data-placement': YamlSchema.scalar(['body', 'header', 'cookie']),
    'uplink-data-key': _str,
    'uplink-chunk-size': _str,
    'sc-max-each-post-bytes': _str,
    'sc-min-posts-interval-ms': _str,
    'reuse-settings': _xhttpReuse,
    'download-settings': YamlSchema.map({
      ..._server,
      'path': _str,
      'host': _str,
      'headers': YamlSchema.dict(_str),
      'reuse-settings': _xhttpReuse,
      ..._optionalTls,
      ..._tlsLayers,
      ..._reality,
    }),
  }),
  'smux': _smux,
};

const _xhttpPlacement = YamlSchema.scalar([
  'path',
  'query',
  'header',
  'cookie',
]);

const _xhttpReuse = YamlSchema.map({
  'max-concurrency': _str,
  'max-connections': _str,
  'c-max-reuse-times': _str,
  'h-max-request-times': _str,
  'h-max-reusable-secs': _str,
  'h-keep-alive-period': _str,
});

const _trojanTransport = {
  'network': YamlSchema.scalar(trojanNetworks),
  'ws-opts': _wsOpts,
  'grpc-opts': _grpcOpts,
  'smux': _smux,
};

const _pluginTls = {
  'skip-cert-verify': _bool,
  'name-cert-verify': _str,
  'certificate': _str,
  'private-key': _str,
};

/// The ss plugins and snell obfs modes shadow-tls, restls and jls read these.
const _tlsLayerOpts = {
  'username': _str,
  'password': _str,
  'version': YamlSchema.scalar(['1', '2', '3']),
  'fingerprint': _str,
};

const _proxyVariants = <String, Map<String, YamlSchema>>{
  'ss': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'cipher': YamlSchema.scalar(ssCiphers),
    'password': _str,
    'udp-over-tcp': _bool,
    'udp-over-tcp-version': YamlSchema.scalar(['1', '2']),
    'client-fingerprint': _clientFingerprint,
    'plugin': YamlSchema.scalar(ssPlugins),
    'plugin-opts': YamlSchema.map({
      'mode': YamlSchema.scalar(['http', 'tls', 'websocket']),
      'host': _str,
      'path': _str,
      'tls': _bool,
      'headers': YamlSchema.dict(_str),
      'mux': _bool,
      'v2ray-http-upgrade': _bool,
      'v2ray-http-upgrade-fast-open': _bool,
      'alpn': _strList,
      'ech-opts': _ech,
      ..._pluginTls,
      ..._tlsLayerOpts,
    }),
    'smux': _smux,
  },
  'ssr': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'cipher': YamlSchema.scalar(ssrCiphers),
    'password': _str,
    'obfs': YamlSchema.scalar(ssrObfs),
    'obfs-param': _str,
    'protocol': YamlSchema.scalar(ssrProtocols),
    'protocol-param': _str,
  },
  'vmess': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'uuid': _str,
    'alterId': _str,
    'cipher': YamlSchema.scalar(vmessCiphers),
    'packet-encoding': YamlSchema.scalar(packetEncodings),
    'xudp': _bool,
    'packet-addr': _bool,
    'global-padding': _bool,
    'authenticated-length': _bool,
    ..._optionalTls,
    ..._tlsLayers,
    ..._reality,
    ..._vmessTransport,
  },
  'vless': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'uuid': _str,
    'flow': YamlSchema.scalar(vlessFlows),
    'encryption': _str,
    'packet-encoding': YamlSchema.scalar(packetEncodings),
    'xudp': _bool,
    'packet-addr': _bool,
    ..._optionalTls,
    ..._tlsLayers,
    ..._reality,
    ..._vlessTransport,
  },
  'trojan': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'password': _str,
    'ss-opts': YamlSchema.map({
      'enabled': _bool,
      'method': YamlSchema.scalar(trojanSsMethods),
      'password': _str,
    }),
    'client-fingerprint': _clientFingerprint,
    ..._sniTls,
    ..._tlsLayers,
    ..._reality,
    ..._trojanTransport,
  },
  'anytls': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'password': _str,
    'idle-session-check-interval': _str,
    'idle-session-timeout': _str,
    'min-idle-session': _str,
    'client-metadata': _str,
    'disable-reuse': _bool,
    'client-fingerprint': _clientFingerprint,
    ..._sniTls,
    ..._tlsLayers,
  },
  'naive': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'headers': YamlSchema.dict(_str),
    'quic': _bool,
    'quic-congestion-control': YamlSchema.scalar(naiveCongestionControls),
    'insecure-concurrency': _str,
    'udp-over-tcp': _bool,
    'udp-over-tcp-version': YamlSchema.scalar(['1', '2']),
    'stream-receive-window': _str,
    'quic-session-receive-window': _str,
    'sni': _str,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'fingerprint': _str,
    'ech-opts': _ech,
  },
  'hysteria2': {
    ..._server,
    ..._dial,
    'ports': _str,
    'password': _str,
    'up': _str,
    'down': _str,
    'obfs': YamlSchema.scalar(hysteria2Obfs),
    'obfs-password': _str,
    'obfs-min-packet-size': _str,
    'obfs-max-packet-size': _str,
    'hop-interval': _str,
    'bbr-profile': _bbrProfile,
    'cwnd': _str,
    'udp-mtu': _str,
    'handshake-timeout': _str,
    'initial-stream-receive-window': _str,
    'max-stream-receive-window': _str,
    'initial-connection-receive-window': _str,
    'max-connection-receive-window': _str,
    'realm-opts': YamlSchema.map({
      'enable': _bool,
      'server-url': _str,
      'token': _str,
      'realm-id': _str,
      'stun-servers': _strList,
      'sni': _str,
      'alpn': _strList,
      'fingerprint': _str,
      ..._pluginTls,
    }),
    ..._sniTls,
  },
  'hysteria': {
    ..._server,
    ..._dial,
    'ports': _str,
    'auth-str': _str,
    'auth': _str,
    'protocol': YamlSchema.scalar(hysteriaProtocols),
    'obfs-protocol': YamlSchema.scalar(hysteriaProtocols),
    'obfs': _str,
    'up': _str,
    'down': _str,
    'up-speed': _str,
    'down-speed': _str,
    'recv-window-conn': _str,
    'recv-window': _str,
    'disable-mtu-discovery': _bool,
    'fast-open': _bool,
    'hop-interval': _str,
    ..._sniTls,
  },
  'tuic': {
    ..._server,
    ..._dial,
    'uuid': _str,
    'password': _str,
    'token': _str,
    'ip': _str,
    'heartbeat-interval': _str,
    'disable-sni': _bool,
    'reduce-rtt': _bool,
    'request-timeout': _str,
    'udp-relay-mode': YamlSchema.scalar(udpRelayModes),
    'congestion-controller': _congestionController,
    'bbr-profile': _bbrProfile,
    'max-udp-relay-packet-size': _str,
    'fast-open': _bool,
    'max-open-streams': _str,
    'cwnd': _str,
    'recv-window-conn': _str,
    'recv-window': _str,
    'disable-mtu-discovery': _bool,
    'max-datagram-frame-size': _str,
    'udp-over-stream': _bool,
    'udp-over-stream-version': YamlSchema.scalar(['1', '2']),
    ..._sniTls,
  },
  'wireguard': {
    ..._server,
    'udp': _bool,
    ..._dial,
    'ip': _str,
    'ipv6': _str,
    'private-key': _str,
    'public-key': _str,
    'pre-shared-key': _str,
    'reserved': _strList,
    'mtu': _str,
    'refresh-server-ip-interval': _str,
    'ip-stack': _ipStack,
    'allowed-ips': _strList,
    'persistent-keepalive': _str,
    'remote-dns-resolve': _bool,
    'dns': _strList,
    'peers': YamlSchema.list(
      YamlSchema.map({
        'server': _str,
        'port': _str,
        'public-key': _str,
        'pre-shared-key': _str,
        'reserved': _strList,
        'allowed-ips': _strList,
      }),
    ),
    'amnezia-wg-option': YamlSchema.map({
      'jc': _str,
      'jmin': _str,
      'jmax': _str,
      's1': _str,
      's2': _str,
      'h1': _str,
      'h2': _str,
      'h3': _str,
      'h4': _str,
      'version': _str,
      's3': _str,
      's4': _str,
      'i1': _str,
      'i2': _str,
      'i3': _str,
      'i4': _str,
      'i5': _str,
      'header-protection-key': _str,
      'content-padding-addition': _str,
      'rekey-after-time': _str,
      'rekey-timeout': _str,
      'reject-after-time': _str,
      'keepalive-timeout': _str,
      'max-handshake-attempts': _str,
      'random-trailers': _bool,
      'disable-cookies': _bool,
    }),
  },
  'socks5': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'tls': _bool,
    'fingerprint': _str,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'certificate': _str,
    'private-key': _str,
  },
  'http': {
    ..._server,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'tls': _bool,
    'sni': _str,
    'fingerprint': _str,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'certificate': _str,
    'private-key': _str,
    'headers': YamlSchema.dict(_str),
  },
  'snell': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'psk': _str,
    'version': YamlSchema.scalar(['1', '2', '3', '4', '5', '6']),
    'mode': _snellV6Mode,
    'userkey': _str,
    'reuse': _bool,
    'client-fingerprint': _clientFingerprint,
    'obfs-opts': YamlSchema.map({
      'mode': YamlSchema.scalar(snellObfsModes),
      'host': _str,
      'alpn': _strList,
      ..._pluginTls,
      ..._tlsLayerOpts,
    }),
  },
  'ssh': {
    ..._server,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'private-key': _str,
    'private-key-passphrase': _str,
    'host-key': _strList,
    'host-key-algorithms': _strList,
  },
  'mieru': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'port-range': _str,
    'transport': YamlSchema.scalar(mieruTransports),
    'username': _str,
    'password': _str,
    'multiplexing': YamlSchema.scalar(mieruMultiplexing),
    'handshake-mode': YamlSchema.scalar(mieruHandshakeModes),
    'traffic-pattern': _str,
  },
  'easytier': {
    'udp': _bool,
    ..._dial,
    'network-name': _str,
    'network-secret': _str,
    'hostname': _str,
    'ipv4': _str,
    'dhcp': _bool,
    'peers': _strList,
    'listeners': _strList,
    'no-listener': _bool,
    'mapped-listeners': _strList,
    'exit-nodes': _strList,
    'proxy-networks': _strList,
    'instance-name': _str,
    'state-dir': _str,
    'accept-dns': _bool,
    'enable-exit-node': _bool,
    'enable-encryption': _bool,
    'encryption-algorithm': _str,
    'private-mode': _bool,
    'latency-first': _bool,
    'disable-p2p': _bool,
    'enable-kcp-proxy': _bool,
    'disable-kcp-input': _bool,
    'enable-quic-proxy': _bool,
    'disable-quic-input': _bool,
    'mtu': _str,
    'tld-dns-zone': _str,
    'secure-mode': _bool,
    'local-private-key': _str,
    'local-public-key': _str,
  },
  'shadowquic': {
    ..._server,
    ..._dial,
    'username': _str,
    'password': _str,
    'sni': _str,
    'alpn': _strList,
    'quic-versions': YamlSchema.list(YamlSchema.scalar(['v1', 'v2'])),
    'udp-over-stream': _bool,
    'zero-rtt': _bool,
    'disable-mtu-discovery': _bool,
    'congestion-controller': _congestionController,
    'bbr-profile': _bbrProfile,
    'cwnd': _str,
    'up': _str,
    'down': _str,
    'keep-alive-interval': _str,
    'recv-window-conn': _str,
    'recv-window': _str,
    'max-datagram-frame-size': _str,
    'max-open-streams': _str,
  },
  'gost-relay': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'forward': _bool,
    'mux': _bool,
    'tls': _bool,
    'sni': _str,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'fingerprint': _str,
    'certificate': _str,
    'private-key': _str,
    'client-fingerprint': _clientFingerprint,
  },
  'masque': {
    ..._server,
    'udp': _bool,
    ..._dial,
    'protocol': _masqueProtocol,
    'private-key': _str,
    'public-key': _str,
    'ip': _str,
    'ipv6': _str,
    'uri': _str,
    'sni': _str,
    'skip-cert-verify': _bool,
    'network': YamlSchema.scalar(masqueNetworks),
    'congestion-controller': _congestionController,
    'bbr-profile': _bbrProfile,
    'cwnd': _str,
    'mtu': _str,
    'handshake-timeout': _str,
    'ip-stack': _ipStack,
    'remote-dns-resolve': _bool,
    'dns': _strList,
  },
  'trusttunnel': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'username': _str,
    'password': _str,
    'sni': _str,
    'alpn': _strList,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'fingerprint': _str,
    'certificate': _str,
    'private-key': _str,
    'client-fingerprint': _clientFingerprint,
    'ech-opts': _ech,
    'quic': _bool,
    'congestion-controller': _congestionController,
    'bbr-profile': _bbrProfile,
    'cwnd': _str,
    'health-check': _bool,
    'max-connections': _str,
    'min-streams': _str,
    'max-streams': _str,
  },
  'openvpn': {
    ..._server,
    'udp': _bool,
    ..._tcpDial,
    'proto': YamlSchema.scalar(openVpnProtos),
    'dev': YamlSchema.scalar(['tun']),
    'ca': _str,
    'cert': _str,
    'key': _str,
    'tls-auth': _str,
    'tls-crypt': _str,
    'tls-crypt-v2': _str,
    'key-direction': YamlSchema.scalar(openVpnKeyDirections),
    'username': _str,
    'password': _str,
    'cipher': YamlSchema.scalar(openVpnCiphers),
    'data-ciphers': YamlSchema.list(YamlSchema.scalar(openVpnCiphers)),
    'data-ciphers-fallback': YamlSchema.scalar(openVpnCiphers),
    'auth': YamlSchema.scalar(openVpnAuths),
    'comp-lzo': YamlSchema.scalar(openVpnCompLzo),
    'peer-info': YamlSchema.dict(_str),
    'ping': _str,
    'ping-restart': _str,
    'tran-window': _str,
    'handshake-timeout': _str,
    'mtu': _str,
    'ip-stack': _ipStack,
    'remote-dns-resolve': _bool,
    'dns': _strList,
  },
  'direct': {
    'tfo': _bool,
    'mptcp': _bool,
    'ip-version': _ipVersion,
    'interface-name': _str,
    'routing-mark': _str,
  },
  'dns': {},
  'reject': {},
  'rematch': {
    'target-rematch-name': _str,
    'target-sub-rule': YamlSchema.of(YamlScalar.subRule),
  },
};

const _masqueProtocol = YamlSchema.scalar([connectIpProtocol]);

const _connectIp = {
  ..._server,
  'udp': _bool,
  ..._dial,
  'protocol': _masqueProtocol,
  'username': _str,
  'password': _str,
  'path': _str,
  'headers': YamlSchema.dict(_str),
  'network': YamlSchema.scalar(connectIpNetworks),
  'sni': _str,
  'fingerprint': _str,
  ..._pluginTls,
  'mtu': _str,
  'ip-stack': _ipStack,
  'remote-dns-resolve': _bool,
  'dns': _strList,
};

const _proxy = YamlSchema.map(
  _proxyCommon,
  variants: _proxyVariants,
  protocols: {
    'masque': {connectIpProtocol: _connectIp},
  },
  concordSection: 'proxy-types',
);

const _healthCheck = YamlSchema.map({
  'enable': _bool,
  'url': YamlSchema.scalar(['https://www.gstatic.com/generate_204']),
  'interval': _str,
  'timeout': _str,
  'lazy': _bool,
  'expected-status': _str,
});

const _proxyGroupFields = {
  'name': _str,
  'type': YamlSchema.concordValues('group-types', [
    'select',
    'url-test',
    'fallback',
    'load-balance',
    'smart',
  ]),
  'proxies': YamlSchema.list(_policy),
  'use': YamlSchema.list(YamlSchema.of(YamlScalar.proxyProvider)),
  'use-position': YamlSchema.dict(_str),
  'url': YamlSchema.scalar(['https://www.gstatic.com/generate_204']),
  'interval': _str,
  'lazy': _bool,
  'timeout': _str,
  'max-failed-times': _str,
  'empty-fallback': _policy,
  'expected-status': _str,
  'filter': _str,
  'exclude-filter': _str,
  'exclude-type': _str,
  'disable-udp': _bool,
  'hidden': _bool,
  'icon': _str,
};

const _proxyGroupVariants = {
  'select': {'default-selected': _policy},
  'url-test': {'tolerance': _str},
  'smart': {'tolerance': _str, 'policy-priority': _str},
  'load-balance': {
    'strategy': YamlSchema.scalar([
      'consistent-hashing',
      'round-robin',
      'sticky-sessions',
    ]),
    'hash-key': YamlSchema.scalar(['in-user']),
  },
};

const _proxyGroup = YamlSchema.map(
  {
    ..._proxyGroupFields,
    'include-all': _bool,
    'include-all-proxies': _bool,
    'include-all-providers': _bool,
  },
  variants: _proxyGroupVariants,
  concordSection: 'group-types',
);

const _customProxyGroup = YamlSchema.map(
  _proxyGroupFields,
  variants: _proxyGroupVariants,
  concordSection: 'group-types',
);

const _providerType = YamlSchema.scalar(['http', 'file', 'inline']);

const _proxyProvider = YamlSchema.map({
  'type': _providerType,
  'url': _str,
  'path': _str,
  'interval': _str,
  'proxy': _outbound,
  'dialer-proxy': _outbound,
  'size-limit': _str,
  'header': _headers,
  'age-secret-key': _str,
  'health-check': _healthCheck,
  'override': YamlSchema.map({
    'tfo': _bool,
    'mptcp': _bool,
    'udp': _bool,
    'udp-over-tcp': _bool,
    'up': _str,
    'down': _str,
    'skip-cert-verify': _bool,
    'name-cert-verify': _str,
    'dialer-proxy': _outbound,
    'interface-name': _str,
    'routing-mark': _str,
    'ip-version': _ipVersion,
    'additional-prefix': _str,
    'additional-suffix': _str,
    'proxy-name': YamlSchema.list(
      YamlSchema.map({'pattern': _str, 'target': _str}),
    ),
    'override-expr': _strList,
  }),
  'filter': _str,
  'exclude-filter': _str,
  'exclude-type': _str,
  'payload': YamlSchema.list(_proxy),
});

const _ruleProvider = YamlSchema.map({
  'type': _providerType,
  'behavior': YamlSchema.scalar(['domain', 'ipcidr', 'classical']),
  'format': YamlSchema.scalar(['yaml', 'text', 'mrs']),
  'url': _str,
  'path': _str,
  'interval': _str,
  'proxy': _outbound,
  'size-limit': _str,
  'header': _headers,
  'path-in-bundle': _str,
  'payload': YamlSchema.list(YamlSchema.of(YamlScalar.rulePayload)),
});

const _rules = YamlSchema.list(YamlSchema.of(YamlScalar.rule));

const _dns = YamlSchema.map({
  'enable': _bool,
  'listen': YamlSchema.scalar(['0.0.0.0:1053']),
  'listen-routing-mark': _str,
  'ipv6': _bool,
  'ipv6-timeout': _str,
  'prefer-h3': _bool,
  'cache-algorithm': YamlSchema.scalar(concordDnsCacheAlgorithm),
  'cache-max-size': _str,
  'use-hosts': _bool,
  'use-system-hosts': _bool,
  'respect-rules': _bool,
  'enhanced-mode': YamlSchema.scalar(concordDnsEnhancedMode),
  'fake-ip-range': YamlSchema.scalar(['198.18.0.1/16']),
  'fake-ip-range6': _str,
  'fake-ip-filter': _strList,
  'fake-ip-filter-mode': YamlSchema.scalar(concordDnsFakeIpFilterMode),
  'fake-ip-ttl': _str,
  'fake-ip-disable-mapping': _bool,
  'default-nameserver': _nameserver,
  'nameserver': _nameserver,
  'fallback': _nameserver,
  'fallback-lazy-query': _bool,
  'proxy-server-nameserver': _nameserver,
  'direct-nameserver': _nameserver,
  'direct-nameserver-follow-policy': _bool,
  'nameserver-policy': YamlSchema.dict(_nameserver),
  'proxy-server-nameserver-policy': YamlSchema.dict(_nameserver),
  'fallback-filter': YamlSchema.map({
    'geoip': _bool,
    'geoip-code': YamlSchema.scalar(['CN']),
    'geosite': _strList,
    'ipcidr': _strList,
    'domain': _strList,
  }, concordSection: 'dns.fallback-filter'),
}, concordSection: 'dns');

const _ntp = YamlSchema.map({
  'enable': _bool,
  'write-to-system': _bool,
  'server': YamlSchema.scalar(['time.apple.com', 'ntp.aliyun.com']),
  'port': _str,
  'interval': _str,
  'dialer-proxy': _outbound,
}, concordSection: 'ntp');

const _mesh = YamlSchema.map({
  'tailscale': YamlSchema.map({
    'enable': _bool,
    'hostname': _str,
    'auth-key': _str,
    'control-url': _str,
    'state-dir': _str,
    'ephemeral': _bool,
    'accept-routes': _bool,
    'exit-node': _str,
    'exit-node-allow-lan-access': _bool,
    'dialer-proxy': _outbound,
    'interface-name': _str,
    'routing-mark': _str,
    'inbound': YamlSchema.map({'tcp': _strList, 'udp': _strList}),
  }, concordSection: 'mesh.tailscale'),
}, concordSection: 'mesh');

const _mitm = YamlSchema.map({
  'enable': _bool,
  'hostname': _strList,
  'hostname-disabled': _strList,
  'skip-server-cert-verify': _bool,
  'skip-server-cert-verify-hostname': _strList,
  'client-source-address': _strList,
  'auto-quic-block': _bool,
  'h2': _bool,
  'url-rewrite': _strList,
  'header-rewrite': _strList,
  'body-rewrite': _strList,
  'map-local': _strList,
  'request-body-mock': _strList,
  'script': _strList,
  'modules': YamlSchema.list(
    YamlSchema.map({
      'name': _str,
      'path': _str,
      'text': _str,
      'arguments': YamlSchema.dict(_str),
      'attachments': YamlSchema.dict(_str),
      'enabled': _bool,
    }),
  ),
  'module-policy': YamlSchema.dict(_policy),
  'limits': YamlSchema.map({
    'max-body-size': _str,
    'body-buffer': _str,
    'certificate-cache': _str,
    'max-sessions': _str,
    'script-concurrency': _str,
    'script-memory': _str,
    'capture-entries': _str,
    'capture-bytes': _str,
  }),
});

const _tun = YamlSchema.map({
  'enable': _bool,
  'stack': _str,
  'device': _str,
  'dns-hijack': YamlSchema.list(YamlSchema.scalar(['any:53', 'tcp://any:53'])),
  'auto-route': _bool,
  'auto-redirect': _bool,
  'auto-detect-interface': _bool,
  'strict-route': _bool,
  'mtu': _str,
  'gso': _bool,
  'gso-max-size': _str,
  'udp-timeout': _str,
  'endpoint-independent-nat': _bool,
  'disable-icmp-forwarding': _bool,
  'iproute2-table-index': _str,
  'iproute2-rule-index': _str,
  'route-address': _strList,
  'route-exclude-address': _strList,
  'route-address-set': YamlSchema.list(YamlSchema.of(YamlScalar.ruleProvider)),
  'route-exclude-address-set': YamlSchema.list(
    YamlSchema.of(YamlScalar.ruleProvider),
  ),
  'include-interface': _strList,
  'exclude-interface': _strList,
  'include-uid': _strList,
  'include-uid-range': _strList,
  'exclude-uid': _strList,
  'exclude-uid-range': _strList,
  'include-android-user': _strList,
  'include-package': _strList,
  'exclude-package': _strList,
  'inet6-address': _strList,
  'inet4-route-address': _strList,
  'inet6-route-address': _strList,
  'inet4-route-exclude-address': _strList,
  'inet6-route-exclude-address': _strList,
  'loopback-address': _strList,
  'auto-redirect-input-mark': _str,
  'auto-redirect-output-mark': _str,
  'auto-redirect-iproute2-fallback-rule-index': _str,
  'exclude-src-port': _strList,
  'exclude-src-port-range': _strList,
  'exclude-dst-port': _strList,
  'exclude-dst-port-range': _strList,
  'include-mac-address': _strList,
  'exclude-mac-address': _strList,
  'icmp-timeout': _str,
  'congestion-controller': YamlSchema.scalar(concordTunCongestionController),
  'file-descriptor': _str,
  'recvmsgx': _bool,
  'sendmsgx': _bool,
}, concordSection: 'tun');

const _sniffPorts = YamlSchema.map({
  'ports': _strList,
  'override-destination': _bool,
});

const _sniffer = YamlSchema.map({
  'enable': _bool,
  'force-dns-mapping': _bool,
  'parse-pure-ip': _bool,
  'override-destination': _bool,
  'sniff': YamlSchema.map({
    'HTTP': _sniffPorts,
    'TLS': _sniffPorts,
    'QUIC': _sniffPorts,
  }),
  'force-domain': _strList,
  'skip-domain': _strList,
  'skip-src-address': _strList,
  'skip-dst-address': _strList,
}, concordSection: 'sniffer');

const _serverTls = {
  'certificate': _str,
  'private-key': _str,
  'client-auth-type': YamlSchema.scalar([
    'request',
    'require-any',
    'verify-if-given',
    'require-and-verify',
  ]),
  'client-auth-cert': _str,
  'ech-key': _str,
};

const _listenerUsers = YamlSchema.list(
  YamlSchema.map({'username': _str, 'password': _str}),
);

const _listenerUserDict = YamlSchema.dict(_str);

const _snellV6Mode = YamlSchema.scalar(snellModes);

const _fallbackLimit = YamlSchema.map({
  'after-bytes': _str,
  'bytes-per-sec': _str,
  'burst-bytes-per-sec': _str,
});

const _realityConfig = YamlSchema.map({
  'dest': _str,
  'private-key': _str,
  'short-id': _strList,
  'server-names': _strList,
  'max-time-difference': _str,
  'proxy': _outbound,
  'limit-fallback-upload': _fallbackLimit,
  'limit-fallback-download': _fallbackLimit,
});

const _muxOption = YamlSchema.map({
  'padding': _bool,
  'brutal': YamlSchema.map({'enabled': _bool, 'up': _str, 'down': _str}),
});

const _shadowTlsHandshake = YamlSchema.map({'dest': _str, 'proxy': _outbound});

const _listenerTlsLayers = {
  'shadow-tls': YamlSchema.map({
    'enable': _bool,
    'version': YamlSchema.scalar(['1', '2', '3']),
    'password': _str,
    'users': YamlSchema.list(YamlSchema.map({'name': _str, 'password': _str})),
    'handshake': _shadowTlsHandshake,
    'handshake-for-server-name': YamlSchema.dict(_shadowTlsHandshake),
    'strict-mode': _bool,
    'wildcard-sni': YamlSchema.scalar(['authed', 'all', 'off']),
  }),
  'jls-config': YamlSchema.map({
    'enable': _bool,
    'users': _listenerUsers,
    'sni': _str,
    'dest': _str,
    'alpn': _strList,
    'proxy': _outbound,
    'rate-limit': _str,
  }),
};

const _v2rayListener = {
  'ws-path': _str,
  'grpc-service-name': _str,
  ..._serverTls,
  ..._listenerTlsLayers,
  'reality-config': _realityConfig,
  'mux-option': _muxOption,
};

const _http2Or3Listener = {
  'users': _listenerUsers,
  ..._serverTls,
  'network': YamlSchema.list(YamlSchema.scalar(['tcp', 'udp'])),
  'congestion-controller': _congestionController,
  'bbr-profile': _bbrProfile,
  'cwnd': _str,
};

const _listener = YamlSchema.map(
  {
    'name': _str,
    'type': YamlSchema.scalar([
      'mixed',
      'socks',
      'http',
      'redir',
      'tproxy',
      'tunnel',
      'shadowsocks',
      'vmess',
      'vless',
      'trojan',
      'tuic',
      'hysteria2',
      'anytls',
      'mieru',
      'snell',
      'hysteria2-realm',
      'shadowquic',
      'naive',
      'trusttunnel',
      'masque',
    ]),
    'port': _str,
    'listen': _str,
    'routing-mark': _str,
    'rule': YamlSchema.of(YamlScalar.subRule),
    'proxy': _outbound,
  },
  variants: {
    'mixed': {
      'users': _listenerUsers,
      'udp': _bool,
      ..._serverTls,
      'reality-config': _realityConfig,
    },
    'socks': {
      'users': _listenerUsers,
      'udp': _bool,
      ..._serverTls,
      'reality-config': _realityConfig,
    },
    'http': {
      'users': _listenerUsers,
      ..._serverTls,
      'reality-config': _realityConfig,
    },
    'redir': {},
    'tproxy': {'udp': _bool},
    'tunnel': {
      'network': YamlSchema.list(YamlSchema.scalar(['tcp', 'udp'])),
      'target': _str,
    },
    'shadowsocks': {
      'password': _str,
      'cipher': YamlSchema.scalar(ssListenerCiphers),
      'users': _listenerUserDict,
      'udp': _bool,
      'mux-option': _muxOption,
      ..._listenerTlsLayers,
      'simple-obfs': YamlSchema.map({
        'enable': _bool,
        'mode': YamlSchema.scalar(['http', 'tls']),
      }),
    },
    'snell': {
      'psk': _str,
      'version': YamlSchema.scalar(['1', '2', '3', '4', '5', '6']),
      'mode': _snellV6Mode,
      'udp': _bool,
      'obfs-opts': YamlSchema.map({
        'mode': YamlSchema.scalar(['http', 'tls']),
        'host': _str,
      }),
      ..._listenerTlsLayers,
    },
    'vmess': {
      'users': YamlSchema.list(
        YamlSchema.map({'username': _str, 'uuid': _str, 'alterId': _str}),
      ),
      ..._v2rayListener,
    },
    'vless': {
      'users': YamlSchema.list(
        YamlSchema.map({
          'username': _str,
          'uuid': _str,
          'flow': YamlSchema.scalar(vlessFlows),
        }),
      ),
      'decryption': _str,
      'allow-insecure': _bool,
      ..._v2rayListener,
      'xhttp-config': YamlSchema.map({
        'path': _str,
        'host': _str,
        'mode': YamlSchema.scalar([
          'auto',
          'packet-up',
          'stream-up',
          'stream-one',
        ]),
        'no-sse-header': _bool,
        'x-padding-bytes': _str,
        'x-padding-obfs-mode': _bool,
        'x-padding-key': _str,
        'x-padding-header': _str,
        'x-padding-placement': _str,
        'x-padding-method': YamlSchema.scalar(['repeat-x', 'tokenish']),
        'uplink-http-method': _str,
        'session-placement': _xhttpPlacement,
        'session-key': _str,
        'seq-placement': _xhttpPlacement,
        'seq-key': _str,
        'uplink-data-placement': YamlSchema.scalar([
          'body',
          'header',
          'cookie',
        ]),
        'uplink-data-key': _str,
        'uplink-chunk-size': _str,
        'sc-stream-up-server-secs': _str,
        'sc-max-buffered-posts': _str,
        'sc-max-each-post-bytes': _str,
      }),
    },
    'trojan': {
      'users': _listenerUsers,
      'allow-insecure': _bool,
      ..._v2rayListener,
      'ss-option': YamlSchema.map({
        'enabled': _bool,
        'method': YamlSchema.scalar(trojanSsMethods),
        'password': _str,
      }),
    },
    'hysteria2': {
      'users': _listenerUserDict,
      'obfs': YamlSchema.scalar(hysteria2Obfs),
      'obfs-password': _str,
      'obfs-min-packet-size': _str,
      'obfs-max-packet-size': _str,
      ..._serverTls,
      'alpn': _strList,
      'up': _str,
      'down': _str,
      'ignore-client-bandwidth': _bool,
      'masquerade': _str,
      'max-idle-time': _str,
      'cwnd': _str,
      'bbr-profile': _bbrProfile,
      'udp-mtu': _str,
      'mux-option': _muxOption,
      'initial-stream-receive-window': _str,
      'max-stream-receive-window': _str,
      'initial-connection-receive-window': _str,
      'max-connection-receive-window': _str,
      'realm-opts': YamlSchema.map({
        'enable': _bool,
        'server-url': _str,
        'token': _str,
        'realm-id': _str,
        'stun-servers': _strList,
        'sni': _str,
        'alpn': _strList,
        'fingerprint': _str,
        'proxy': _outbound,
        ..._pluginTls,
      }),
    },
    'hysteria2-realm': {
      'token': _str,
      'max-realms': _str,
      'max-realms-per-ip': _str,
      'trusted-proxy-header': _str,
      'realm-name-pattern': _str,
      ..._serverTls,
      'alpn': _strList,
    },
    'tuic': {
      'token': _strList,
      'users': _listenerUserDict,
      ..._serverTls,
      'alpn': _strList,
      'congestion-controller': _congestionController,
      'bbr-profile': _bbrProfile,
      'cwnd': _str,
      'max-idle-time': _str,
      'authentication-timeout': _str,
      'max-udp-relay-packet-size': _str,
      'mux-option': _muxOption,
    },
    'shadowquic': {
      'users': _listenerUsers,
      'jls-upstream': YamlSchema.map({
        'addr': _str,
        'sni': _str,
        'proxy': _outbound,
        'rate-limit': _str,
      }),
      'alpn': _strList,
      'quic-versions': YamlSchema.list(YamlSchema.scalar(['v1', 'v2'])),
      'zero-rtt': _bool,
      'congestion-controller': _congestionController,
      'bbr-profile': _bbrProfile,
      'cwnd': _str,
      'up': _str,
      'down': _str,
      'ignore-client-bandwidth': _bool,
      'max-idle-time': _str,
      'max-datagram-frame-size': _str,
      'recv-window-conn': _str,
      'recv-window': _str,
      'disable-mtu-discovery': _bool,
      'mux-option': _muxOption,
    },
    'anytls': {
      'users': _listenerUserDict,
      ..._serverTls,
      ..._listenerTlsLayers,
      'allow-insecure': _bool,
      'padding-scheme': _str,
    },
    'mieru': {
      'transport': YamlSchema.scalar(['TCP', 'UDP']),
      'users': _listenerUserDict,
      'traffic-pattern': _str,
      'user-hint-is-mandatory': _bool,
      'tcp-idle-timeout': _str,
    },
    'naive': _http2Or3Listener,
    'trusttunnel': _http2Or3Listener,
    'masque': {
      'users': _listenerUsers,
      ..._serverTls,
      'network': YamlSchema.list(YamlSchema.scalar(connectIpNetworks)),
      'path': _str,
      'address': _strList,
      'advertise-routes': _strList,
      'mtu': _str,
    },
  },
);

const clashConfigSchema = YamlSchema.map({
  'mixed-port': _str,
  'port': _str,
  'socks-port': _str,
  'redir-port': _str,
  'tproxy-port': _str,
  'ss-config': _str,
  'vmess-config': _str,
  'inbound-tfo': _bool,
  'inbound-mptcp': _bool,
  'allow-lan': _bool,
  'bind-address': YamlSchema.scalar(['*']),
  'lan-allowed-ips': _strList,
  'lan-disallowed-ips': _strList,
  'authentication': _strList,
  'skip-auth-prefixes': _strList,
  'mode': YamlSchema.scalar(concordMode),
  'log-level': YamlSchema.scalar(concordLogLevel),
  'ipv6': _bool,
  'unified-delay': _bool,
  'tcp-concurrent': _bool,
  'find-process-mode': YamlSchema.scalar(concordFindProcessMode),
  'global-ua': _str,
  'keep-alive-interval': _str,
  'keep-alive-idle': _str,
  'disable-keep-alive': _bool,
  'interface-name': _str,
  'routing-mark': _str,
  'etag-support': _bool,
  'memory-watchdog': _bool,
  'memory-limit': _str,
  'memory-safety-margin': _str,
  'memory-report-only': _bool,
  'external-controller': YamlSchema.scalar(['127.0.0.1:9090']),
  'external-controller-routing-mark': _str,
  'external-controller-cors': YamlSchema.map({
    'allow-origins': _strList,
    'allow-private-network': _bool,
  }),
  'secret': _str,
  'external-ui': _str,
  'external-ui-name': _str,
  'external-ui-url': _str,
  'external-doh-server': _str,
  'profile': YamlSchema.map({
    'store-selected': _bool,
    'store-fake-ip': _bool,
  }, concordSection: 'profile'),
  'geodata-mode': _bool,
  'geodata-loader': YamlSchema.scalar(['memconservative', 'standard']),
  'geosite-matcher': YamlSchema.scalar(['succinct', 'mph']),
  'geo-auto-update': _bool,
  'geo-update-interval': _str,
  'geox-url': YamlSchema.map({
    'geoip': _str,
    'geosite': _str,
    'mmdb': _str,
    'asn': _str,
  }, concordSection: 'geox-url'),
  'hosts': YamlSchema.dict(_str),
  'tls': YamlSchema.map({'custom-certifactes': _strList}),
  'experimental': YamlSchema.map({'dialer-ip4p-convert': _bool}),
  'dns': _dns,
  'tun': _tun,
  'sniffer': _sniffer,
  'ntp': _ntp,
  'mesh': _mesh,
  'mitm': _mitm,
  'listeners': YamlSchema.list(_listener),
  'tunnels': YamlSchema.list(
    YamlSchema.map({
      'network': YamlSchema.list(YamlSchema.scalar(['tcp', 'udp'])),
      'address': _str,
      'target': _str,
      'proxy': _outbound,
    }),
  ),
  'tuic-server': YamlSchema.map({
    'enable': _bool,
    'listen': _str,
    'token': _strList,
    'users': YamlSchema.dict(_str),
    'certificate': _str,
    'private-key': _str,
    'alpn': _strList,
    'congestion-controller': _congestionController,
    'cwnd': _str,
    'max-idle-time': _str,
    'authentication-timeout': _str,
    'max-udp-relay-packet-size': _str,
  }),
  'iptables': YamlSchema.map({
    'enable': _bool,
    'inbound-interface': _str,
    'bypass': _strList,
    'dns-redirect': _bool,
  }),
  'proxies': YamlSchema.list(_proxy),
  'proxy-groups': YamlSchema.list(_proxyGroup),
  'proxy-providers': YamlSchema.dict(_proxyProvider),
  'rule-providers': YamlSchema.dict(_ruleProvider),
  'rules': _rules,
  'sub-rules': YamlSchema.dict(_rules),
}, concordSection: 'keys');

const _providerFile = YamlSchema.map({
  'proxies': YamlSchema.list(_proxy),
  'payload': YamlSchema.list(YamlSchema.of(YamlScalar.rulePayload)),
});

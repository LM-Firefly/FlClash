import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

import 'string.dart';

/// A server that names this goes where the rules send it.
const dnsByRules = 'RULES';
const dnsDirect = 'DIRECT';

const _protocols = {'udp', 'tcp', 'tls', 'https', 'http', 'quic'};

const _openingsWithoutExit = {'system', 'dhcp', 'rcode', 'et', 'easytier'};

/// A DNS server with what follows its address taken apart as the Core reads it.
/// Left as it was read, it is written with the very text it came from.
@immutable
class DnsServer {
  const DnsServer._(
    this.source,
    this.address, [
    this.exit,
    this.params = const [],
  ]);

  factory DnsServer.parse(String source) {
    final hash = source.indexOf('#');
    final whole = DnsServer._(source, source);
    if (hash < 0) return whole;
    final server = DnsServer._(source, source.substring(0, hash));
    if (!server.takesExit) return whole;
    final String fragment;
    try {
      fragment = _unescape(source.substring(hash + 1));
    } on Object {
      return whole;
    }
    if (fragment.isEmpty) return server;
    final parts = fragment.split('&');
    // The Core keeps the last of two exits or of two values, an empty one too.
    final names = {
      for (final part in parts)
        part.contains('=') ? part.split('=').first : null,
    };
    if (names.length < parts.length || parts.contains('')) return whole;
    return server.copyWith(
      exit: () => parts.firstWhereOrNull((part) => !part.contains('=')),
      params: parts.where((part) => part.contains('=')).toList(),
    );
  }

  static final _system = RegExp(r'system(#|$)');
  static final _reserved = RegExp('[&=]');
  static final _splits = RegExp('[% ,;]');
  static final _nonAscii = RegExp(r'[^\x00-\x7f]+');

  /// [Uri.decodeComponent] refuses a text with letters outside ASCII.
  static String _unescape(String text) => Uri.decodeComponent(
    text.replaceAllMapped(_nonAscii, (it) => Uri.encodeComponent(it[0]!)),
  );

  /// The Core takes a name with one of these for a parameter.
  static bool canName(String exit) => !exit.contains(_reserved);

  final String source;

  /// With its opening, and with all that follows where that cannot be split.
  final String address;
  final String? exit;
  final List<String> params;

  int get _separator => address.indexOf('://');

  String get _opening {
    if (address.trim() == 'system') return 'system';
    final end = _separator;
    if (end < 0) return 'udp';
    final opening = address.substring(0, end).trim().toLowerCase();
    return opening == 'dhcp' && address.startsWith(_system, end + 3)
        ? 'system'
        : opening;
  }

  bool get isSystem => _opening == 'system';

  bool get takesExit => _protocols.contains(_opening) && !address.contains('#');

  bool get isWhole => !takesExit && !isSystem;

  String? get unknownOpening =>
      _protocols.contains(_opening) || _openingsWithoutExit.contains(_opening)
      ? null
      : address.substring(0, _separator + 3).trim();

  String? get protocol => !takesExit
      ? null
      : _opening == 'https' && params.contains('h3=true')
      ? 'HTTP/3'
      : _opening.toUpperCase();

  String get host => takesExit && _separator >= 0
      ? address.substring(_separator + 3)
      : address;

  bool get isIp {
    final host = this.host.trim().split('/').first;
    final (start, end) = (host.indexOf('['), host.indexOf(']'));
    final bare = start == 0 && end > 0
        ? host.substring(1, end)
        : ':'.allMatches(host).length == 1
        ? host.split(':').first
        : host;
    return isSystem || InternetAddress.tryParse(bare) != null;
  }

  DnsServer copyWith({
    String? address,
    ValueGetter<String?>? exit,
    List<String>? params,
  }) => DnsServer._(
    source,
    address ?? this.address,
    exit == null ? this.exit : exit(),
    params ?? this.params,
  );

  DnsServer withTyped(String typed) {
    final read = DnsServer.parse(typed.trim());
    return !typed.contains('#') || !read.takesExit
        ? copyWith(address: typed)
        : copyWith(
            address: read.address,
            exit: () => read.exit ?? exit,
            params: read.params.isEmpty ? params : read.params,
          );
  }

  String get text => this == DnsServer.parse(source) ? source : encoded;

  String get encoded {
    final fragment = [
      if (takesExit) ...[...params, ?exit],
    ].join('&').replaceAllMapped(_splits, (it) => Uri.encodeComponent(it[0]!));
    final address = this.address.trim();
    if (fragment.isEmpty) return address;
    final type = InternetAddress.tryParse(address)?.type;
    // The Core reads a bare IPv6 address only where nothing follows it.
    return type == InternetAddressType.IPv6
        ? '[$address]#$fragment'
        : '$address#$fragment';
  }

  @override
  bool operator ==(Object other) =>
      other is DnsServer &&
      other.source == source &&
      other.address == address &&
      other.exit == exit &&
      listEquals(other.params, params);

  @override
  int get hashCode =>
      Object.hash(source, address, exit, Object.hashAll(params));
}

String escapedDnsServer(String server) => server.replaceAllMapped(
  RegExp(r'(?<=#.*)[ ,;]'),
  (separator) => Uri.encodeComponent(separator[0]!),
);

/// The servers of a policy's text, apart as the host takes them apart.
List<String> dnsServersOf(String text) =>
    switch (text.splitByMultipleSeparators) {
      final List<String> servers => servers,
      _ => [if (text.trim().isNotEmpty) text],
    };

typedef DnsMatcher = ({RuleAction type, String content});

const dnsMatcherTypes = {
  RuleAction.DOMAIN_SUFFIX: '+.',
  RuleAction.DOMAIN: '',
  RuleAction.GEOSITE: 'geosite:',
  RuleAction.RULE_SET: 'rule-set:',
};

DnsMatcher dnsMatcherOf(String key) {
  const suffix = RuleAction.DOMAIN_SUFFIX;
  final prefix = dnsMatcherTypes[suffix]!;
  final names = key.split(',').map((name) => name.trim());
  if (names.every((name) => name.startsWith(prefix))) {
    final domains = names.map((name) => name.substring(prefix.length));
    return (type: suffix, content: domains.join(','));
  }
  for (final MapEntry(key: type, value: prefix) in dnsMatcherTypes.entries) {
    if (type != RuleAction.DOMAIN &&
        type != suffix &&
        key.toLowerCase().startsWith(prefix)) {
      return (type: type, content: key.substring(prefix.length));
    }
  }
  return (type: RuleAction.DOMAIN, content: key);
}

final _domainEnds = {
  RuleAction.DOMAIN_SUFFIX: RegExp(r'^[+.]+|\.+$'),
  RuleAction.DOMAIN: RegExp(r'\.+$'),
};

/// The Core refuses a config for a space or a dot at the end of a name.
String? typedDnsMatcherKey(DnsMatcher typed) {
  final (:type, :content) = typed;
  final ends = _domainEnds[type];
  final names = [
    if (type == RuleAction.RULE_SET)
      content.trim()
    else
      for (final name in content.split(','))
        ends == null ? name.trim() : name.trim().replaceAll(ends, ''),
  ].where((name) => name.isNotEmpty);
  final prefix = dnsMatcherTypes[type]!;
  final next = type == RuleAction.DOMAIN_SUFFIX ? ',$prefix' : ',';
  return names.isEmpty ? null : '$prefix${names.join(next)}';
}

String dnsMatcherKey(DnsMatcher matcher) =>
    '${dnsMatcherTypes[matcher.type]}${matcher.content}';

/// The same for two keys the Core takes for one.
String dnsKeyIdentity(String key) =>
    dnsMatcherOf(key).type == RuleAction.RULE_SET
    ? dnsMatcherKey(dnsMatcherOf(key))
    : key.toLowerCase();

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

import 'clash_config.dart';

/// The fields of [document]'s `dns`, `sniffer` and `ntp` that a custom
/// profile's pages can hold. The names in them are still the file's, which the
/// host follows as it saves them.
ProfileOverrides importSections(
  Map<String, Object?> document, {
  required void Function(String name) onSkipped,
}) {
  String read(
    String section,
    List<OverrideKey> values,
    void Function(String content) decode,
  ) => _usableYaml(section, document[section], values, decode, onSkipped);

  final dns = defaultDns.applyOverrideYaml(
    read('dns', DnsOverrideKey.values, defaultDns.applyOverrideYaml),
  );
  final sniffer = defaultSniffer.applyOverrideYaml(
    read(
      'sniffer',
      SnifferOverrideKey.values,
      defaultSniffer.applyOverrideYaml,
    ),
  );
  final ntp = defaultNtp.applyOverrideYaml(
    read(
      'ntp',
      [...NtpOverrideKey.values]..remove(NtpOverrideKey.dialerProxy),
      defaultNtp.applyOverrideYaml,
    ),
  );
  return ProfileOverrides(
    dns: dns.dns,
    dnsOverrideKeys: dns.keys,
    sniffer: sniffer.sniffer,
    snifferOverrideKeys: sniffer.keys,
    ntp: ntp.ntp,
    ntpOverrideKeys: ntp.keys,
  );
}

/// The fields that [decode], which throws on others, can take.
String _usableYaml(
  String section,
  Object? value,
  List<OverrideKey> values,
  void Function(String content) decode,
  void Function(String name) onSkipped,
) {
  if (value is! Map) {
    if (value != null) onSkipped(section);
    return '';
  }
  final usable = <String, Object?>{};
  var isFilterReadable = true;
  for (final (path, value) in overrideFields(
    value,
    values,
    normalizeField: section == 'sniffer'
        ? (protocol) => protocol.toUpperCase()
        : null,
  )) {
    final key = values.firstWhereOrNull((key) => key.path == path);
    final parent = key?.parent;
    if (value == null && parent != SnifferOverrideKey.sniffSection) continue;
    try {
      if (key == null) throw FormatException(path);
      final field = switch (value) {
        null => const <String, Object?>{},
        List() => [for (final item in value) item is num ? '$item' : item],
        String()
            when key == DnsOverrideKey.enhancedMode ||
                key == DnsOverrideKey.fakeIpFilterMode =>
          value.toLowerCase(),
        Map() when dnsPolicyKeys.contains(key) => _readPolicy(
          value,
          onSkipped: (entry) => onSkipped('$section.$path: $entry'),
        ),
        _ => value,
      };
      if (field is Map && field.isEmpty && value is Map && value.isNotEmpty) {
        continue;
      }
      if (!_isValid(key, field)) throw FormatException(path);
      final fields = parent == null
          ? {path: field}
          : {
              parent: {...?usable[parent] as Map?, key.field: field},
            };
      decode(writeYaml(fields));
      usable.addAll(fields);
    } catch (_) {
      onSkipped('$section.$path');
      if (key == DnsOverrideKey.fakeIpFilterMode) isFilterReadable = false;
    }
  }
  final filter = DnsOverrideKey.fakeIpFilter.path;
  if (!isFilterReadable && usable.containsKey(filter)) {
    usable.remove(filter);
    onSkipped('$section.$filter');
  }
  return writeYaml(usable);
}

/// A policy keeps its servers in one text, which has to split back into them.
Map<String, List<String>> _readPolicy(
  Map<Object?, Object?> policy, {
  required void Function(String entry) onSkipped,
}) {
  final read = <String, List<String>>{};
  for (final MapEntry(key: domain, :value) in policy.entries) {
    final servers = value is List ? value : [value];
    if (servers.isEmpty) onSkipped('$domain');
    for (final item in servers) {
      final server = item is String ? escapedDnsServer(item) : '';
      final parts = '$server, $server'.splitByMultipleSeparators;
      if (const DeepCollectionEquality().equals(parts, [server, server])) {
        (read['$domain'] ??= []).add(server);
      } else {
        onSkipped('$domain: $item');
      }
    }
  }
  return read;
}

/// What the pages refuse to save and the Core would take, or not read yet.
bool _isValid(OverrideKey key, Object value) => switch (key) {
  DnsOverrideKey.listen => value is String && isListenAddress(value),
  DnsOverrideKey.fallbackFilterIpcidr =>
    value is List && value.every((item) => isCidr('$item')),
  NtpOverrideKey.server => value is String && isHost(value),
  NtpOverrideKey.port => value is int && value >= 1 && value <= 65535,
  NtpOverrideKey.interval => value is int && value >= 1 && value <= 0x7fffffff,
  _ => value is! num || value is int && value >= 0 && value <= 0x7fffffff,
};

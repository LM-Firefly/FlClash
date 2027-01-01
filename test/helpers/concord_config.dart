import 'dart:convert';
import 'dart:io';

import '../../tool/src/concord_schema.dart';

final _schema = ConcordSchema.load();

final _defaults =
    jsonDecode(
          File(
            'concord/crates/config/tests/golden/empty.json',
          ).readAsStringSync(),
        )
        as Map<String, Object?>;

Set<String> concordKeys(String section) => _schema.keys(section);

/// The keys of [section] Concord applies, leaving out the T2 ones it only
/// warns about and the inert ones it reads without effect.
Set<String> concordSupportedKeys(String section) =>
    _schema.keys(section, concordAppliedTiers);

Map<String, Object?> concordDefaults(String section) =>
    _defaults[section]! as Map<String, Object?>;

Set<String> concordProxyTypes() => concordKeys('proxy-types');

/// The keys each function of the core's proxy parser reads, by function name,
/// with the `parse` of a file of its own named after the file.
Map<String, ({Set<String> top, Set<String> nested})> concordProxyReaders() {
  const root = 'concord/crates/config/src/proxy';
  final function = RegExp(
    r'^(?:pub(?:\((?:super|crate)\))? )?fn (\w+)[\s\S]*?^\}',
    multiLine: true,
  );
  final read = RegExp(
    r'(?:\b(\w+)\s*\.(?:req_string|string|strings|boolean|opt_bool|opt_string|'
    r'opt_u16|u16|req_u16|u32|u64|i64|loose|string_map|list_map|u8_list|sub|'
    r'object|mark|has|raw)\(\s*'
    r'|\b(?:headers|seconds|reuse_settings|tls_opts|tls_without_reality|'
    r'uot_version|placement)'
    r'\(\s*(?:&mut )?(\w+),\s*'
    r'|\bport_or_ports\(f, port, '
    r'|\bnon_negative\('
    r'|\blet key = )'
    r'"([\w-]+)"',
  );
  final functions = <String, ({Set<String> top, Set<String> nested})>{};
  for (final file in const [
    '../congestion',
    'parse',
    'parse/easytier',
    'parse/gost_relay',
    'parse/masque',
    'parse/naive',
    'parse/ss',
    'parse/tls',
    'parse/transport',
    'parse/trusttunnel',
    'parse/wireguard',
    'openvpn',
    'rematch',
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

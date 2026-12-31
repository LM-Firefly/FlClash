import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// `services/host` reads the same samples.
void main() {
  test('providers are listed as the host lists them', () {
    final cases =
        json.decode(
              File(
                'services/host/tests/proxy_providers.json',
              ).readAsStringSync(),
            )
            as List;
    for (final sample in cases.cast<Map<String, Object?>>()) {
      final entries = (sample['entries'] as Map?) ?? const {};
      final configs = (sample['configs']! as List).toSet();
      final listed = listedProxyProviders(
        {
          for (final MapEntry(:key, :value) in entries.entries)
            key as String: ProxyProviderOptions.fromJson((value as Map).cast()),
        },
        [
          for (final (index, group) in (sample['groups']! as List).indexed)
            ProxyGroup.fromJson({
              ...?((group as Map)['definition'] as Map?)?.cast(),
              'name': '$index',
              'type': 'select',
              'use': group['use'],
            }),
        ],
      );

      expect(
        [
          for (final (:name, :source, :used) in listed)
            {
              'name': name,
              'source': source,
              'used': used,
              'valid': configs.contains(source),
            },
        ],
        sample['listed'],
        reason: sample['name'] as String,
      );
    }
  });
}

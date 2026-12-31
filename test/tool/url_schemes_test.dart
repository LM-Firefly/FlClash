import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/link.dart';
import 'package:flutter_test/flutter_test.dart';

/// `services/host` is tested with the same sample.
void main() {
  final schemes = json.decode(
    File('services/host/tests/schemes.json').readAsStringSync(),
  );

  test('the app reads the schemes the host registers', () {
    expect(protocolSchemes, schemes);
  });

  test('the Windows installer moves and removes the same', () {
    final script = File(
      'windows/packaging/exe/inno_setup.iss',
    ).readAsStringSync();
    final list = RegExp(
      r'function ProtocolSchemes[^\[]*\[([^\]]*)\]',
    ).firstMatch(script)!;
    expect([
      for (final scheme in list[1]!.split(','))
        scheme.trim().replaceAll("'", ''),
    ], schemes);
  });
}

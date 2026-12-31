import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _dart = p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'dart');

Map<String, String> _generatedUnder(String root) => {
  for (final directory in ['lib', 'android', 'ios'])
    for (final file in Directory(
      p.join(root, directory),
    ).listSync(recursive: true))
      if (file is File && p.basename(file.parent.path) == 'generated')
        p.relative(file.path, from: root): file.readAsStringSync(),
};

void main() {
  test('the generated code is what the definitions give', () async {
    // Inside the package, so that it is formatted by the same options.
    final fresh = Directory('.dart_tool').createTempSync('generated');
    addTearDown(() => fresh.deleteSync(recursive: true));

    final run = await Process.run(_dart, [
      'run',
      'tool/generate.dart',
      fresh.path,
    ]);

    expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    expect(
      _generatedUnder('.'),
      _generatedUnder(fresh.path),
      reason: 'run `make system-api`',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}

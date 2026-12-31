import 'dart:io';

import 'package:test/test.dart';

import 'sources.dart';

final _call = RegExp(r"(?<!Never )unsupportedOnHost\(\s*'([^']*)'");

const _unregistered = {
  'lib/common/path.dart The Core home',
  'lib/host/hosted_core.dart The Core',
};

void main() {
  test('no host kind is left without an answer', () {
    expect({
      for (final file in sourceEntities().whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final match in _call.allMatches(file.readAsStringSync()))
            '${file.path} ${match[1]}',
    }, _unregistered);
  });
}

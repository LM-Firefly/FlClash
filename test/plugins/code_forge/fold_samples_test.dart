import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(initEditorNative);

  final samples =
      jsonDecode(File('test/plugins/code_forge/folds.json').readAsStringSync())
          as List;
  for (final sample in samples.cast<Map<String, dynamic>>()) {
    testWidgets(sample['name'] as String, (tester) async {
      final text = sample['text'] as String;
      expect(await foldsOf(tester, text, text.split('\n').length), [
        for (final [start as int, end as int] in sample['folds'] as List)
          (start, end),
      ]);
    });
  }
}

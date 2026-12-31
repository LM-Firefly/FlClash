import 'package:code_forge/code_forge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(initEditorNative);

  test('line commands leave out the line a selection ends at the start of', () {
    // As a click on the first line number selects.
    const firstLine = TextSelection(baseOffset: 0, extentOffset: 2);
    final controller = CodeForgeController()..text = 'a\nb\nc';
    addTearDown(controller.dispose);

    controller
      ..selection = firstLine
      ..indent();
    expect(controller.text, '  a\nb\nc');
    controller.unindent();
    expect(controller.text, 'a\nb\nc');

    controller
      ..selection = firstLine
      ..moveLineDown();
    expect(controller.text, 'b\na\nc');
    expect(controller.selectedLines, (1, 1));
    controller.moveLineDown();
    expect(controller.text, 'b\nc\na');
    expect(controller.selectedLines, (2, 2));
    controller.moveLineUp();
    expect(controller.text, 'b\na\nc');
  });
}

import 'dart:ui' as ui;

import 'package:code_forge/code_forge.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _glyphWidth = 16.0;

List<T> _painted<T>(
  WidgetTester tester,
  Symbol method,
  T Function(List<dynamic> args) read,
) {
  final painted = <T>[];
  expect(
    tester.allRenderObjects.firstWhere(
      (object) => object.runtimeType.toString() == '_CodeFieldRenderer',
    ),
    paints..everything((called, args) {
      if (called == method) painted.add(read(args));
      return true;
    }),
  );
  return painted;
}

List<double> _guidesAcross(WidgetTester tester) =>
    _painted(tester, #drawLine, (args) => (args[0] as Offset).dx)..sort();

(ui.Paragraph, Offset) _paragraphOf(List<dynamic> args) =>
    (args[0] as ui.Paragraph, args[1] as Offset);

Rect _rectOf(List<dynamic> args) => args[0] as Rect;

void main() {
  setUpAll(initEditorNative);

  testWidgets('selecting all of a long text gives the menu the rows in view', (
    tester,
  ) async {
    final line = 'key: ${'v' * 100}';
    final controller = CodeForgeController()
      ..text = List.filled(300, line).join('\n');
    Rect? selectionRect;
    await pumpEditor(
      tester,
      controller,
      onContextMenu: (context, request) =>
          selectionRect = request.selectionRect,
    );
    controller.selectAll();
    await settle(tester, 2);
    final editor = tester.getRect(find.byType(CodeForge));
    await tester.tapAt(editor.center, buttons: kSecondaryButton);
    await settle(tester, 2);

    expect(selectionRect!.right, editor.right);
    expect(selectionRect!.bottom, editor.bottom);
  });

  testWidgets('a wrapped row the selection takes one character of counts for '
      'the menu', (tester) async {
    final controller = CodeForgeController()..text = '${'a' * 60}\nb';
    CodeForgeContextMenuRequest? request;
    await pumpEditor(
      tester,
      controller,
      lineWrap: true,
      onContextMenu: (context, value) => request = value,
    );
    await tester.tapAt(
      tester.getCenter(find.byType(CodeForge)),
      buttons: kSecondaryButton,
    );
    await settle(tester, 2);
    double heightOf(int end) {
      controller.selection = TextSelection(baseOffset: 0, extentOffset: end);
      return request!.selectionRect!.height;
    }

    // The text can only fill a row whole, so the caret after it stays there.
    final view = tester.getSize(find.byType(CodeForge)).width;
    controller.selection = const TextSelection.collapsed(offset: 0);
    final textLeft =
        request!.selectionRect!.left -
        tester.getTopLeft(find.byType(CodeForge)).dx;
    final perRow = (view - textLeft) ~/ _glyphWidth;
    expect(heightOf(perRow), editorLineHeight);
    expect(heightOf(perRow + 1), editorLineHeight * 2);

    final rows = (60 / perRow).ceil();
    expect(heightOf(60), editorLineHeight * rows);
    expect(heightOf(61), editorLineHeight * rows);
    expect(heightOf(62), editorLineHeight * (rows + 1));
  });

  testWidgets('the line indicator follows an edit above the view', (
    tester,
  ) async {
    final controller = CodeForgeController()
      ..text = [
        'k: ${'word ' * 100}',
        for (var i = 1; i < 200; i++) 'k$i: v',
      ].join('\n');
    late CodeForgeScrollbarDetails scrollbar;
    await pumpEditor(
      tester,
      controller,
      lineWrap: true,
      scrollbarBuilder: (context, details, child) {
        scrollbar = details;
        return child;
      },
    );
    scrollbar.controller.jumpTo(100 * editorLineHeight);
    await settle(tester, 2);
    expect(scrollbar.firstVisibleLine.value, lessThan(95));

    controller.replaceRange(0, controller.getLineText(0).length, 'k: v');

    expect(scrollbar.firstVisibleLine.value, 101);
    await settle(tester, 2);
    expect(scrollbar.firstVisibleLine.value, 101);
  });

  testWidgets('a guide keeps its place until a shorter indent is kept', (
    tester,
  ) async {
    final controller = CodeForgeController()
      ..text = 'a:\n    b:\n      c: d\ne: f';
    addTearDown(controller.dispose);
    await pumpEditor(tester, controller);
    await focusEditor(tester);
    controller.selection = const TextSelection.collapsed(offset: 7);
    await tester.pump();
    final before = _guidesAcross(tester);
    expect(before, hasLength(2));

    final value = controller.currentTextEditingValue;
    await sendDeltas(tester, [textDelta(value.text, '', 5, 7)]);
    await tester.pump();
    expect(controller.isBufferActive, isTrue);
    expect(_guidesAcross(tester), before);
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);

    expect(controller.getLineText(1), '  b:');
    expect(_guidesAcross(tester), [
      before.first,
      before.last - 2 * _glyphWidth,
    ]);
  });

  testWidgets('a composition shows on a wrapped line whose first row is out '
      'of view', (tester) async {
    final controller = CodeForgeController()..text = 'word ' * 400;
    await pumpEditor(tester, controller, lineWrap: true);
    await focusEditor(tester);
    controller.selection = TextSelection.collapsed(offset: controller.length);
    await settle(tester);

    final value = controller.currentTextEditingValue;
    final caret = value.selection.extentOffset;
    await sendDeltas(tester, [
      {
        ...textDelta(value.text, 'xyz', caret, caret),
        'composingBase': caret,
        'composingExtent': caret + 3,
      },
    ]);
    expect(controller.isComposingActive, isTrue);

    final (composing, at) = _painted(
      tester,
      #drawParagraph,
      (args) => (args[0] as ui.Paragraph, args[1] as Offset),
    ).last;
    expect(composing.longestLine, 3 * _glyphWidth);
    expect(at.dy, inInclusiveRange(0, 600 - editorLineHeight));
  });

  for (final (fontSize, height) in [(16.0, 1.2), (18.0, 1.2), (17.0, 1.35)]) {
    for (final rows in [1, 60, 300]) {
      testWidgets('a line of $rows rows at $fontSize by $height ends where the '
          'next one starts', (tester) async {
        // Two such words never fit in one row, so each takes its own.
        String word(int row) => 'r${'$row'.padLeft(11, '0')}';
        final long = List.generate(rows, word).join(' ');
        final controller = CodeForgeController()..text = '$long\n${word(0)}';
        await pumpEditor(
          tester,
          controller,
          lineWrap: true,
          textStyle: TextStyle(fontSize: fontSize, height: height),
        );
        await focusEditor(tester);
        controller.selection = TextSelection.collapsed(
          offset: controller.length,
        );
        await settle(tester, 2);

        final painted = _painted(tester, #drawParagraph, _paragraphOf);
        final [(line, at), (_, nextAt)] = painted
            .where((it) => it.$1.longestLine >= 12 * fontSize)
            .toList();
        expect(nextAt.dy, at.dy + line.height);

        final rowHeight = line.height / line.numberOfLines;
        final lastRow = at.dy + line.height - rowHeight;
        await tester.tapAt(
          tester.getTopLeft(find.byType(CodeForge)) +
              Offset(at.dx + 3.2 * fontSize, lastRow + rowHeight / 2),
        );
        await settle(tester, 2);
        expect(controller.selection.extentOffset, long.length - 12 + 3);
        final rects = _painted(tester, #drawRect, _rectOf);
        final caret = rects.singleWhere((rect) => rect.width == 1.5);
        expect(caret.top, lastRow);
        expect(caret.height, rowHeight);
      });
    }
  }
}

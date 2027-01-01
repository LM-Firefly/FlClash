import 'package:code_forge/code_forge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _document = 'proxies:\n  - name: a\n    port: 80\nrules:\n  - MATCH,a';

const _keys = {
  'A': LogicalKeyboardKey.keyA,
  'D': LogicalKeyboardKey.keyD,
  'V': LogicalKeyboardKey.keyV,
  'X': LogicalKeyboardKey.keyX,
  'Y': LogicalKeyboardKey.keyY,
  'Z': LogicalKeyboardKey.keyZ,
  'Up': LogicalKeyboardKey.arrowUp,
  'Down': LogicalKeyboardKey.arrowDown,
  'Left': LogicalKeyboardKey.arrowLeft,
  'Right': LogicalKeyboardKey.arrowRight,
  'Home': LogicalKeyboardKey.home,
  'End': LogicalKeyboardKey.end,
  'Backspace': LogicalKeyboardKey.backspace,
  'Delete': LogicalKeyboardKey.delete,
};

Future<void> _chord(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool control = false,
  bool meta = false,
  bool alt = false,
  bool shift = false,
}) async {
  final modifiers = [
    if (control) LogicalKeyboardKey.controlLeft,
    if (meta) LogicalKeyboardKey.metaLeft,
    if (alt) LogicalKeyboardKey.altLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final modifier in modifiers) {
    await tester.sendKeyDownEvent(modifier);
  }
  await tester.sendKeyEvent(key);
  for (final modifier in modifiers.reversed) {
    await tester.sendKeyUpEvent(modifier);
  }
  await settle(tester, 2);
}

void main() {
  setUpAll(initEditorNative);

  Future<(CodeForgeController, FindController, UndoRedoController)> pump(
    WidgetTester tester, {
    bool readOnly = false,
  }) async {
    final controller = CodeForgeController()..text = _document;
    final finder = FindController(controller);
    final undo = UndoRedoController();
    addTearDown(finder.dispose);
    addTearDown(undo.dispose);
    await pumpEditor(
      tester,
      controller,
      findController: finder,
      undoController: undo,
      readOnly: readOnly,
    );
    await focusEditor(tester);
    return (controller, finder, undo);
  }

  testWidgets('Escape leaves an open finder to the page', (tester) async {
    final (_, finder, _) = await pump(tester);
    finder.show();
    await settle(tester, 2);
    await focusEditor(tester);

    expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    expect(finder.isActive, isTrue);
  });

  testWidgets('a word composing leaves Escape and Backspace to the input '
      'method', (tester) async {
    final (controller, _, _) = await pump(tester);
    final value = controller.currentTextEditingValue;
    final caret = value.selection.extentOffset;
    await sendDeltas(tester, [
      {
        ...textDelta(value.text, 'n', caret, caret),
        'composingBase': caret,
        'composingExtent': caret + 1,
      },
    ]);
    expect(controller.isComposingActive, isTrue);

    const escape = LogicalKeyboardKey.escape;
    expect(await tester.sendKeyDownEvent(escape), isFalse);
    expect(await tester.sendKeyUpEvent(escape), isFalse);

    const backspace = LogicalKeyboardKey.backspace;
    expect(await tester.sendKeyDownEvent(backspace), isFalse);
    expect(await tester.sendKeyRepeatEvent(backspace), isFalse);
    expect(await tester.sendKeyUpEvent(backspace), isFalse);
  });

  testWidgets('read-only blocks edits', (tester) async {
    final (controller, _, _) = await pump(tester, readOnly: true);
    final clipboard = mockClipboard(tester);
    clipboard.text = 'x';

    controller.selection = TextSelection.collapsed(
      offset: controller.getLineStartOffset(1) + 4,
    );
    await _chord(tester, LogicalKeyboardKey.keyD, control: true);
    await _chord(tester, LogicalKeyboardKey.keyV, control: true);
    await _chord(tester, LogicalKeyboardKey.keyX, control: true);
    await _chord(tester, LogicalKeyboardKey.backspace, control: true);
    await _chord(tester, LogicalKeyboardKey.tab);
    expect(controller.text, _document);

    await _chord(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard.text, '  - name: a\n');
  });

  testWidgets('select all, copy, cut, paste and undo, redo', (tester) async {
    final (controller, _, undo) = await pump(tester);
    final clipboard = mockClipboard(tester);

    await _chord(tester, LogicalKeyboardKey.keyA, control: true);
    expect(
      controller.selection,
      TextSelection(baseOffset: 0, extentOffset: controller.length),
    );
    await _chord(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard.text, _document);

    controller.selection = TextSelection.collapsed(
      offset: controller.getLineStartOffset(2) + 2,
    );
    await _chord(tester, LogicalKeyboardKey.keyX, control: true);
    expect(clipboard.text, '    port: 80\n');
    expect(controller.lineCount, 4);

    controller.selection = const TextSelection.collapsed(offset: 3);
    await _chord(tester, LogicalKeyboardKey.keyV, control: true);
    expect(controller.getLineText(0), '    port: 80');
    expect(controller.getLineText(1), 'proxies:');

    await _chord(tester, LogicalKeyboardKey.keyZ, control: true);
    await _chord(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(controller.text, _document);
    await _chord(tester, LogicalKeyboardKey.keyY, control: true);
    expect(controller.lineCount, 4);
    await _chord(tester, LogicalKeyboardKey.keyZ, control: true, shift: true);
    expect(controller.getLineText(0), '    port: 80');
    expect(undo.canRedo, isFalse);
  });

  testWidgets('Tab indents and Shift+Tab outdents the selected lines', (
    tester,
  ) async {
    final (controller, _, _) = await pump(tester);
    final tab = controller.tabSpace;

    controller.selection = TextSelection(
      baseOffset: 2,
      extentOffset: controller.getLineStartOffset(1) + 2,
    );
    await _chord(tester, LogicalKeyboardKey.tab);
    expect(controller.getLineText(0), '${tab}proxies:');
    expect(controller.getLineText(1), '$tab  - name: a');

    await _chord(tester, LogicalKeyboardKey.tab, shift: true);
    expect(controller.text, _document);
  });

  testWidgets('Ctrl+arrows move by word and Ctrl+Backspace/Delete delete one', (
    tester,
  ) async {
    final (controller, _, _) = await pump(tester);
    final line = controller.getLineStartOffset(1);

    controller.selection = TextSelection.collapsed(offset: line);
    await _chord(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(controller.selection.extentOffset, line + 2);
    await _chord(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(controller.selection.extentOffset, line + 3);
    await _chord(
      tester,
      LogicalKeyboardKey.arrowRight,
      control: true,
      shift: true,
    );
    expect(
      controller.selection,
      TextSelection(baseOffset: line + 3, extentOffset: line + 4),
    );
    await _chord(tester, LogicalKeyboardKey.arrowLeft, control: true);
    expect(controller.selection, TextSelection.collapsed(offset: line + 2));

    controller.selection = TextSelection.collapsed(
      offset: line + '  - name'.length,
    );
    await _chord(tester, LogicalKeyboardKey.backspace, control: true);
    expect(controller.getLineText(1), '  - : a');
    await _chord(tester, LogicalKeyboardKey.delete, control: true);
    expect(controller.getLineText(1), '  -  a');
  });

  testWidgets('Apple platforms use Cmd and Option', (tester) async {
    final (controller, _, _) = await pump(tester);

    controller.selection = TextSelection.collapsed(
      offset: controller.getLineStartOffset(1) + '  - name'.length,
    );
    await _chord(tester, LogicalKeyboardKey.backspace, alt: true);
    expect(controller.getLineText(1), '  - : a');
    await _chord(tester, LogicalKeyboardKey.keyZ, meta: true);
    expect(controller.text, _document);
    await _chord(tester, LogicalKeyboardKey.keyZ, meta: true, shift: true);
    expect(controller.getLineText(1), '  - : a');
    await _chord(tester, LogicalKeyboardKey.backspace, meta: true);
    expect(controller.getLineText(1), ': a');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  group('the shortcuts', () {
    const text = 'one two\nthree four\nfive six';

    // Each chord is held against the call it stands for, made on the same text.
    Future<void> check(
      WidgetTester tester,
      String chord,
      void Function(CodeForgeController, UndoRedoController) call, {
      bool undoFirst = false,
    }) async {
      final (controller, _, undo) = await pump(tester);
      Future<(String, TextSelection)> after(Future<void> Function() act) async {
        controller.text = text;
        undo.clear();
        controller.selection = const TextSelection.collapsed(offset: 14);
        controller.duplicateLine();
        if (undoFirst) undo.undo();
        controller.selection = const TextSelection.collapsed(offset: 25);
        await settle(tester, 2);
        final before = (controller.text, controller.selection);
        await act();
        await settle(tester, 2);
        final result = (controller.text, controller.selection);
        expect(result, isNot(before), reason: '$chord does something');
        return result;
      }

      mockClipboard(tester).text = 'pasted';
      final expected = await after(() async => call(controller, undo));
      final keys = chord.split('+');
      final pressed = await after(
        () => _chord(
          tester,
          _keys[keys.last]!,
          control: keys.contains('Ctrl'),
          meta: keys.contains('Cmd'),
          alt: keys.contains('Alt'),
          shift: keys.contains('Shift'),
        ),
      );
      expect(pressed, expected, reason: chord);
    }

    Future<void> checkAll(WidgetTester tester, {required bool apple}) async {
      final command = apple ? 'Cmd' : 'Ctrl', word = apple ? 'Alt' : 'Ctrl';
      final line = apple ? 'Alt' : 'Ctrl+Shift';
      final top = apple ? 'Cmd+Up' : 'Ctrl+Home';
      final bottom = apple ? 'Cmd+Down' : 'Ctrl+End';
      final shiftTop = top.replaceFirst('+', '+Shift+');
      final shiftBottom = bottom.replaceFirst('+', '+Shift+');
      final bindings =
          <String, void Function(CodeForgeController, UndoRedoController)>{
            '$command+A': (c, _) => c.selectAll(),
            '$command+X': (c, _) => c.cut(),
            '$command+V': (c, _) => c.paste(),
            '$command+D': (c, _) => c.duplicateLine(),
            '$command+Z': (_, undo) => undo.undo(),
            '$word+Backspace': (c, _) => c.deleteWordBackward(),
            '$word+Delete': (c, _) => c.deleteWordForward(),
            '$word+Left': (c, _) => c.moveWordLeft(),
            '$word+Right': (c, _) => c.moveWordRight(),
            '$word+Shift+Left': (c, _) => c.moveWordLeft(extend: true),
            '$word+Shift+Right': (c, _) => c.moveWordRight(extend: true),
            '$line+Up': (c, _) => c.moveLineUp(),
            '$line+Down': (c, _) => c.moveLineDown(),
            top: (c, _) => c.pressDocumentHomeKey(),
            bottom: (c, _) => c.pressDocumentEndKey(),
            shiftTop: (c, _) => c.pressDocumentHomeKey(isShiftPressed: true),
            shiftBottom: (c, _) => c.pressDocumentEndKey(isShiftPressed: true),
            'Shift+Up': (c, _) => c.pressUpArrowKey(isShiftPressed: true),
            'Shift+Down': (c, _) => c.pressDownArrowKey(isShiftPressed: true),
            'Shift+Left': (c, _) => c.pressLeftArrowKey(isShiftPressed: true),
            'Shift+Right': (c, _) => c.pressRightArrowKey(isShiftPressed: true),
            'Home': (c, _) => c.pressHomeKey(),
            'End': (c, _) => c.pressEndKey(),
            'Shift+Home': (c, _) => c.pressHomeKey(isShiftPressed: true),
            'Shift+End': (c, _) => c.pressEndKey(isShiftPressed: true),
            if (apple) ...{
              'Cmd+Backspace': (c, _) => c.deleteToLineStart(),
              'Cmd+Left': (c, _) => c.pressHomeKey(),
              'Cmd+Right': (c, _) => c.pressEndKey(),
              'Cmd+Shift+Left': (c, _) => c.pressHomeKey(isShiftPressed: true),
              'Cmd+Shift+Right': (c, _) => c.pressEndKey(isShiftPressed: true),
            },
          };
      for (final MapEntry(key: chord, value: call) in bindings.entries) {
        await check(tester, chord, call);
      }
      for (final chord in ['$command+Shift+Z', if (!apple) 'Ctrl+Y']) {
        await check(tester, chord, (_, undo) => undo.redo(), undoFirst: true);
      }
    }

    testWidgets(
      'on Apple platforms',
      (tester) => checkAll(tester, apple: true),
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.iOS,
      }),
    );

    testWidgets(
      'on the other platforms',
      (tester) => checkAll(tester, apple: false),
      variant: TargetPlatformVariant.all(
        excluding: const {TargetPlatform.macOS, TargetPlatform.iOS},
      ),
    );

    testWidgets('leave Shift+Up and Shift+Down to the caret while suggestions '
        'show', (tester) async {
      final (controller, _, _) = await pump(tester);
      controller.selection = const TextSelection.collapsed(offset: 12);
      await settle(tester, 2);
      controller.suggestionsNotifier.value = const [
        CodeForgeSuggestion(label: 'a'),
        CodeForgeSuggestion(label: 'b'),
      ];
      await tester.pump();

      await _chord(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(controller.selection.baseOffset, 12);
      expect(controller.selection.extentOffset, greaterThan(12));
      controller.selection = const TextSelection.collapsed(offset: 12);
      await _chord(tester, LogicalKeyboardKey.arrowUp, shift: true);
      expect(controller.selection.baseOffset, 12);
      expect(controller.selection.extentOffset, lessThan(12));
    });
  });
}

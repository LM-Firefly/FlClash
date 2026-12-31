part of '../code_area.dart';

extension _EditorStateKeyboard on _CodeForgeState {
  bool get _readOnly => _controller.readOnly;

  // A word still composing is shown over the document, not held in it, and
  // the state sent once focus returns would leave the platform without it.
  void _handleFocusChange() {
    if (_focusNode.hasFocus) {
      _openImeConnection();
      return;
    }
    _controller.suggestionsNotifier.value = null;
    if (!_controller.isComposingActive) return;
    _controller.commitComposition();
    if (_connection?.attached ?? false) {
      _connection!.setEditingState(_controller.currentTextEditingValue);
    }
  }

  void _openImeConnection() {
    if (!_focusNode.hasFocus || _readOnly) return;
    if (!(_connection?.attached ?? false)) _attachImeConnection();
    if (!_isMobile) _connection!.show();
    _connection!.setEditingState(_controller.currentTextEditingValue);
  }

  // Closing the connection from this side leaves the platform nothing to end
  // a composition with, so it is committed here.
  void _closeImeConnection() {
    final connection = _connection;
    if (connection == null) return;
    _connection = null;
    connection.close();
    if (_controller.connection == connection) {
      _controller
        ..connection = null
        ..commitCompositionOnClose(later: true);
    }
  }

  void _attachImeConnection() {
    _controller.connection = _connection = TextInput.attach(
      _controller,
      TextInputConfiguration(
        readOnly: widget.readOnly,
        enableDeltaModel: true,
        inputType: TextInputType.multiline,
        inputAction: TextInputAction.newline,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        viewId: View.of(context).viewId,
      ),
    );
  }

  void _resetImeConnection() {
    if (_readOnly || !_focusNode.hasFocus) return;
    _closeImeConnection();
    _attachImeConnection();
    _connection!
      ..show()
      ..setEditingState(_controller.currentTextEditingValue);
  }

  // The keys that carry a modifier; [_handleEditingKey] has the plain ones.
  // Shift+Up and Shift+Down stand here to go before an open popup's arrows.
  List<(SingleActivator keys, bool edits, VoidCallback run)> get _shortcuts {
    final controller = _controller;
    final undo = _undoRedoController;
    final apple = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    SingleActivator command(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, control: !apple, meta: apple, shift: shift);
    SingleActivator byWord(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, control: !apple, alt: apple, shift: shift);
    SingleActivator moveLine(LogicalKeyboardKey key) => apple
        ? SingleActivator(key, alt: true)
        : SingleActivator(key, control: true, shift: true);
    const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown;
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const backspace = LogicalKeyboardKey.backspace;
    final top = apple ? up : LogicalKeyboardKey.home;
    final bottom = apple ? down : LogicalKeyboardKey.end;

    return [
      (command(LogicalKeyboardKey.keyA), false, controller.selectAll),
      (command(LogicalKeyboardKey.keyC), false, controller.copy),
      (command(LogicalKeyboardKey.keyX), true, controller.cut),
      (command(LogicalKeyboardKey.keyV), true, controller.paste),
      (command(LogicalKeyboardKey.keyD), true, controller.duplicateLine),
      (command(LogicalKeyboardKey.keyZ), true, undo.undo),
      (command(LogicalKeyboardKey.keyZ, shift: true), true, undo.redo),
      if (!apple) (command(LogicalKeyboardKey.keyY), true, undo.redo),
      (byWord(backspace), true, controller.deleteWordBackward),
      (byWord(LogicalKeyboardKey.delete), true, controller.deleteWordForward),
      if (apple) (command(backspace), true, controller.deleteToLineStart),
      (moveLine(up), true, controller.moveLineUp),
      (moveLine(down), true, controller.moveLineDown),
      (
        const SingleActivator(up, shift: true),
        false,
        () => controller.pressUpArrowKey(isShiftPressed: true),
      ),
      (
        const SingleActivator(down, shift: true),
        false,
        () => controller.pressDownArrowKey(isShiftPressed: true),
      ),
      for (final shift in const [false, true]) ...[
        (
          byWord(left, shift: shift),
          false,
          () => controller.moveWordLeft(extend: shift),
        ),
        (
          byWord(right, shift: shift),
          false,
          () => controller.moveWordRight(extend: shift),
        ),
        (
          command(top, shift: shift),
          false,
          () => controller.pressDocumentHomeKey(isShiftPressed: shift),
        ),
        (
          command(bottom, shift: shift),
          false,
          () => controller.pressDocumentEndKey(isShiftPressed: shift),
        ),
        if (apple) ...[
          (
            command(left, shift: shift),
            false,
            () => controller.pressHomeKey(isShiftPressed: shift),
          ),
          (
            command(right, shift: shift),
            false,
            () => controller.pressEndKey(isShiftPressed: shift),
          ),
        ],
      ],
    ];
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_controller.isComposingActive) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    for (final (keys, edits, run) in _shortcuts) {
      if (!keys.accepts(event, keyboard)) continue;
      if (!edits || !_readOnly) {
        run();
        _resetCursorBlink();
      }
      return KeyEventResult.handled;
    }
    final key = event.logicalKey;
    if (_handleSuggestionKey(key)) return KeyEventResult.handled;
    final handled = _handleEditingKey(
      key,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      control: keyboard.isControlPressed || keyboard.isMetaPressed,
    );
    if (handled) _resetCursorBlink();
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _handleSuggestionKey(LogicalKeyboardKey key) {
    if (!(_controller.suggestions?.isNotEmpty ?? false)) return false;
    switch (key) {
      case LogicalKeyboardKey.arrowDown:
        _controller.moveSuggestionSelection(1);
      case LogicalKeyboardKey.arrowUp:
        _controller.moveSuggestionSelection(-1);
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.tab:
        _controller.acceptSuggestion();
      case LogicalKeyboardKey.escape:
        _controller.suggestionsNotifier.value = null;
      default:
        return false;
    }
    return true;
  }

  bool _handleEditingKey(
    LogicalKeyboardKey key, {
    required bool shift,
    required bool alt,
    required bool control,
  }) {
    final controller = _controller;
    switch (key) {
      case LogicalKeyboardKey.tab when shift && !control && !_readOnly:
        if (!controller.previousSnippetStop()) controller.unindent();
      case LogicalKeyboardKey.backspace:
        if (_readOnly) return true;
        controller.backspace();
        _controller.suggestionsNotifier.value = null;
      case LogicalKeyboardKey.delete:
        if (_readOnly) return true;
        controller.delete();
        _controller.suggestionsNotifier.value = null;
      case LogicalKeyboardKey.arrowDown when !alt:
        controller.pressDownArrowKey(isShiftPressed: shift);
      case LogicalKeyboardKey.arrowUp when !alt:
        controller.pressUpArrowKey(isShiftPressed: shift);
      case LogicalKeyboardKey.arrowRight:
        controller.pressRightArrowKey(isShiftPressed: shift);
      case LogicalKeyboardKey.arrowLeft:
        controller.pressLeftArrowKey(isShiftPressed: shift);
      case LogicalKeyboardKey.home:
        controller.pressHomeKey(isShiftPressed: shift);
      case LogicalKeyboardKey.end:
        controller.pressEndKey(isShiftPressed: shift);
      case LogicalKeyboardKey.escape:
        if (_controller.suggestions == null && !controller.isSnippetActive) {
          return false;
        }
        controller.endSnippet();
        _controller.suggestionsNotifier.value = null;
      case LogicalKeyboardKey.tab when !_readOnly:
        if (_controller.suggestions == null && !controller.nextSnippetStop()) {
          controller.indent();
        }
      case LogicalKeyboardKey.pageUp:
        _scrollPage(-1);
      case LogicalKeyboardKey.pageDown:
        _scrollPage(1);
      default:
        return false;
    }
    return true;
  }

  void _scrollPage(int direction) {
    _vscrollController.animateTo(
      _vscrollController.offset + direction * 650,
      duration: const Duration(milliseconds: 300),
      curve: Curves.ease,
    );
  }
}

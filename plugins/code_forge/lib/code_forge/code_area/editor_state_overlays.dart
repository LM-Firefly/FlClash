part of '../code_area.dart';

extension _EditorStateOverlays on _CodeForgeState {
  void _handleContextMenuRequest(Offset offset) {
    final stack = _editorStackKey.currentContext?.findRenderObject();
    if (stack is! RenderBox || !stack.attached) return;
    widget.onContextMenu(
      context,
      CodeForgeContextMenuRequest(
        globalPosition: stack.localToGlobal(offset),
        selectionRect: () => _renderer?.getVisibleSelectionRect(),
      ),
    );
  }

  Widget _buildVerticalScrollbar(BuildContext context, Widget child) {
    return widget.scrollbarBuilder(
      context,
      CodeForgeScrollbarDetails(
        controller: _vscrollController,
        firstVisibleLine: _firstVisibleLine,
      ),
      child,
    );
  }

  Widget _buildSuggestionPopup(
    BuildContext context,
    List<CodeForgeSuggestion> sugg,
    int? selectedIndex,
    Rect caretRect,
  ) {
    return widget.suggestionPopupBuilder(
      context,
      CodeForgeSuggestionDetails(
        suggestions: sugg,
        selectedIndex: selectedIndex,
        onAccept: _controller.acceptSuggestion,
        caretRect: caretRect,
      ),
    );
  }
}

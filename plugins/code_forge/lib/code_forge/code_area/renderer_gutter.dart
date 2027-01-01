part of '../code_area.dart';

extension _RendererGutter on _CodeFieldRenderer {
  bool _drawGutter(
    Canvas canvas,
    Offset offset,
    Color bgColor,
    TextStyle? gutterTextStyle, {
    required Stopwatch paintWatch,
    required int budgetUs,
    required int minColdLines,
  }) {
    final viewportHeight = vscrollController.position.viewportDimension;

    final gutterX = offset.dx;
    canvas.drawRect(
      Rect.fromLTWH(gutterX, offset.dy, _gutterWidth, viewportHeight),
      Paint()..color = bgColor,
    );

    final baseLineNumberStyle = (() {
      if (gutterTextStyle == null) {
        return editorTheme['root'];
      } else if (gutterTextStyle.color == null) {
        return gutterTextStyle.copyWith(color: editorTheme['root']?.color);
      } else {
        return gutterTextStyle;
      }
    })();

    final (activeFirstLine, activeLastLine) = controller.selectedLines;

    final activeLineColor =
        baseLineNumberStyle?.color ?? const Color(0xFFFFFFFF);
    final inactiveLineColor =
        baseLineNumberStyle?.color?.withAlpha(120) ?? const Color(0xFF9E9E9E);

    if (_cachedLineNumberStyle != baseLineNumberStyle ||
        _cachedLineNumberFontSize != _lineNumberFontSize) {
      _cachedLineNumberStyle = baseLineNumberStyle;
      _cachedLineNumberFontSize = _lineNumberFontSize;
      _lineNumberCache.clear();
      _activeLineNumberCache.clear();
    }

    final activeStyle = baseLineNumberStyle!.copyWith(
      fontSize: _lineNumberFontSize,
      color: activeLineColor,
    );
    final inactiveStyle = baseLineNumberStyle.copyWith(
      fontSize: _lineNumberFontSize,
      color: inactiveLineColor,
    );
    final activeParaStyle = activeStyle.getParagraphStyle();
    final activeUiStyle = activeStyle.getTextStyle();
    final inactiveParaStyle = inactiveStyle.getParagraphStyle();
    final inactiveUiStyle = inactiveStyle.getTextStyle();

    var builtNumbers = 0;
    var deferred = false;
    for (final i in _paintLines) {
      final contentTop = _lineTop(i);
      final isActive = i >= activeFirstLine && i <= activeLastLine;
      final cache = isActive ? _activeLineNumberCache : _lineNumberCache;
      var lineNumPara = cache[i];
      if (lineNumPara == null) {
        if (builtNumbers >= minColdLines &&
            paintWatch.elapsedMicroseconds >= budgetUs) {
          deferred = true;
          continue;
        }
        if (cache.length >= 400) {
          cache.clear();
        }
        builtNumbers++;
        lineNumPara = cache[i] = _buildLineNumberParagraph(
          '${i + 1}',
          isActive ? activeParaStyle : inactiveParaStyle,
          isActive ? activeUiStyle : inactiveUiStyle,
        );
      }
      final numWidth = lineNumPara.longestLine;

      canvas.drawParagraph(
        lineNumPara,
        Offset(
          offset.dx + (_gutterWidth - numWidth) / 2,
          _screenY(offset, contentTop) + (_lineHeight - lineNumPara.height) / 2,
        ),
      );

      final foldRange = _getFoldRangeAtLine(i);
      if (foldRange != null && foldRange.endIndex > foldRange.startIndex) {
        final isInsideFoldedParent = _isLineFolded(i);

        if (!isInsideFoldedParent) {
          final iconColor =
              editorTheme['root']?.color ??
              (isActive ? activeLineColor : inactiveLineColor);

          _drawFoldIcon(
            canvas,
            offset,
            foldRange.isFolded,
            iconColor,
            _foldIconSize,
            contentTop,
          );
        }
      }
    }
    return deferred;
  }

  ui.Paragraph _buildLineNumberParagraph(
    String text,
    ui.ParagraphStyle paragraphStyle,
    ui.TextStyle textStyle,
  ) {
    final builder = ui.ParagraphBuilder(paragraphStyle)
      ..pushStyle(textStyle)
      ..addText(text);
    final p = builder.build();
    p.layout(const ui.ParagraphConstraints(width: double.infinity));
    return p;
  }

  void _drawFoldIcon(
    Canvas canvas,
    Offset offset,
    bool folded,
    Color color,
    double size,
    double contentTop,
  ) {
    final center = Offset(
      offset.dx + _gutterWidth - _foldIconStripWidth / 2,
      _screenY(offset, contentTop) + _lineHeight / 2,
    );
    final reach = size * 0.22;
    final path = folded
        ? (Path()
            ..moveTo(center.dx - reach / 2, center.dy - reach)
            ..lineTo(center.dx + reach / 2, center.dy)
            ..lineTo(center.dx - reach / 2, center.dy + reach))
        : (Path()
            ..moveTo(center.dx - reach, center.dy - reach / 2)
            ..lineTo(center.dx, center.dy + reach / 2)
            ..lineTo(center.dx + reach, center.dy - reach / 2));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawIndentGuides(
    Canvas canvas,
    Offset offset,
    int firstVisibleLine,
    int lastVisibleLine,
    Color textColor,
  ) {
    final viewHeight = vscrollController.position.viewportDimension;
    final caretLine = controller.getLineAtOffset(
      controller.selection.extentOffset,
    );
    final guides = [..._viewportGuides(firstVisibleLine, lastVisibleLine)];
    for (
      var line = max(0, firstVisibleLine - 500);
      line <= lastVisibleLine && line < controller.lineCount;
      line++
    ) {
      final fold = _foldRanges[line];
      if (fold == null || guides.any((guide) => guide.startLine == line)) {
        continue;
      }
      final guide = _guideOf(
        line,
        fold.endIndex + 1,
        _measureLeadingIndentColumns(_lineText(line)),
        firstVisibleLine,
      );
      if (guide != null) guides.add(guide);
    }

    var selected = -1;
    for (final (index, guide) in guides.indexed) {
      if (caretLine < guide.startLine || caretLine >= guide.endLine) continue;
      if (selected < 0 ||
          guide.endLine - guide.startLine <
              guides[selected].endLine - guides[selected].startLine) {
        selected = index;
      }
    }

    for (final (index, guide) in guides.indexed) {
      final top = _screenY(offset, _lineTop(guide.startLine + 1));
      final bottom = _screenY(offset, _lineTop(guide.endLine));
      if (bottom < 0 || top > viewHeight) continue;

      final x = _screenX(offset, guide.x);
      if (x < offset.dx + _gutterWidth || x > offset.dx + size.width) continue;

      final isSelected = index == selected;
      canvas.drawLine(
        Offset(x, top.clamp(0.0, viewHeight)),
        Offset(x, bottom.clamp(0.0, viewHeight)),
        Paint()
          ..color = isSelected ? textColor : textColor.withAlpha(100)
          ..strokeWidth = isSelected ? 1.0 : 0.5
          ..style = PaintingStyle.stroke,
      );
    }
  }

  List<_Guide> _viewportGuides(int firstVisibleLine, int lastVisibleLine) {
    final version = controller.contentVersion;
    final cached = _viewportGuidesCache;
    if (cached != null &&
        cached.version == version &&
        cached.first == firstVisibleLine &&
        cached.last == lastVisibleLine) {
      return cached.guides;
    }
    final guides = [
      for (final block in guidesComputeViewport(
        rope: controller.rope.core,
        firstVisible: BigInt.from(firstVisibleLine),
        lastVisible: BigInt.from(lastVisibleLine),
        tabSize: BigInt.from(CodeForgeController.tabSize),
      ))
        ?_guideOf(
          block.startLine,
          block.endLine,
          block.leadingSpaces,
          firstVisibleLine,
        ),
    ];
    _viewportGuidesCache = (
      version: version,
      first: firstVisibleLine,
      last: lastVisibleLine,
      guides: guides,
    );
    return guides;
  }

  _Guide? _guideOf(int line, int endLine, int columns, int firstVisibleLine) {
    if (endLine <= line) return null;
    final text = _lineText(line);
    final trimmed = text.trimRight();
    final opensBracket =
        trimmed.endsWith('{') || trimmed.endsWith('(') || trimmed.endsWith('[');
    final end = max(opensBracket ? endLine - 1 : endLine, line + 2);
    if (end < firstVisibleLine) return null;
    return (startLine: line, endLine: end, x: _guideX(line, text, columns));
  }

  // Typing reaches [text] before the rope [columns] were counted in, so a
  // guide stays where it was until both agree.
  double _guideX(int line, String text, int columns) {
    if (line == controller.bufferLineIndex) {
      for (final guide in _viewportGuidesCache?.guides ?? const <_Guide>[]) {
        if (guide.startLine == line) return guide.x;
      }
    }
    return _indentWidth(text, columns);
  }

  double _indentWidth(String text, int columns) {
    var end = 0, seen = 0;
    for (; seen < columns && end < text.length; end++) {
      final unit = text.codeUnitAt(end);
      if (unit != 0x20 && unit != 0x09) break;
      seen += unit == 0x20
          ? 1
          : CodeForgeController.tabSize - seen % CodeForgeController.tabSize;
    }
    if (end == 0) return 0;
    final indent = text.substring(0, end);
    return _indentWidthCache[indent] ??= _plainParagraph(indent)
        .maxIntrinsicWidth;
  }
}

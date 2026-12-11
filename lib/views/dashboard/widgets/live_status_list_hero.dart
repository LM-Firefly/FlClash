import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_card.dart';

typedef LiveStatusListRow = ({String text, String detail});

class LiveStatusListHero extends StatelessWidget {
  const LiveStatusListHero({
    super.key,
    required this.count,
    required this.rowOf,
    required this.glyph,
    required this.glyphColor,
    required this.scope,
  });

  static const _shown = 3;
  static const _rowHeight = 36.0;
  static const _inset = 8.0;
  static const _gap = 6.0;
  static const _detailWidth = 96.0;
  static const _outerCorner = liveStatusHeroCorner - _inset;
  static const _innerCorner = 11.0;

  final int count;

  final LiveStatusListRow Function(int index) rowOf;

  final Glyph glyph;

  final Color glyphColor;

  final LiveStatusCardScope scope;

  static ShapeBorder _rowShape(int index, int last) => AppShape.vertical(
    top: index == 0 ? _outerCorner : _innerCorner,
    bottom: index == last ? _outerCorner : _innerCorner,
  );

  Widget _glyph() => GlyphIcon(glyph, size: 18, fill: 1, color: glyphColor);

  Widget _summary(BuildContext context, Color fill, TextStyle detailStyle) {
    final shown = [for (var i = 0; i < math.min(count, _shown); i++) rowOf(i)];
    final last = shown.length - 1;
    return Padding(
      padding: const EdgeInsets.all(_inset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          for (final (i, item) in shown.indexed)
            DecoratedBox(
              decoration: ShapeDecoration(
                color: fill,
                shape: _rowShape(i, last),
              ),
              child: SizedBox(
                height: _rowHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    spacing: 10,
                    children: [
                      _glyph(),
                      Expanded(
                        child: Text(
                          item.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.subheadline.of(context),
                        ),
                      ),
                      if (item.detail.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: _detailWidth,
                          ),
                          child: Text(
                            item.detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _list(
    BuildContext context,
    ScrollController scroll,
    Color fill,
    TextStyle detailStyle,
  ) {
    final last = count - 1;
    Widget row(int i) {
      final item = rowOf(i);
      return DecoratedBox(
        decoration: ShapeDecoration(color: fill, shape: _rowShape(i, last)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _rowHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                _glyph(),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        item.text,
                        style: AppTextStyle.subheadline.of(context),
                      ),
                      if (item.detail.isNotEmpty)
                        Text(item.detail, style: detailStyle),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final shortest = _inset * 2 + count * (_rowHeight + _gap) - _gap;
    if (shortest < liveStatusMaxCardHeight) {
      return SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.all(_inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: _gap,
          children: [for (var i = 0; i < count; i++) row(i)],
        ),
      );
    }
    return _KnownHeight(
      height: shortest,
      child: PrismListView(
        controller: scroll,
        padding: const EdgeInsets.all(_inset),
        itemCount: count,
        gap: _gap,
        estimatedItemExtent: _rowHeight,
        itemBuilder: (_, i) => row(i),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final fill = SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme);
    final detailStyle = AppTextStyle.caption1
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);
    final summary = _summary(context, fill, detailStyle);
    final scroll = scope.listScroll;
    if (scroll == null) return summary;
    final list = _list(context, scroll, fill, detailStyle);
    return AnimatedBuilder(
      animation: scope.expansion,
      builder: (context, _) {
        final t = scope.expansion.value;
        return Stack(
          children: [
            IgnorePointer(
              child: Opacity(opacity: 1 - t, child: summary),
            ),
            Opacity(opacity: t, child: list),
          ],
        );
      },
    );
  }
}

/// Gives a card that measures its content a height the rows are sure to
/// reach, instead of building every row to measure it.
class _KnownHeight extends SingleChildRenderObjectWidget {
  const _KnownHeight({required this.height, super.child});

  final double height;

  @override
  _RenderKnownHeight createRenderObject(BuildContext context) =>
      _RenderKnownHeight(height);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderKnownHeight renderObject,
  ) {
    renderObject.height = height;
  }
}

class _RenderKnownHeight extends RenderProxyBox {
  _RenderKnownHeight(this._height);

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) => _height;

  @override
  double computeMaxIntrinsicHeight(double width) => _height;
}

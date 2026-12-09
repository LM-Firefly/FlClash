import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_card.dart';

final class WarningsStatus extends LiveStatus {
  const WarningsStatus(this.items, {super.preview});

  final List<ConfigWarning> items;

  @override
  bool get expands => true;

  @override
  String? pillNumber(int count) => count > 1 ? '$count' : '${items.length}';

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.warningFill,
      content: colorScheme.onWarningFill,
      label: context.appLocalizations.configWarnings,
      glyph: const GlyphIcon(AppGlyphs.warning, fill: 1),
    );
  }

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return (
      tint: colorScheme.warningContainer,
      hero: _WarningsHero(
        items: items,
        expansion: scope.expansion,
        scroll: scope.listScroll,
      ),
      title: appLocalizations.configWarnings,
      body: appLocalizations.configWarningsCount(items.length),
      action: (
        label: scope.listOpen
            ? appLocalizations.showLess
            : appLocalizations.viewAll,
        onPressed: scope.effect(scope.toggleList),
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      ask: null,
    );
  }
}

List<LiveStatus> watchConfigWarningStatuses(
  WidgetRef ref, {
  required bool separateCore,
}) {
  final warnings = ref.watch(liveConfigWarningsProvider);
  return [if (warnings.isNotEmpty) WarningsStatus(warnings)];
}

const configWarningStatusPreviews = <LiveStatus>[
  WarningsStatus([
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'proxies[12]',
      message: "relay-1: proxy type 'easytier' is not supported by this core",
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'proxy-groups.Streaming',
      message:
          'every member is unsupported, connections through this group are refused',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'rules[48]',
      message: 'rule script [pick] not found, so the rule never matches',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'tun.exclude-uid-range',
      message:
          'key is not supported by this core and is ignored, so the TUN captures other traffic than the profile says',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'dns.nameserver[0]',
      message:
          'dns.nameserver[0] is ignored: easytier DNS is not supported by this core',
    ),
  ], preview: 'warnings'),
];

class _WarningsHero extends StatelessWidget {
  const _WarningsHero({
    required this.items,
    required this.expansion,
    required this.scroll,
  });

  static const _shown = 3;
  static const _rowHeight = 36.0;
  static const _inset = 8.0;
  static const _gap = 6.0;
  static const _pathWidth = 96.0;
  static const _outerCorner = liveStatusHeroCorner - _inset;
  static const _innerCorner = 11.0;

  final List<ConfigWarning> items;

  final Animation<double> expansion;

  final ScrollController? scroll;

  static ShapeBorder _rowShape(int index, int last) => AppShape.vertical(
    top: index == 0 ? _outerCorner : _innerCorner,
    bottom: index == last ? _outerCorner : _innerCorner,
  );

  Widget _summary(BuildContext context, Color fill, TextStyle pathStyle) {
    final colorScheme = context.colorScheme;
    final shown = items.take(_shown).toList();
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
                      GlyphIcon(
                        AppGlyphs.warning,
                        size: 18,
                        fill: 1,
                        color: colorScheme.warning,
                      ),
                      Expanded(
                        child: Text(
                          item.message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.subheadline.of(context),
                        ),
                      ),
                      if (item.path.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: _pathWidth,
                          ),
                          child: Text(
                            item.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: pathStyle,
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
    TextStyle pathStyle,
  ) {
    final colorScheme = context.colorScheme;
    final last = items.length - 1;
    Widget row(int i) {
      final item = items[i];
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
                GlyphIcon(
                  AppGlyphs.warning,
                  size: 18,
                  fill: 1,
                  color: colorScheme.warning,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        item.message,
                        style: AppTextStyle.subheadline.of(context),
                      ),
                      if (item.path.isNotEmpty)
                        Text(item.path, style: pathStyle),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final shortest = _inset * 2 + items.length * (_rowHeight + _gap) - _gap;
    if (shortest < liveStatusMaxCardHeight) {
      return SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.all(_inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: _gap,
          children: [for (var i = 0; i < items.length; i++) row(i)],
        ),
      );
    }
    return _KnownHeight(
      height: shortest,
      child: PrismListView(
        controller: scroll,
        padding: const EdgeInsets.all(_inset),
        itemCount: items.length,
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
    final pathStyle = AppTextStyle.caption1
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);
    final summary = _summary(context, fill, pathStyle);
    final scroll = this.scroll;
    if (scroll == null) return summary;
    final list = _list(context, scroll, fill, pathStyle);
    return AnimatedBuilder(
      animation: expansion,
      builder: (context, _) {
        final t = expansion.value;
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

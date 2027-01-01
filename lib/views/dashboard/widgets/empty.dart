import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/shapes/shapes.dart' show MaterialShapes;

import 'card.dart';

/// Stands in for the list of a large desktop card: what is missing, then why.
class DashboardEmptyPanel extends StatelessWidget {
  const DashboardEmptyPanel({
    super.key,
    required this.glyph,
    required this.title,
    this.reason,
  });

  static const _badgeSize = 48.0;
  static const _minHeightWithBadge = 116.0;

  final Glyph glyph;
  final String title;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final minHeight =
        _minHeightWithBadge * DashboardDensityScope.scaleOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (constraints.maxHeight >= minHeight) ...[
                  ShapeBadge(
                    shape: MaterialShapes.cookie9Sided,
                    color: DashboardColors.of(context).tone,
                    size: _badgeSize,
                    child: GlyphIcon(
                      glyph,
                      size: 22,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.rowTitle(context),
                ),
                if (reason case final reason?) ...[
                  const SizedBox(height: 2),
                  Text(
                    reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardText.label(context),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands where a card's figure would when it could not be read.
class DashboardRetryBadge extends StatelessWidget {
  const DashboardRetryBadge({
    super.key,
    required this.size,
    required this.onPressed,
  });

  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final label = context.appLocalizations.retry;
    return Tooltip(
      message: label,
      child: Semantics(
        container: true,
        button: true,
        label: label,
        child: FocusRing(
          shape: AppShape.circle,
          standsOff: true,
          fill: colorScheme.primary,
          child: PressRegion(
            onTap: onPressed,
            child: ElasticPress(
              child: ShapeBadge(
                shape: MaterialShapes.cookie9Sided,
                color: colorScheme.primary,
                size: size,
                child: GlyphIcon(
                  AppGlyphs.refresh,
                  size: size * 0.46,
                  color: colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

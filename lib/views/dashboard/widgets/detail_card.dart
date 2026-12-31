import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:flutter/widgets.dart';

import 'card.dart';

DashboardCard dashboardDetailCard(
  BuildContext context, {
  required Glyph glyph,
  required String title,
  required VoidCallback onTap,
  required double desktopGap,
  double desktopTrailingGap = 8,
  bool scalesDown = false,
  List<Widget> leading = const [],
  required Widget child,
}) {
  final density = DashboardDensityScope.of(context);
  final desktop = density.isDesktop;
  final padding = dashboardCardPadding(density);
  final height =
      DashboardCardHeader.height * DashboardDensityScope.scaleOf(context);
  final headerHeight = math.max(height, DashboardIconButton.size);
  final extra = desktop ? (headerHeight - height) / 2 : 0.0;
  final body = Padding(padding: padding.copyWith(top: 0), child: child);
  final header = DashboardCardHeader(
    glyph: glyph,
    title: title,
    leading: leading,
    scalesDown: scalesDown,
    trailingGap: desktop ? desktopTrailingGap : 8,
    chevron: !desktop,
    trailing: [
      if (desktop)
        DashboardIconButton(
          glyph: AppGlyphs.chevronForward,
          tooltip: context.appLocalizations.details(title),
          onPressed: onTap,
        ),
    ],
  );
  return DashboardCard(
    semanticLabel: title,
    onTap: onTap,
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: desktop ? MainAxisSize.max : MainAxisSize.min,
      spacing: desktop ? desktopGap - extra : 12,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: padding.left,
            top: padding.top - extra,
            end: desktop ? padding.right - 8 : padding.right,
          ),
          child: desktop
              ? SizedBox(height: headerHeight, child: header)
              : header,
        ),
        if (desktop) Expanded(child: body) else body,
      ],
    ),
  );
}

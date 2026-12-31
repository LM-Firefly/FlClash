import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'current_outbound_exit.dart';

/// What either content of the status card lays out by, so that both stand
/// equally tall.
typedef StatusMetrics = ({
  EdgeInsetsDirectional padding,
  double gap,
  double heroTop,
  double cellGap,
  double badgeSize,
  AppTextStyle ip,
  AppTextStyle figure,
});

StatusMetrics statusMetricsOf(DashboardDensity density) => switch (density) {
  DashboardDensity.standard => (
    padding: const EdgeInsetsDirectional.fromSTEB(22, 20, 0, 20),
    gap: 16,
    heroTop: 10,
    cellGap: 28,
    badgeSize: 48,
    ip: AppTextStyle.title1,
    figure: AppTextStyle.largeTitle,
  ),
  DashboardDensity.compact => (
    padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 0, 16),
    gap: 16,
    heroTop: 8,
    cellGap: 22,
    badgeSize: 40,
    ip: AppTextStyle.title2,
    figure: AppTextStyle.title1,
  ),
  DashboardDensity.mobile => (
    padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 0, 18),
    gap: 10,
    heroTop: 12,
    cellGap: 24,
    badgeSize: 48,
    ip: AppTextStyle.title2,
    figure: AppTextStyle.largeTitle,
  ),
};

/// The status card's column, whose footer sits on its foot on the desktop.
/// [inset] is how far the footer's own surfaces reach past their text.
class StatusColumn extends StatelessWidget {
  const StatusColumn({
    super.key,
    required this.header,
    required this.hero,
    required this.footer,
    this.inset = EdgeInsets.zero,
  });

  final Widget header;
  final Widget hero;
  final Widget footer;
  final EdgeInsets inset;

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final metrics = statusMetricsOf(density);
    final text = EdgeInsetsDirectional.only(start: inset.left);
    return Padding(
      padding: metrics.padding.subtract(
        EdgeInsetsDirectional.only(start: inset.left, bottom: inset.bottom),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: text, child: header),
          SizedBox(height: metrics.heroTop),
          Padding(padding: text, child: hero),
          if (density.isDesktop)
            const Spacer()
          else
            SizedBox(height: 16 - inset.top),
          footer,
        ],
      ),
    );
  }
}

/// A figure as tall as the exit's address, which it stands in for.
class StatusFigure extends StatelessWidget {
  const StatusFigure({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    return SizedBox(
      height: outboundExitHeight(
        context,
        ip: statusMetricsOf(density).ip,
        large: !density.isDesktop,
      ),
      child: Align(alignment: AlignmentDirectional.centerStart, child: child),
    );
  }
}

const _statusCellGap = 2.0;

/// A label over a value, as either content ends in.
class StatusCell extends StatelessWidget {
  const StatusCell({super.key, required this.label, required this.value});

  static TextStyle valueStyle(BuildContext context) =>
      AppTextStyle.subheadline.of(context, emphasized: true);

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _statusCellGap,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.label(context),
        ),
        value,
      ],
    );
  }
}

/// How tall a [StatusCell] stands.
double statusCellHeight(BuildContext context) =>
    (AppTextStyle.caption1.leading + AppTextStyle.subheadline.leading) *
        DashboardDensityScope.scaleOf(context) +
    _statusCellGap;

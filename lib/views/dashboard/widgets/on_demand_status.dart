import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'card.dart';
import 'status_metrics.dart';

/// What the network decided of the run, in place of what the run would show,
/// and as tall.
class OnDemandStatusContent extends StatelessWidget {
  const OnDemandStatusContent({
    super.key,
    required this.network,
    required this.suspended,
  });

  final String? network;
  final bool suspended;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final metrics = statusMetricsOf(DashboardDensityScope.of(context));
    // Its system takes the exception back only as the app is next opened.
    final outlivesNetwork = system.isIOS;
    return StatusColumn(
      header: DashboardCardHeader(
        glyph: AppGlyphs.status,
        title: appLocalizations.status,
      ),
      hero: StatusFigure(
        child: DashboardFitText(
          suspended ? appLocalizations.suspended : appLocalizations.running,
          style: DashboardText.figure(context, metrics.figure),
        ),
      ),
      footer: SizedBox(
        height: statusCellHeight(context),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            [
              suspended
                  ? appLocalizations.onDemand
                  : outlivesNetwork
                  ? appLocalizations.resumedOnce
                  : appLocalizations.resumedUntilLeave,
              ?network,
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

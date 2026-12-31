import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/usage/usage.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:prism_ui/shapes/shapes.dart' show MaterialShapes;

import 'card.dart';
import 'detail_card.dart';
import 'empty.dart';

class UsageTodayCard extends ConsumerStatefulWidget {
  const UsageTodayCard({super.key});

  @override
  ConsumerState<UsageTodayCard> createState() => _UsageTodayCardState();
}

class _UsageTodayCardState extends ConsumerState<UsageTodayCard>
    with WidgetsBindingObserver, ActivePollingMixin<UsageTodayCard> {
  static const _bodyHeight = 66.0;

  var _today = currentDay();

  @override
  Duration get pollInterval => const Duration(minutes: 1);

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final today = currentDay();
    if (today != _today) {
      setState(() => _today = today);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final recording = ref.watch(
      appSettingProvider.select((state) => state.trafficStatistics),
    );
    final density = DashboardDensityScope.of(context);
    return dashboardDetailCard(
      context,
      glyph: AppGlyphs.dataUsage,
      title: l.trafficUsage,
      leading: [
        if (recording &&
            ref.watch(
              usageRecentProvider(_today).select((state) => state.hasError),
            ))
          DashboardChip(label: l.readFailed, tone: DashboardChipTone.error),
      ],
      onTap: () => showUsageSheet(context),
      scalesDown: density.isDesktop,
      desktopGap: density.isCompact ? 6 : 8,
      child: density.isDesktop
          ? (recording ? _Recent(today: _today) : const _CellOff())
          : SizedBox(
              height: _bodyHeight * DashboardDensityScope.scaleOf(context),
              child: recording ? _Recent(today: _today) : const _Off(),
            ),
    );
  }
}

class _Off extends ConsumerWidget {
  const _Off();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return Row(
      spacing: 16,
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.disabled,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.title2
                    .of(context, emphasized: true)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
              Text(
                l.usageNotRecording,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DashboardText.label(context),
              ),
            ],
          ),
        ),
        // The button fills one level above the surface it stands on.
        SurfaceScope(
          level: SurfaceLevel.card,
          child: TonalButton(
            label: l.turnOn,
            onPressed: () => turnOnUsage(ref),
          ),
        ),
      ],
    );
  }
}

/// The grid's cell is too narrow for the notice beside its button.
class _CellOff extends ConsumerWidget {
  const _CellOff();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.disabled,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.title2
              .of(context, emphasized: true)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        Text(
          l.usageNotRecording,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.label(context),
        ),
        const Spacer(),
        SurfaceScope(
          level: SurfaceLevel.card,
          child: TonalButton(
            label: l.turnOn,
            onPressed: () => turnOnUsage(ref),
          ),
        ),
      ],
    );
  }
}

class _Recent extends ConsumerStatefulWidget {
  const _Recent({required this.today});

  final DateTime today;

  @override
  ConsumerState<_Recent> createState() => _RecentState();
}

class _RecentState extends ConsumerState<_Recent> {
  @override
  void initState() {
    super.initState();
    // No design library is imported to load these.
    unawaited(initializeDateFormatting());
  }

  @override
  Widget build(BuildContext context) {
    final recent = usageRecentProvider(widget.today);
    final state = ref.watch(recent);
    final days = state.hasError ? null : state.value;
    final density = DashboardDensityScope.of(context);
    final retrySize = density.isCompact ? 44.0 : 52.0;
    final retry = state.hasError
        ? DashboardRetryBadge(
            size: retrySize,
            onPressed: () => ref.invalidate(recent),
          )
        : null;
    if (density.isDesktop) {
      if (retry != null) {
        return Stack(
          alignment: Alignment.center,
          children: [
            const Positioned.fill(top: 6, child: _CellBars(days: null)),
            ShapeBadge(
              shape: MaterialShapes.cookie9Sided,
              color: DashboardColors.of(context).card,
              size: retrySize + 12,
            ),
            retry,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: density.isCompact ? 12 : 16,
        children: [
          if (days == null)
            const _TotalSkeleton(style: AppTextStyle.title2)
          else
            _Total(sum: days.last),
          Expanded(child: _CellBars(days: days)),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Expanded(
          child: retry != null
              ? Align(alignment: AlignmentDirectional.centerStart, child: retry)
              : days == null
              ? const _TotalSkeleton(style: AppTextStyle.display)
              : _MobileTotal(sum: days.last),
        ),
        _Bars(today: widget.today, days: days),
      ],
    );
  }
}

class _TotalSkeleton extends StatelessWidget {
  const _TotalSkeleton({required this.style});

  final AppTextStyle style;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.topStart,
      heightFactor: 1,
      child: SkeletonText(
        width: 72,
        style: DashboardText.figure(context, style),
      ),
    );
  }
}

/// Stands for a week that is not known, each day drawn at full height.
final _unknownWeek = List.filled(7, const UsageSum());

class _MobileTotal extends StatelessWidget {
  const _MobileTotal({required this.sum});

  final UsageSum sum;

  @override
  Widget build(BuildContext context) {
    final total = sum.total.traffic;
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            TextSpan(
              text: total.value,
              style: DashboardText.figure(context, AppTextStyle.display),
              children: [
                TextSpan(
                  text: ' ${total.unit}',
                  style: DashboardText.unit(context),
                ),
              ],
            ),
            maxLines: 1,
          ),
        ),
        const _TodayTag(),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.sum});

  final UsageSum sum;

  @override
  Widget build(BuildContext context) {
    final total = sum.total.traffic;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 6,
        children: [
          Text.rich(
            TextSpan(
              text: total.value,
              style: DashboardText.figure(context, AppTextStyle.title2),
              children: [
                TextSpan(
                  text: ' ${total.unit}',
                  style: DashboardText.unit(context, AppTextStyle.footnote),
                ),
              ],
            ),
            maxLines: 1,
          ),
          const _TodayTag(),
        ],
      ),
    );
  }
}

class _TodayTag extends StatelessWidget {
  const _TodayTag();

  static const verticalPadding = 2.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: verticalPadding,
      ),
      decoration: ShapeDecoration(color: colors.tone, shape: AppShape.full),
      child: Text(
        context.appLocalizations.usageToday,
        maxLines: 1,
        softWrap: false,
        style: AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// The week along the foot of a grid cell, each day as wide as the cell
/// leaves it and without a label the cell has no row for.
class _CellBars extends StatelessWidget {
  const _CellBars({required this.days});

  static const _spacing = 6.0;
  static const _maxBarWidth = 28.0;

  final List<UsageSum>? days;

  @override
  Widget build(BuildContext context) {
    final known = this.days;
    final days = known ?? _unknownWeek;
    final peak = days.fold(0, (value, day) => math.max(value, day.total));
    final proxy = context.colorScheme.primary;
    final colors = DashboardColors.of(context);
    final direct = colors.series2;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: _spacing,
        children: [
          for (final day in days)
            Expanded(
              child: UsageBar(
                sum: day,
                peak: peak,
                height: constraints.maxHeight,
                maxWidth: _maxBarWidth,
                proxy: proxy,
                direct: direct,
                emptyHeight: known == null ? constraints.maxHeight : 3,
                emptyColor: known == null ? colors.tone : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.today, required this.days});

  static const _width = 12.0;
  static const _spacing = 6.0;
  static const _labelGap = 5.0;

  final DateTime today;
  final List<UsageSum>? days;

  @override
  Widget build(BuildContext context) {
    final known = this.days;
    final days = known ?? _unknownWeek;
    final peak = days.fold(0, (value, day) => math.max(value, day.total));
    final locale = Localizations.localeOf(context).toString();
    final weekday = DateFormat('ccccc', locale);
    final scale = DashboardDensityScope.scaleOf(context);
    final colorScheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final direct = colors.series2;
    final labelHeight =
        AppTextStyle.caption2.leading * scale + _TodayTag.verticalPadding * 2;
    final style = AppTextStyle.caption2
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);
    return LayoutBuilder(
      builder: (context, constraints) {
        final barHeight = math.max(
          0.0,
          constraints.maxHeight - _labelGap - labelHeight,
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: _spacing,
          children: [
            for (final (index, day) in days.indexed)
              SizedBox(
                width: _width,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: _labelGap,
                  children: [
                    UsageBar(
                      sum: day,
                      peak: peak,
                      height: barHeight,
                      maxWidth: _width,
                      proxy: colorScheme.primary,
                      direct: direct,
                      emptyHeight: known == null ? barHeight : 3,
                      emptyColor: known == null ? colors.tone : null,
                    ),
                    SizedBox(
                      height: labelHeight,
                      child: Center(
                        child: OverflowBox(
                          minWidth: 0,
                          maxWidth: _width + _spacing,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: index == days.length - 1
                                ? Text(
                                    context.appLocalizations.usageTodayNarrow,
                                    style: AppTextStyle.caption2.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  )
                                : Text(
                                    weekday.format(
                                      DateTime(
                                        today.year,
                                        today.month,
                                        today.day - (days.length - 1 - index),
                                      ),
                                    ),
                                    style: style,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

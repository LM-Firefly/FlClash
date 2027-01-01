import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'usage_all.dart';
import 'usage_detail.dart';
import 'usage_summary.dart';
import 'usage_table.dart';

typedef _Shown = ({
  UsageRange range,
  int? selected,
  int from,
  int to,
  List<UsageSum> bars,
  List<(UsageDimension, UsageTop)> tops,
});

void showUsageSheet(BuildContext context) {
  showNestedSheet<void>(context, builder: (_) => const UsageView());
}

void turnOnUsage(WidgetRef ref) {
  ref
      .read(appSettingProvider.notifier)
      .update((state) => state.copyWith(trafficStatistics: true));
}

class UsageView extends ConsumerStatefulWidget {
  const UsageView({super.key});

  @override
  ConsumerState<UsageView> createState() => _UsageViewState();
}

class _UsageViewState extends ConsumerState<UsageView>
    with WidgetsBindingObserver, ActivePollingMixin<UsageView> {
  static const _columnsFrom = 840.0;
  static const _periodsWidth = 300.0;

  late final ScrollController _controller;
  late var _period = ref.read(appSettingProvider).usagePeriod;
  var _offset = 0;
  var _today = currentDay();
  int? _selected;
  _Shown? _shown;

  @override
  Duration get pollInterval => const Duration(minutes: 1);

  // Only on showing the page: what starts the Core takes each minute after.
  @override
  void didStartPolling() {
    unawaited(ref.read(usageActionProvider.notifier).collect());
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final today = currentDay();
    if (today != _today) {
      setState(() {
        _today = today;
        _selected = null;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // No design library is imported to load these.
    unawaited(initializeDateFormatting());
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _show(UsagePeriod period, int offset) {
    setState(() {
      _period = period;
      _offset = offset;
      _selected = null;
    });
  }

  /// The last period read in full, so a switch never empties the page.
  (_Shown?, bool failed) _read({required bool mobile}) {
    final range = UsageRange(_period, _offset, _today);
    // An hour has only its total stored, so the rankings stay on its day.
    final day = _period == UsagePeriod.day || _selected == null
        ? null
        : usageDay(range.dateOfBar(_selected!));
    final from = day ?? range.from;
    final to = day ?? range.to;
    final bars = ref.watch(usageBarsProvider(range));
    final tops = [
      if (mobile)
        for (final dimension in ref.watch(usageDimensionsProvider))
          (dimension, ref.watch(usageTopProvider(dimension, from, to))),
    ];
    if ([
      bars,
      for (final (_, top) in tops) top,
    ].any((read) => read.hasError && !read.hasValue)) {
      return (null, true);
    }
    if (bars.value case final bars? when tops.every((top) => top.$2.hasValue)) {
      _shown = (
        range: range,
        selected: _selected,
        from: from,
        to: to,
        bars: bars,
        tops: [
          for (final (dimension, top) in tops) (dimension, top.requireValue),
        ],
      );
    }
    return (_shown, false);
  }

  (String? note, String scope) _scopeOf(_Shown shown) {
    final _Shown(:range, :selected) = shown;
    final title = usageRangeTitle(context, range);
    if (selected == null) {
      return (null, title);
    }
    if (range.period == UsagePeriod.day) {
      final note = context.appLocalizations.usageAllDay(title);
      return (note, note);
    }
    return (null, usageBarName(context, range, selected));
  }

  List<Widget> _overview(
    _Shown shown, {
    required bool recording,
    required bool wide,
  }) {
    final l = context.appLocalizations;
    final _Shown(:range, :selected, :bars) = shown;
    final periods = SegmentedControl<UsagePeriod>(
      segments: [
        (UsagePeriod.day, l.usageDay),
        (UsagePeriod.week, l.usageWeek),
        (UsagePeriod.month, l.usageMonth),
      ],
      value: _period,
      onChanged: (period) {
        _show(period, 0);
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(usagePeriod: period));
      },
    );
    return [
      if (!recording) ...const [_OffNotice(), SizedBox(height: 12)],
      if (wide)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(width: _periodsWidth, child: periods),
        )
      else
        periods,
      const SizedBox(height: 12),
      UsageSummary(
        range: range,
        bars: bars,
        selected: selected,
        wide: wide,
        onSelect: (index) {
          if (range == UsageRange(_period, _offset, _today)) {
            setState(() => _selected = index);
          }
        },
        onOlder: () => _show(_period, _offset + 1),
        onNewer: _offset == 0 ? null : () => _show(_period, _offset - 1),
      ),
    ];
  }

  Widget _buildList(
    _Shown shown,
    List<Widget> overview,
    EdgeInsets padding,
    ScrollCacheExtent? cacheExtent,
  ) {
    final (note, scope) = _scopeOf(shown);
    return ListView(
      key: usageStoreKey,
      controller: _controller,
      scrollCacheExtent: cacheExtent,
      padding: padding,
      children: [
        ...overview,
        for (final (dimension, top) in shown.tops)
          _Ranking(
            dimension: dimension,
            top: top,
            note: note,
            scope: scope,
            range: shown.range,
            from: shown.from,
            to: shown.to,
          ),
      ],
    );
  }

  Widget _buildTable(
    _Shown shown,
    List<Widget> overview,
    EdgeInsets padding,
    ScrollCacheExtent? cacheExtent,
    double width,
  ) {
    final (_, scope) = _scopeOf(shown);
    return CustomScrollView(
      key: usageStoreKey,
      controller: _controller,
      scrollCacheExtent: cacheExtent,
      slivers: [
        // Rows would show between the app bar and the table's pinned header.
        PinnedHeaderSliver(
          child: ColoredBox(
            color: SurfaceLevel.page.colorOf(context.colorScheme),
            child: SizedBox(height: padding.top),
          ),
        ),
        SliverPadding(
          padding: padding.copyWith(top: 0),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: overview,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.only(top: 16),
                sliver: UsageTable(
                  width: width - padding.horizontal,
                  scope: scope,
                  range: shown.range,
                  from: shown.from,
                  to: shown.to,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final mobile = ref.watch(isMobileViewProvider);
    final (shown, failed) = _read(mobile: mobile);
    final recording = ref.watch(
      appSettingProvider.select((state) => state.trafficStatistics),
    );
    final history = recording ? null : ref.watch(usageRecordedProvider);
    final recorded = history == null || history.hasError ? true : history.value;
    final loading = recorded == null || (recorded && shown == null && !failed);
    return Scaffold(
      title: l.trafficUsage,
      isLoading: loading,
      body: loading
          ? const SizedBox.expand()
          : !recorded
          ? NullStatus(
              label: l.usageOff,
              description: l.usageOffDesc,
              illustration: NullStatusIllustration.usage,
              action: TonalButton(
                size: TonalButtonSize.bar,
                label: l.turnOn,
                onPressed: () => turnOnUsage(ref),
              ),
            )
          : failed
          ? NullStatus(
              label: l.readFailed,
              illustration: NullStatusIllustration.error,
              action: TonalButton(
                size: TonalButtonSize.bar,
                label: l.retry,
                onPressed: () {
                  ref.invalidate(usageBarsProvider);
                  ref.invalidate(usageTopProvider);
                },
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final overview = _overview(
                  shown!,
                  recording: recording,
                  wide: constraints.maxWidth >= _columnsFrom,
                );
                final padding = context.listInsets.page(
                  top: context.contentTopPadding,
                  bottom: 20 + context.bottomInset,
                );
                return ArrivalCacheExtentBuilder(
                  builder: (cacheExtent) => mobile
                      ? _buildList(shown, overview, padding, cacheExtent)
                      : _buildTable(
                          shown,
                          overview,
                          padding,
                          cacheExtent,
                          constraints.maxWidth,
                        ),
                );
              },
            ),
    );
  }
}

class _OffNotice extends ConsumerWidget {
  const _OffNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return generateGroup([
      DecorationListItem(
        title: Text(l.usageOff),
        subtitle: Text(l.usageOffNotice),
        trailing: TonalButton(
          label: l.turnOn,
          onPressed: () => turnOnUsage(ref),
        ),
      ),
    ]);
  }
}

class _Ranking extends StatelessWidget {
  const _Ranking({
    required this.dimension,
    required this.top,
    required this.note,
    required this.scope,
    required this.range,
    required this.from,
    required this.to,
  });

  final UsageDimension dimension;
  final UsageTop top;
  final String? note;
  final String scope;
  final UsageRange range;
  final int from;
  final int to;

  @override
  Widget build(BuildContext context) {
    final rows = top.rows;
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    final largest = usageLargest(rows);
    final note = this.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListHeader(
          title: usageDimensionTitle(context, dimension),
          trailing: note == null
              ? null
              : Text(note, style: context.listCaptionStyle),
        ),
        generateGroup([
          for (final row in rows)
            MemoBuilder(
              inputs: [dimension, row, largest, scope, range, from, to],
              builder: (context) => UsageRankRow(
                dimension: dimension,
                rank: row,
                largest: largest,
                onTap: () => showUsageDetail(
                  context,
                  dimension: dimension,
                  name: row.name,
                  scope: scope,
                  range: range,
                  from: from,
                  to: to,
                ),
              ),
            ),
          if (top.count > rows.length) _buildAll(context),
        ]),
      ],
    );
  }

  Widget _buildAll(BuildContext context) {
    final l = context.appLocalizations;
    return DecorationListItem(
      title: Text(switch (dimension) {
        UsageDimension.app => l.usageAllApps,
        UsageDimension.domain || UsageDimension.host => l.usageAllDomains,
        UsageDimension.node => l.usageAllNodes,
      }),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text('${top.count}', style: context.listValueStyle.toTabular),
          GlyphIcon(
            AppGlyphs.chevronForward,
            size: 16,
            color: context.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
      onPressed: () => BaseNavigator.push(
        context,
        UsageAllView(
          dimension: dimension,
          scope: scope,
          range: range,
          from: from,
          to: to,
        ),
      ),
    );
  }
}

int usageLargest(List<UsageRank> rows) =>
    rows.fold(1, (value, row) => value > row.total ? value : row.total);

String usageItemName(
  BuildContext context,
  WidgetRef ref,
  UsageDimension dimension,
  String name,
) {
  return usageShownName(
    context.appLocalizations,
    dimension,
    name,
    label: dimension == UsageDimension.app && name.isNotEmpty
        ? ref.watch(appLabelProvider(name)).value
        : null,
  );
}

/// The names folded together have no one item to open.
bool usageIsFolded(UsageDimension dimension, String name) =>
    name.isEmpty && dimension != UsageDimension.app;

class UsageRankRow extends ConsumerWidget {
  const UsageRankRow({
    super.key,
    required this.dimension,
    required this.rank,
    required this.largest,
    this.onTap,
  });

  final UsageDimension dimension;
  final UsageRank rank;
  final int largest;
  final VoidCallback? onTap;

  static const _verticalPadding = 11.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = rank.total;
    final name = usageItemName(context, ref, dimension, rank.name);
    final folded = usageIsFolded(dimension, rank.name);
    final mark = dimension == UsageDimension.app
        ? UsageAppMark(name: rank.name, shown: name)
        : null;
    return DecorationListItem(
      minVerticalPadding: _verticalPadding,
      leading: mark,
      onPressed: folded ? null : onTap,
      title: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: folded
                  ? TextStyle(color: context.colorScheme.onSurfaceVariant)
                  : null,
            ),
          ),
          Text(
            dashboardTraffic(total),
            style: context.listValueStyle.toTabular,
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: UsageShareBar(total / largest),
      ),
    );
  }
}

class UsageShareBar extends StatelessWidget {
  const UsageShareBar(this.share, {super.key});

  final double share;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: AppRadius.full,
      child: SizedBox(
        height: 4,
        child: ColoredBox(
          color: SurfaceLevel.inset.colorOf(context.colorScheme),
          child: FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: share.clamp(0.02, 1),
            child: ColoredBox(color: context.colorScheme.primary),
          ),
        ),
      ),
    );
  }
}

class UsageAppMark extends StatelessWidget implements ListLeadingSpace {
  const UsageAppMark({
    super.key,
    required this.name,
    required this.shown,
    this.size = 40,
  });

  final String name;
  final String shown;
  final double size;

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      ListLeadingFit.ink(appIconMarginOf(size));

  @override
  Widget build(BuildContext context) {
    return OwnPackageIcon(
      packageName: name,
      size: size,
      builder: (context, icon) => SizedBox.square(
        dimension: size,
        child:
            icon ??
            Center(
              child: InsetWell(
                size: appIconBodyOf(size),
                label: shown.characters.first.toUpperCase(),
                style: AppTextStyle.body.of(context, emphasized: true),
              ),
            ),
      ),
    );
  }
}

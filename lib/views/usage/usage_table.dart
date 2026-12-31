import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'usage.dart';
import 'usage_detail.dart';

const _midWidth = 560.0;
const _wideWidth = 760.0;
const _inset = 12.0;
const _tabHeight = 36.0;
const _headerHeight = 32.0;
const _rowHeight = 40.0;
const _statusHeight = 4 * _rowHeight;
const RecordSort _largestFirst = (columnId: 'total', descending: true);

typedef _Listed = ({
  UsageDimension dimension,
  String scope,
  UsageRange range,
  int from,
  int to,
  int total,
  UsageAll all,
});

/// The rankings of [from] to [to] as one card of slivers, [width] wide.
class UsageTable extends ConsumerStatefulWidget {
  const UsageTable({
    super.key,
    required this.width,
    required this.scope,
    required this.range,
    required this.from,
    required this.to,
  });

  final double width;
  final String scope;
  final UsageRange range;
  final int from;
  final int to;

  @override
  ConsumerState<UsageTable> createState() => _UsageTableState();
}

class _UsageTableState extends ConsumerState<UsageTable>
    with TableColumnWidthsMixin<UsageTable> {
  UsageDimension? _picked;
  RecordSort _sort = _largestFirst;
  Map<UsageDimension, int>? _counts;
  _Listed? _listed;

  @override
  String get tableId => 'usage';

  /// The last list read, so that a new sort or period never empties
  /// the table.
  Object? _read(UsageDimension dimension, double width) {
    final (:from, :to, :scope, :range) = (
      from: widget.from,
      to: widget.to,
      scope: widget.scope,
      range: widget.range,
    );
    final sort = _sortIn(_columns(context, dimension, 0, width));
    final all = ref.watch(
      usageAllProvider(
        dimension,
        from,
        to,
        '',
        order: switch (sort.columnId) {
          'share' => UsageOrder.total,
          final id => UsageOrder.values.byName(id),
        },
        ascending: !sort.descending,
      ),
    );
    final total = ref.watch(usageTotalProvider(from, to));
    final error = all.error ?? total.error;
    if (error != null) {
      _listed = null;
    } else if ((all.value, total.value) case (final all?, final total?)) {
      _listed = (
        dimension: dimension,
        scope: scope,
        range: range,
        from: from,
        to: to,
        total: total.total,
        all: all,
      );
    }
    return error;
  }

  /// A column that is not shown would sort the rows with nothing to tell so.
  RecordSort _sortIn(List<RecordColumn<UsageRank>> columns) =>
      columns.any((column) => column.id == _sort.columnId)
      ? _sort
      : _largestFirst;

  void _retry() {
    ref.invalidate(usageNamesProvider);
    ref.invalidate(usageTotalProvider);
    ref.invalidate(usageCountsProvider);
  }

  Widget _buildBar(
    BuildContext context,
    List<UsageDimension> dimensions,
    UsageDimension dimension,
  ) {
    final read = ref.watch(usageCountsProvider(widget.from, widget.to));
    final counts = _counts = read.value ?? _counts;
    if (counts == null && !read.hasError) {
      return const SizedBox(height: _tabHeight);
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: ConnectedButtonGroup(
        children: [
          for (final item in dimensions)
            ConnectedButton(
              selected: item == dimension,
              first: item == dimensions.first,
              last: item == dimensions.last,
              outer: _tabHeight / 2,
              inner: AppCorner.sm,
              background: DashboardColors.of(context).tone,
              semanticLabel: usageDimensionTitle(context, item),
              onTap: () => setState(() => _picked = item),
              builder: (foreground) => ConnectedButtonLabel(
                label: usageDimensionTitle(context, item),
                count: switch (counts?[item]) {
                  null => null,
                  final count => ConnectedButtonCount(dashboardCount(count)),
                },
                height: _tabHeight,
                foreground: foreground,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatus(BuildContext context, String text, {Widget? action}) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: _statusHeight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            Text(text, style: DashboardText.label(context)),
            ?action,
          ],
        ),
      ),
    );
  }

  List<Widget> _buildList(BuildContext context, _Listed listed, double width) {
    final l = context.appLocalizations;
    final (:dimension, :scope, :range, :from, :to, :total, :all) = listed;
    final columns = _columns(context, dimension, total, width);
    final sort = _sortIn(columns);
    layOutColumns([for (final column in columns) column.layout], width);
    final card = SurfaceLevel.card.colorOf(context.colorScheme);
    final fill = ShapeDecoration(
      color: SurfaceLevel.block.colorOf(context.colorScheme),
      shape: AppShape.all(DashboardCorner.tableHeader),
    );
    return [
      PinnedHeaderSliver(
        child: ColoredBox(
          color: card,
          child: Padding(
            padding: const EdgeInsets.only(top: _inset, bottom: 2),
            child: RecordTableHeader<UsageRank>(
              columns: columns,
              widths: columnWidths,
              height: _headerHeight,
              fill: fill,
              sort: sort,
              onSort: (column) =>
                  () => setState(
                    () => _sort = nextRecordSort(sort, column) ?? _largestFirst,
                  ),
              onResize: resizeColumn,
              onResizeEnd: saveColumnWidths,
              onReset: resetColumnWidths,
            ),
          ),
        ),
      ),
      SliverPrismList(
        itemCount: all.rows.length,
        itemExtent: _rowHeight,
        itemBuilder: (_, index) {
          final row = all.rows[index];
          return MemoBuilder(
            inputs: [
              row,
              index.isOdd,
              dimension,
              total,
              scope,
              range,
              from,
              to,
              for (final column in columns) column.id,
            ],
            builder: (context) => PressSurface(
              fill: index.isOdd ? fill.color! : Colors.transparent,
              shape: AppShape.all(DashboardCorner.tableHeader),
              childFills: true,
              onPressed: usageIsFolded(dimension, row.name)
                  ? null
                  : () => showUsageDetail(
                      context,
                      dimension: dimension,
                      name: row.name,
                      scope: scope,
                      range: range,
                      from: from,
                      to: to,
                    ),
              child: RecordTableCells<UsageRank>(
                columns: columns,
                widths: columnWidths,
                height: _rowHeight,
                item: row,
              ),
            ),
          );
        },
      ),
      if (all.more)
        SliverToBoxAdapter(
          child: ListFooter(text: l.usageFirstShown(usageAllLimit), last: true),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final width = widget.width - 2 * _inset;
    final dimensions = ref.watch(usageDimensionsProvider);
    final dimension = _picked ?? dimensions.first;
    final error = _read(dimension, width);
    final listed = _listed;
    return SurfaceScope(
      level: SurfaceLevel.card,
      child: DecoratedSliver(
        decoration: ShapeDecoration(
          color: SurfaceLevel.card.colorOf(context.colorScheme),
          shape: AppShape.all(AppCorner.listGroup),
        ),
        sliver: SliverPadding(
          padding: const EdgeInsets.all(_inset),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: _buildBar(context, dimensions, dimension),
              ),
              if (error != null)
                _buildStatus(
                  context,
                  l.readFailed,
                  action: TonalButton(label: l.retry, onPressed: _retry),
                )
              else if (listed == null)
                const SliverToBoxAdapter(child: SizedBox(height: _statusHeight))
              else if (listed.all.rows.isEmpty)
                _buildStatus(context, l.noData)
              else
                ..._buildList(context, listed, width),
            ],
          ),
        ),
      ),
    );
  }
}

List<RecordColumn<UsageRank>> _columns(
  BuildContext context,
  UsageDimension dimension,
  int total,
  double width,
) {
  final l = context.appLocalizations;
  final mid = width >= _midWidth;
  // A node carries only one of the two.
  final split = width >= _wideWidth && dimension != UsageDimension.node;
  RecordColumn<UsageRank> number(
    String id,
    String label,
    int Function(UsageRank rank) of,
  ) => RecordColumn(
    TableColumn(id, label, width: mid ? 88 : 80, end: true),
    cell: (_, rank) {
      final bytes = of(rank);
      return RecordNumber(dashboardTraffic(bytes), muted: bytes == 0);
    },
    descendingFirst: true,
  );
  return [
    RecordColumn(
      TableColumn('name', l.name, flex: 1),
      cell: (_, rank) => _Name(dimension: dimension, name: rank.name),
    ),
    RecordColumn(
      TableColumn('share', l.usageRatio, width: mid ? 150 : 104),
      cell: (_, rank) => _Share(part: rank.total, total: total),
      descendingFirst: true,
    ),
    if (split) ...[
      number('proxy', l.usageProxy, (rank) => rank.proxy),
      number('direct', l.direct, (rank) => rank.direct),
    ],
    if (mid) ...[
      number('down', l.download, (rank) => rank.down),
      number('up', l.upload, (rank) => rank.up),
    ],
    number('total', l.total, (rank) => rank.total),
  ];
}

class _Name extends ConsumerWidget {
  const _Name({required this.dimension, required this.name});

  final UsageDimension dimension;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = usageItemName(context, ref, dimension, name);
    final style = AppTextStyle.footnote
        .of(context, emphasized: true)
        .copyWith(
          color: usageIsFolded(dimension, name)
              ? context.colorScheme.onSurfaceVariant
              : null,
        );
    if (dimension == UsageDimension.node) {
      return EmojiText(
        shown,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final text = TooltipText(
      text: Text(
        shown,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    if (dimension != UsageDimension.app) {
      return text;
    }
    return Row(
      spacing: 6,
      children: [
        UsageAppMark(name: name, shown: shown, size: 26),
        Flexible(child: text),
      ],
    );
  }
}

class _Share extends StatelessWidget {
  const _Share({required this.part, required this.total});

  final int part;
  final int total;

  @override
  Widget build(BuildContext context) {
    final share = total == 0 ? 0.0 : part / total;
    final small = part > 0 && share < 0.005;
    return Row(
      spacing: 8,
      children: [
        Expanded(child: UsageShareBar(share)),
        SizedBox(
          width: 36,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: RecordNumber(small ? '<1%' : share.percentText),
          ),
        ),
      ],
    );
  }
}

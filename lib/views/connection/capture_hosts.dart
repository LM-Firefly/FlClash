import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'capture_stats.dart';

class HostFilter<T extends Object> {
  const HostFilter(this.controller, this.field);

  final ConditionFilterController<T, Enum> controller;
  final RecordField<T> field;

  RecordCondition<T>? _match(String host) => controller.conditions
      .where(
        (c) =>
            c.field == field &&
            !c.excludes &&
            c.match == ConditionMatch.equals &&
            c.value.toLowerCase() == host,
      )
      .firstOrNull;

  bool selected(String host) => _match(host) != null;

  void toggle(String host) {
    final match = _match(host);
    if (match != null) {
      controller.removeCondition(match);
    } else {
      controller.onlyCondition(
        RecordCondition<T>(field, host, match: ConditionMatch.equals),
      );
    }
  }
}

class CaptureHosts extends StatefulWidget {
  const CaptureHosts({
    super.key,
    required this.filter,
    required this.recent,
    required this.top,
    this.topHeight,
    this.onPicked,
  });
  final HostFilter filter;
  final RecentConnections recent;
  final Widget top;

  /// Null scrolls [top] and the whole table as one, with nothing pinned.
  final double? topHeight;
  final VoidCallback? onPicked;

  @override
  State<CaptureHosts> createState() => _CaptureHostsState();
}

class _CaptureHostsState extends State<CaptureHosts> {
  var _byTraffic = false;
  double get _inset =>
      dashboardCardPadding(DashboardDensityScope.of(context)).left;
  late final _scroll = sheetScrollController(context);
  late List<HostTraffic> _hosts = widget.recent.ranked(byTraffic: _byTraffic);

  @override
  void didUpdateWidget(CaptureHosts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recent != widget.recent) {
      _hosts = widget.recent.ranked(byTraffic: _byTraffic);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _sort(
    BuildContext context,
    String label,
    bool traffic,
    double? tableTop,
  ) {
    return ConnectedButton(
      selected: _byTraffic == traffic,
      first: !traffic,
      last: traffic,
      outer: DashboardCorner.tab,
      inner: AppCorner.sm,
      background: DashboardColors.of(context).tone,
      semanticLabel: label,
      onTap: () {
        if (traffic == _byTraffic) return;
        setState(() {
          _byTraffic = traffic;
          _hosts = widget.recent.ranked(byTraffic: traffic);
        });
        if (tableTop != null && _scroll.hasClients) {
          final offset = _scroll.offset;
          _scroll.jumpTo(offset.clamp(0.0, tableTop));
        }
      },
      builder: (color) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          child: Text(
            label,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: color),
          ),
        ),
      ),
    );
  }

  Widget _heading(
    BuildContext context,
    List<TableColumn> columns,
    List<double> widths,
    double scale,
    double? tableTop,
  ) {
    final l = context.appLocalizations;
    return Padding(
      padding: EdgeInsets.fromLTRB(_inset, 16, _inset, 4),
      child: Column(
        spacing: 10,
        children: [
          SizedBox(
            height: 30 * scale,
            child: DashboardCappedRow(
              start: DashboardCardHeader(
                glyph: AppGlyphs.dns,
                title: l.captureHosts,
              ),
              end: ConnectedButtonGroup(
                children: [
                  _sort(context, l.captureByCount, false, tableTop),
                  _sort(context, l.captureByTraffic, true, tableTop),
                ],
              ),
            ),
          ),
          DashboardBlock(
            radius: DashboardCorner.tableHeader,
            child: TableCells(
              columns: columns,
              widths: AlwaysStoppedAnimation(widths),
              height: 30 * scale,
              inset: 8,
              cells: [
                for (final column in columns)
                  DashboardFitText(
                    column.label,
                    style: DashboardText.cardTitle(context),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    List<TableColumn> columns,
    List<double> widths,
    double rowHeight,
  ) {
    final l = context.appLocalizations;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: _inset),
      sliver: _hosts.isEmpty
          ? SliverToBoxAdapter(
              child: SizedBox(
                height: 3 * rowHeight,
                child: Center(
                  child: Text(l.noData, style: DashboardText.label(context)),
                ),
              ),
            )
          : SliverPrismList(
              itemCount: _hosts.length,
              itemExtent: rowHeight,
              itemBuilder: (context, index) {
                final item = _hosts[index];
                return ListenableBuilder(
                  listenable: widget.filter.controller,
                  builder: (context, _) {
                    final selected = widget.filter.selected(item.host);
                    return MemoBuilder(
                      inputs: [
                        item.host,
                        item.bytes,
                        item.count,
                        item.exit,
                        item.handshakeMs,
                        item.decrypted,
                        selected,
                        widget.filter.controller,
                        rowHeight,
                        ...widths,
                      ],
                      builder: (context) => _HostRow(
                        item,
                        widget.filter,
                        widget.onPicked,
                        selected,
                        index.isOdd,
                        columns,
                        widths,
                        rowHeight,
                      ),
                    );
                  },
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final scale = DashboardDensityScope.scaleOf(context);
    final density = DashboardDensityScope.of(context);
    final rowHeight = (density.isDesktop ? 38 : 44) * scale;
    final colors = DashboardColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final topHeight = widget.topHeight;
        final margin = topHeight == null ? context.listInsets.margin : 0.0;
        final width = box.maxWidth - 2 * (margin + _inset);
        final showTime = width / scale >= 510;
        final showExit = width / scale >= 390;
        final columns = [
          TableColumn('host', l.host, flex: 2),
          if (showExit) TableColumn('exit', l.outboundExit, flex: 1),
          TableColumn('count', l.captureCount, width: 64 * scale, end: true),
          TableColumn('traffic', l.traffic, width: 88 * scale, end: true),
          if (showTime)
            TableColumn('time', l.handshake, width: 82 * scale, end: true),
        ];
        final widths = tableColumnWidths(columns, width);
        final short =
            topHeight == null ||
            box.maxHeight < topHeight + 42 + 60 * scale + 3 * rowHeight;
        final heading = _heading(
          context,
          columns,
          widths,
          scale,
          short ? topHeight : 0,
        );
        final body = _body(context, columns, widths, rowHeight);
        if (short) {
          final corner = dashboardCardRadius(density);
          final slivers = [
            SliverToBoxAdapter(child: widget.top),
            DecoratedSliver(
              decoration: ShapeDecoration(
                shape: AppShape.all(corner),
                color: colors.card,
                shadows: DashboardShadows.e1(context),
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (topHeight == null)
                    SliverToBoxAdapter(child: heading)
                  else
                    PinnedHeaderSliver(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: colors.card,
                          shape: AppShape.top(corner),
                        ),
                        child: heading,
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.only(
                      bottom:
                          12 +
                          (_hosts.isEmpty
                              ? 0
                              : (3 - _hosts.length).clamp(0, 3) * rowHeight),
                    ),
                    sliver: body,
                  ),
                ],
              ),
            ),
          ];
          return CustomScrollView(
            controller: _scroll,
            clipBehavior: Clip.hardEdge,
            slivers: [
              if (topHeight != null)
                ...slivers
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    context.contentTopPadding,
                    margin,
                    16 + context.bottomInset,
                  ),
                  sliver: SliverMainAxisGroup(slivers: slivers),
                ),
            ],
          );
        }
        return Column(
          children: [
            widget.top,
            Expanded(
              child: DashboardCard(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  children: [
                    heading,
                    Expanded(
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [body],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HostRow extends StatelessWidget {
  const _HostRow(
    this.item,
    this.filter,
    this.onPicked,
    this.selected,
    this.odd,
    this.columns,
    this.widths,
    this.rowHeight,
  );
  final HostTraffic item;
  final HostFilter filter;
  final VoidCallback? onPicked;
  final bool selected;
  final bool odd;
  final List<TableColumn> columns;
  final List<double> widths;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final scale = DashboardDensityScope.scaleOf(context);
    final colors = DashboardColors.of(context);
    final host = item.host;
    return PressSurface(
      selected: selected,
      fill: odd ? colors.tone : Colors.transparent,
      shape: AppShape.all(DashboardCorner.tableHeader),
      childFills: true,
      onPressed: () {
        filter.toggle(host);
        onPicked?.call();
      },
      child: DefaultTextStyle(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.footnote.of(context).toTabular,
        child: TableCells(
          columns: columns,
          widths: AlwaysStoppedAnimation(widths),
          height: rowHeight,
          inset: 8,
          cells: [
            Row(
              spacing: 7,
              children: [
                if (widths.first > 140)
                  ExcludeSemantics(
                    child: InsetWell(
                      size: 22,
                      label: host.characters.first.toUpperCase(),
                      style: AppTextStyle.caption1.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                Flexible(
                  child: TooltipText(
                    text: Text(
                      host,
                      style: AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(
                            color: selected
                                ? context.colorScheme.primary
                                : null,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (item.decrypted && widths.first / scale > 220)
                  DashboardBlock(
                    radius: AppCorner.xs,
                    color: colors.tone2,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    child: Text('MITM', style: DashboardText.label(context)),
                  ),
              ],
            ),
            if (columns.any((column) => column.id == 'exit'))
              TooltipText(
                text: Text(
                  switch (item.exit) {
                    null => l.captureMixed,
                    '' => '—',
                    final exit => exit,
                  },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Text(dashboardCount(item.count)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(dashboardTraffic(item.bytes)),
            ),
            if (columns.last.id == 'time')
              Text(switch (item.handshakeMs) {
                null => '—',
                final ms => httpMillisText(ms),
              }, style: DashboardText.label(context)),
          ],
        ),
      ),
    );
  }
}

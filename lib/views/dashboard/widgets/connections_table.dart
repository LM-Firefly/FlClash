import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/connection/connection_poller.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'dashboard_feed.dart';
import 'empty.dart';
import 'throttled_count.dart';

export 'dashboard_feed.dart';

/// Enough to fill the tallest card several times over; the full feed is a
/// tap away.
const _maxFeedRows = 100;
const _midTableWidth = 620.0;
const _wideTableWidth = 880.0;
const _tableGap = 12.0;
const _headerHeight = 32.0;
const _minRows = 3;

double _tabHeightOf(DashboardDensity density) => density.isCompact ? 32 : 36;

double _rowHeightOf(DashboardDensity density) => density.isCompact ? 32 : 34;

/// Keeps the pill tabs concentric with the card's corners.
double _tabInsetOf(DashboardDensity density) =>
    dashboardCardRadius(density) - _tabHeightOf(density) / 2;

double connectionsTableTop(DashboardDensity density, double scale) =>
    _tabInsetOf(density) + _tabHeightOf(density) * scale + _tableGap;

/// Where the rows start, below the tables' own head.
double connectionsTableBodyTop(DashboardDensity density, double scale) =>
    connectionsTableTop(density, scale) + _headerHeight * scale;

/// The grid gives the tables a row once they can show their head and a few
/// connections; shorter, it shows the summary cards.
double connectionsTableMinHeight(DashboardDensity density, double scale) =>
    connectionsTableBodyTop(density, scale) +
    _rowHeightOf(density) * _minRows * scale;

/// Polls the live connections while the dashboard is shown: the whole list
/// while its table is open, only the count otherwise.
mixin ConnectionsPolling<T extends ConsumerStatefulWidget>
    on
        ConsumerState<T>,
        WidgetsBindingObserver,
        ActivePollingMixin<T>,
        RouteMotionHoldMixin<T> {
  late final connectionCount = ValueNotifier(openConnections);
  List<TrackerInfo> connections = const [];
  var tcpCount = 0;
  var udpCount = 0;

  bool get pollsConnections;

  bool get _connected => ref.read(coreStatusProvider) == CoreStatus.connected;

  int get openConnections =>
      _connected ? ref.read(connectionBookProvider).count : 0;

  @override
  Duration get pollInterval => Duration(seconds: pollsConnections ? 1 : 2);

  @override
  void dispose() {
    connectionCount.dispose();
    super.dispose();
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    updateWhenRouteSettled(() {
      if (isCurrent()) {
        _poll();
      }
    });
  }

  void _poll() {
    connectionCount.value = openConnections;
    if (!_connected) {
      if (connections.isEmpty) return;
      setState(() {
        connections = const [];
        tcpCount = 0;
        udpCount = 0;
      });
      return;
    }
    if (pollsConnections) {
      pollConnections(ref);
      final snapshot = ref.read(requestsProvider).activeSnapshot();
      if (snapshot.active.isNotEmpty || connections.isNotEmpty) {
        setState(() {
          connections = snapshot.active;
          tcpCount = snapshot.tcpCount;
          udpCount = snapshot.udpCount;
        });
      }
    }
  }
}

class ConnectionsTableCard extends ConsumerStatefulWidget {
  const ConnectionsTableCard({super.key});

  @override
  ConsumerState<ConnectionsTableCard> createState() =>
      _ConnectionsTableCardState();
}

class _ConnectionsTableCardState extends ConsumerState<ConnectionsTableCard>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<ConnectionsTableCard>,
        RouteMotionHoldMixin<ConnectionsTableCard>,
        LivePageMixin<ConnectionsTableCard>,
        ConnectionsPolling<ConnectionsTableCard>,
        ConnectionCountersMixin<ConnectionsTableCard> {
  var _feed = DashboardFeed.connections;
  List<TrackerInfo> _requests = const [];
  List<TrackerInfo>? _allRequests;
  List<DnsQuery> _queries = const [];
  Object? _taken;

  @override
  bool get pollsConnections => _feed == DashboardFeed.connections;

  @override
  bool get showsConnectionTraffic => _feed != DashboardFeed.dns;

  @override
  void initState() {
    super.initState();
    takeLatest();
    ref.listenManual(
      requestsProvider,
      (_, _) => _feedChanged(DashboardFeed.requests),
    );
    ref.listenManual(
      dnsQueriesProvider,
      (_, _) => _feedChanged(DashboardFeed.dns),
    );
  }

  void _feedChanged(DashboardFeed feed) {
    if (feed == _feed) live.changed();
  }

  @override
  void takeLatest() {
    final source = switch (_feed) {
      DashboardFeed.requests => ref.read(requestsProvider),
      DashboardFeed.dns => ref.read(dnsQueriesProvider),
      DashboardFeed.connections => null,
    };
    // Rows rebuild for a new list, even one of the same items.
    if (identical(source, _taken)) return;
    _taken = source;
    switch (source) {
      case final ConnectionLog log:
        _requests = log.recentReversed(_maxFeedRows);
        _allRequests = null;
      case final FixedList<DnsQuery> queries:
        _queries = queries.list.reversed.toList();
    }
  }

  List<TrackerInfo> _allRequestItems() =>
      _allRequests ??= ref.read(requestsProvider).list.reversed.toList();

  void _select(DashboardFeed feed) {
    if (feed == _feed) return;
    setState(() {
      _feed = feed;
      connections = const [];
      _requests = const [];
      _allRequests = null;
      _queries = const [];
      takeLatest();
    });
    syncConnectionCounters();
    if (feed == DashboardFeed.connections) {
      stopPolling();
      startPolling();
    }
  }

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final scale = DashboardDensityScope.scaleOf(context);
    final rowHeight = _rowHeightOf(density) * scale;
    final appLocalizations = context.appLocalizations;
    final headerHeight = _tabHeightOf(density) * scale;
    final tabInset = _tabInsetOf(density);
    final cellStart = dashboardCardPadding(density).left - recordCellInset;
    Widget segment(DashboardFeed feed, Widget count) => ConnectedButton(
      selected: _feed == feed,
      first: feed == DashboardFeed.values.first,
      last: feed == DashboardFeed.values.last,
      outer: headerHeight / 2,
      inner: 8,
      background: DashboardColors.of(context).tone,
      semanticLabel: feed.label,
      onTap: () => _select(feed),
      builder: (foreground) => ConnectedButtonLabel(
        label: feed.label,
        count: count,
        height: headerHeight,
        foreground: foreground,
      ),
    );
    return DashboardCard(
      semanticLabel: appLocalizations.liveConnections,
      padding: EdgeInsets.fromLTRB(cellStart, tabInset, cellStart, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: headerHeight,
            padding: EdgeInsets.symmetric(horizontal: tabInset - cellStart),
            child: LayoutBuilder(
              builder: (context, constraints) => DashboardCappedRow(
                share: 0.45,
                start: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: ConnectedButtonGroup(
                    children: [
                      segment(
                        DashboardFeed.connections,
                        ValueListenableBuilder(
                          valueListenable: connectionCount,
                          builder: (context, count, _) =>
                              ConnectedButtonCount(dashboardCount(count)),
                        ),
                      ),
                      segment(
                        DashboardFeed.requests,
                        ThrottledCount(
                          provider: requestCountProvider,
                          builder: (_, count) =>
                              ConnectedButtonCount(dashboardCount(count)),
                        ),
                      ),
                      segment(
                        DashboardFeed.dns,
                        ThrottledCount(
                          provider: dnsQueryCountProvider,
                          builder: (_, count) =>
                              ConnectedButtonCount(dashboardCount(count)),
                        ),
                      ),
                    ],
                  ),
                ),
                end: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (_feed == DashboardFeed.connections &&
                        connections.isNotEmpty &&
                        constraints.maxWidth >= _midTableWidth) ...[
                      DashboardChip(
                        label: 'TCP $tcpCount',
                        tone: DashboardChipTone.idle,
                      ),
                      DashboardChip(
                        label: 'UDP $udpCount',
                        tone: DashboardChipTone.idle,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: _tableGap),
          Expanded(
            child: switch (_feed) {
              DashboardFeed.connections => _Table<TrackerInfo>(
                feed: DashboardFeed.connections,
                items: connections,
                rowHeight: rowHeight,
                columnsOf: (width) => _connectionColumns(context, width),
              ),
              DashboardFeed.requests => _Table<TrackerInfo>(
                feed: DashboardFeed.requests,
                items: _requests,
                allItems: _allRequestItems,
                rowHeight: rowHeight,
                columnsOf: (_) => _requestColumns(context),
              ),
              DashboardFeed.dns => _Table<DnsQuery>(
                feed: DashboardFeed.dns,
                items: _queries,
                rowHeight: rowHeight,
                columnsOf: (_) => _dnsColumns(context),
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _Table<T> extends ConsumerStatefulWidget {
  _Table({
    required this.feed,
    required this.items,
    this.allItems,
    required this.rowHeight,
    required this.columnsOf,
  }) : super(key: ValueKey(feed));

  final DashboardFeed feed;
  final List<T> items;
  final List<T> Function()? allItems;
  final double rowHeight;
  final List<RecordColumn<T>> Function(double width) columnsOf;

  @override
  ConsumerState<_Table<T>> createState() => _TableState<T>();
}

class _TableState<T> extends ConsumerState<_Table<T>>
    with TableColumnWidthsMixin<_Table<T>> {
  final _sorter = RecordSorter<T>();
  RecordSort? _sort;

  @override
  String get tableId => 'dashboard.${widget.feed.name}';

  @override
  Widget build(BuildContext context) {
    final rowHeight = widget.rowHeight;
    final appLocalizations = context.appLocalizations;
    final isStart = ref.watch(isStartProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = widget.columnsOf(constraints.maxWidth);
        final layouts = [for (final column in columns) column.layout];
        layOutColumns(layouts, constraints.maxWidth);
        final source = _sort == null ? null : widget.allItems?.call();
        final sorted = _sorter.sort(source ?? widget.items, columns, _sort);
        final items = sorted.length > _maxFeedRows
            ? sorted.sublist(0, _maxFeedRows)
            : sorted;
        final headerHeight =
            _headerHeight * DashboardDensityScope.scaleOf(context);
        final overflows =
            items.length * rowHeight + 2 > constraints.maxHeight - headerHeight;
        final fill = ShapeDecoration(
          color: DashboardColors.of(context).tone,
          shape: AppShape.all(DashboardCorner.tableHeader),
        );
        final body = PrismListView(
          padding: const EdgeInsets.only(top: 2),
          itemExtent: rowHeight,
          itemCount: items.length,
          itemBuilder: (_, index) => MemoBuilder(
            inputs: [
              widget.items,
              appLocalizations,
              _sort,
              index,
              rowHeight,
              for (final column in layouts) column.id,
            ],
            builder: (context) {
              final item = items[index];
              final cells = RecordTableCells<T>(
                columns: columns,
                widths: columnWidths,
                height: rowHeight,
                item: item,
              );
              return index.isOdd
                  ? DecoratedBox(decoration: fill, child: cells)
                  : cells;
            },
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RecordTableHeader<T>(
              columns: columns,
              widths: columnWidths,
              height: headerHeight,
              fill: fill,
              sort: _sort,
              onSort: (column) => column.sortKey == null
                  ? null
                  : () => setState(() => _sort = nextRecordSort(_sort, column)),
              onResize: resizeColumn,
              onResizeEnd: saveColumnWidths,
              onReset: resetColumnWidths,
            ),
            Expanded(
              child: items.isEmpty
                  ? DashboardEmptyPanel(
                      glyph: widget.feed.glyph,
                      title: appLocalizations.nullTip(widget.feed.itemsLabel),
                      reason: isStart ? null : appLocalizations.shownAfterStart,
                    )
                  : overflows
                  ? DashboardFadeOut(child: body)
                  : body,
            ),
          ],
        );
      },
    );
  }
}

TextStyle _muted(BuildContext context) =>
    TextStyle(color: context.colorScheme.onSurfaceVariant);

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: _muted(context));
  }
}

class _Source extends StatelessWidget {
  const _Source(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final letter = name.characters.firstOrNull ?? '?';
    return Row(
      spacing: 8,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: ShapeDecoration(
            color: DashboardColors.of(context).tone2,
            shape: AppShape.all(7),
          ),
          child: Center(
            child: Text(
              letter,
              style: AppTextStyle.caption2
                  .of(context, emphasized: true)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        Flexible(
          child: Text(
            name.isEmpty ? '—' : name,
            style: AppTextStyle.footnote.of(context, emphasized: true),
          ),
        ),
      ],
    );
  }
}

class _Exit extends StatelessWidget {
  const _Exit(this.info);

  final TrackerInfo info;

  @override
  Widget build(BuildContext context) {
    final exit = info.chains.firstOrNull ?? '';
    return EmojiText(
      exit.isEmpty ? '—' : exit,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: RuleTarget.builtinTargets.contains(exit) ? _muted(context) : null,
    );
  }
}

String _timeOf(DateTime time) => time.showTime;

String _ruleKey(TrackerInfo info) =>
    '${info.rule} ${info.rulePayload}'.toLowerCase();

String _exitKey(TrackerInfo info) =>
    (info.chains.firstOrNull ?? '').toLowerCase();

List<RecordColumn<TrackerInfo>> _connectionColumns(
  BuildContext context,
  double width,
) {
  final appLocalizations = context.appLocalizations;
  final mid = width >= _midTableWidth;
  final wide = width >= _wideTableWidth;
  return [
    RecordColumn(
      TableColumn('source', appLocalizations.source, width: wide ? 160 : 140),
      cell: (_, info) => _Source(info.metadata.process),
      sortKey: (info) => info.metadata.process.toLowerCase(),
    ),
    RecordColumn(
      TableColumn('target', appLocalizations.target, flex: wide ? 1.3 : 1),
      cell: (_, info) => TrackerTargetText(info),
      sortKey: (info) => info.title.toLowerCase(),
    ),
    if (mid)
      RecordColumn(
        TableColumn(
          'protocol',
          appLocalizations.protocol,
          width: wide ? 52 : 46,
        ),
        cell: (_, info) => _Muted(info.metadata.network.toUpperCase()),
        sortKey: (info) => info.metadata.network.toLowerCase(),
      ),
    if (wide)
      RecordColumn(
        TableColumn('rule', appLocalizations.rule, flex: 1),
        cell: (_, info) => TrackerRuleText(info),
        sortKey: _ruleKey,
      ),
    RecordColumn(
      TableColumn(
        'exit',
        appLocalizations.outboundExit,
        width: wide ? 120 : 100,
      ),
      cell: (_, info) => _Exit(info),
      sortKey: _exitKey,
    ),
    RecordColumn(
      TableColumn(
        'download',
        appLocalizations.download,
        width: wide ? 80 : 70,
        end: true,
      ),
      cell: (_, info) => RecordNumber(dashboardTraffic(info.download)),
      sortKey: (info) => info.download,
      descendingFirst: true,
    ),
    RecordColumn(
      TableColumn(
        'upload',
        appLocalizations.upload,
        width: wide ? 80 : 70,
        end: true,
      ),
      cell: (_, info) => RecordNumber(dashboardTraffic(info.upload)),
      sortKey: (info) => info.upload,
      descendingFirst: true,
    ),
    if (mid)
      RecordColumn(
        TableColumn(
          'duration',
          appLocalizations.duration,
          width: wide ? 72 : 64,
          end: true,
        ),
        cell: (_, info) => RecordNumber(
          trackerDurationText(DateTime.now().difference(info.start)),
          muted: true,
        ),
        sortKey: (info) => -info.start.microsecondsSinceEpoch,
        descendingFirst: true,
      ),
  ];
}

List<RecordColumn<TrackerInfo>> _requestColumns(BuildContext context) {
  final appLocalizations = context.appLocalizations;
  return [
    RecordColumn(
      TableColumn('time', appLocalizations.time, width: 76),
      cell: (_, info) => RecordNumber(_timeOf(info.start), muted: true),
      sortKey: (info) => info.start,
      descendingFirst: true,
    ),
    RecordColumn(
      TableColumn('source', appLocalizations.source, width: 140),
      cell: (_, info) => _Source(info.metadata.process),
      sortKey: (info) => info.metadata.process.toLowerCase(),
    ),
    RecordColumn(
      TableColumn('target', appLocalizations.target, flex: 1.2),
      cell: (_, info) => TrackerTargetText(info),
      sortKey: (info) => info.title.toLowerCase(),
    ),
    RecordColumn(
      TableColumn('rule', appLocalizations.rule, flex: 1),
      cell: (_, info) => TrackerRuleText(info),
      sortKey: _ruleKey,
    ),
    RecordColumn(
      TableColumn('exit', appLocalizations.outboundExit, width: 100),
      cell: (_, info) => _Exit(info),
      sortKey: _exitKey,
    ),
    RecordColumn(
      TableColumn('traffic', appLocalizations.traffic, width: 64, end: true),
      cell: (_, info) =>
          RecordNumber(dashboardTraffic(info.upload + info.download)),
      sortKey: (info) => info.upload + info.download,
      descendingFirst: true,
    ),
  ];
}

List<RecordColumn<DnsQuery>> _dnsColumns(BuildContext context) {
  final appLocalizations = context.appLocalizations;
  return [
    RecordColumn(
      TableColumn('time', appLocalizations.time, width: 76),
      cell: (_, query) => RecordNumber(_timeOf(query.time), muted: true),
      sortKey: (query) => query.time,
      descendingFirst: true,
    ),
    RecordColumn(
      TableColumn('domain', appLocalizations.domain, flex: 1.3),
      cell: (context, query) => Text(
        query.domain,
        style: AppTextStyle.footnote.of(context, emphasized: true),
      ),
      sortKey: (query) => query.domain.toLowerCase(),
    ),
    RecordColumn(
      TableColumn('type', appLocalizations.ipType, width: 60),
      cell: (_, query) => _Muted(query.type),
      sortKey: (query) => query.type,
    ),
    RecordColumn(
      TableColumn('initiator', appLocalizations.initiatorShort, width: 52),
      cell: (_, query) => _Muted(query.initiator?.label ?? '—'),
      sortKey: (query) => query.initiator?.label ?? '',
    ),
    RecordColumn(
      TableColumn('result', appLocalizations.result, flex: 1),
      cell: (_, query) => _DnsResult(query),
      sortKey: (query) => query.summary.toLowerCase(),
    ),
    RecordColumn(
      TableColumn('elapsed', appLocalizations.elapsed, width: 72, end: true),
      cell: (_, query) => RecordNumber('${query.delay} ms', muted: true),
      sortKey: (query) => query.delay,
      descendingFirst: true,
    ),
  ];
}

class _DnsResult extends StatelessWidget {
  const _DnsResult(this.query);

  final DnsQuery query;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    if (query.error.isNotEmpty) {
      return Text(query.error, style: TextStyle(color: colorScheme.error));
    }
    if (query.hasFailureRcode) {
      return Text(
        query.rcode,
        style: AppTextStyle.footnote
            .of(context, emphasized: true)
            .copyWith(color: DashboardColors.of(context).warn),
      );
    }
    final answer = query.answers.firstOrNull ?? '—';
    return Row(
      children: [
        if (query.cached)
          Container(
            height: 18,
            margin: const EdgeInsetsDirectional.only(end: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: ShapeDecoration(
              color: DashboardColors.of(context).tone,
              shape: AppShape.full,
            ),
            child: Center(
              child: Text(
                context.appLocalizations.cache,
                style: AppTextStyle.caption2
                    .of(context, emphasized: true)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        Flexible(
          child: Text(
            answer,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

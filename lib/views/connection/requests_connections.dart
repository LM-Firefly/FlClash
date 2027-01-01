import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_poller.dart';
import 'requests_detail_pane.dart';
import 'requests_memory.dart';

String connectionDetailTitle(BuildContext context) {
  final appLocalizations = context.appLocalizations;
  return appLocalizations.details(appLocalizations.connection);
}

class ConnectionsSegmentController {
  final WidgetRef _ref;
  final bool Function() _isMounted;
  final VoidCallback _onSelectionGone;

  final rows = ConnectionRows();
  final filters = connectionFilters();
  final selected = ValueNotifier<int?>(null);
  late final menuActions = TrackerMenuActions(
    close: closeConnection,
    onlyApp: _onlyApp,
    hideHost: _hideHost,
  );

  late final LiveContent _live;
  ProviderSubscription<Object>? _requestsSubscription;

  var _query = '';

  ConnectionsSegmentController({
    required WidgetRef ref,
    required RequestsEntry? entry,
    required bool Function() isMounted,
    required bool Function() isShowing,
    required void Function(VoidCallback, {Object key}) updateWhenRouteSettled,
    required VoidCallback onSelectionGone,
  }) : _ref = ref,
       _isMounted = isMounted,
       _onSelectionGone = onSelectionGone {
    _live = LiveContent(
      hold: updateWhenRouteSettled,
      rests: () =>
          !isShowing() && rows.canDeferUpdate(_ref.read(requestsProvider)),
      show: () => rows.update(_ref.read(requestsProvider)),
    );
    rows
      ..addListener(_offerCounts)
      ..addListener(_dropGone);
    filters.addListener(_showWhere);
    rememberFilters(ref, RequestsSegment.connections, filters, entry: entry);
    follow();
    _requestsSubscription = _ref.listenManual(requestsProvider, (_, _) {
      _dropGone();
      _live.changed();
    });
  }

  CoreController get _core => _ref.read(coreHandlerProvider);

  bool get isSearching =>
      SearchQuery(_query).isNotEmpty || filters.narrowsPastStatus;

  void poll() => pollConnections(_ref);

  void follow() => rows.follow(_ref.read(requestsProvider));

  void catchUp() {
    if (_live.isBehind) {
      rows.staggerDetails();
      _live.catchUp();
    }
  }

  void search(String query) {
    if (query == _query) {
      return;
    }
    _query = query;
    _showWhere();
  }

  bool select(TrackerInfo trackerInfo, {required bool split}) =>
      chooseRow(selected, trackerInfo.id, split: split);

  void selectId(int id) => selected.value = id;

  void clearSelection() => selected.value = null;

  Future<void> closeConnection(TrackerInfo trackerInfo) =>
      _close(() => _core.api.closeConnections(ids: [trackerInfo.id]));

  Future<void> closeActiveConnections(AppLocalizations appLocalizations) async {
    final count = _ref.read(requestsProvider).activeCount;
    if (count == 0) {
      return;
    }
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.closeActiveConnections,
      message: TextSpan(
        text: appLocalizations.closeActiveConnectionsTip(count),
      ),
      confirmText: appLocalizations.close,
      destructive: true,
    );
    if (confirmed == true && _isMounted()) {
      await _close(() => _core.api.closeConnections());
    }
  }

  void dispose() {
    _live.dispose();
    _requestsSubscription?.close();
    _requestsSubscription = null;
    rows
      ..removeListener(_offerCounts)
      ..removeListener(_dropGone)
      ..dispose();
    filters
      ..removeListener(_showWhere)
      ..dispose();
    selected.dispose();
  }

  void _offerCounts() => filters.offerCounts(rows.counts, () => rows.held);

  void _showWhere() {
    final searched = trackerInfoQueryMatcher(_query);
    final filtered = filters.shows;
    rows.showWhere(
      searched == null
          ? filtered
          : filtered == null
          ? searched
          : (trackerInfo) => searched(trackerInfo) && filtered(trackerInfo),
      repeatKeyOf: filters.mergesRepeats ? trackerRepeatKeyOf : null,
      order: filters.shownOrder,
    );
  }

  Future<void> _close(Future<void> Function() close) async {
    await globalState.safeRun(close, title: 'close connections');
    if (_isMounted()) {
      _live.changed();
    }
  }

  /// A filtered-out connection stays selected, as the log or the rows still
  /// hold it.
  void _dropGone() {
    final id = selected.value;
    if (id != null && _infoOf(id) == null) {
      selected.value = null;
      _onSelectionGone();
    }
  }

  TrackerInfo? _infoOf(int id) =>
      _ref.read(requestsProvider)[id] ?? rows.heldInfoOf(id);

  void _onlyApp(TrackerInfo trackerInfo) {
    filters.only(RecordFacetKind.app, trackerInfo.metadata.process);
  }

  void _hideHost(TrackerInfo trackerInfo) {
    filters.addCondition(
      ConnectionCondition(
        ConnectionField.host,
        trackerInfo.title,
        excludes: true,
      ),
    );
  }
}

class ConnectionsSegmentList extends StatelessWidget {
  final ConnectionsSegmentController controller;
  final ScrollController scrollController;

  const ConnectionsSegmentList({
    super.key,
    required this.controller,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    return TrackerClock(
      child: ListenableBuilder(
        listenable: controller.rows,
        builder: (context, _) {
          final appLocalizations = context.appLocalizations;
          return TrackerRepeats(
            counts: controller.rows.repeats,
            child: RecordFeedView<int>(
              rows: controller.rows,
              isEmpty: controller.rows.shownCount == 0,
              isSearching: controller.isSearching,
              nullStatus: NullStatus(
                label: controller.filters.status.emptyLabel(appLocalizations),
                illustration: NullStatusIllustration.connections,
              ),
              controller: scrollController,
              hintAt: (fraction) => switch (controller.rows.atFraction(
                fraction,
              )) {
                null => '',
                final trackerInfo => switch (controller.filters.shownOrder) {
                  ConnectionOrder.time => trackerInfo.start.showFull,
                  ConnectionOrder.total => trackerTotalText(trackerInfo),
                  ConnectionOrder.speed => trackerSpeedText(trackerInfo),
                },
              },
              following: controller.rows.following,
              onStopFollowing: controller.rows.stopFollowing,
              onFollow: controller.follow,
              onHover: (hovered) => controller.rows.hovered = hovered,
              onPress: (pressed) => controller.rows.pressed = pressed,
              itemBuilder: trackerInfoRows(
                controller.rows,
                detailTitle: connectionDetailTitle(context),
              ),
              addAutomaticKeepAlives: false,
            ),
          );
        },
      ),
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'common.dart';
import 'group_tabs.dart';

class ProxiesTabView extends ConsumerStatefulWidget {
  const ProxiesTabView({super.key});

  @override
  ConsumerState<ProxiesTabView> createState() => ProxiesTabViewState();
}

class ProxiesTabViewState extends ConsumerState<ProxiesTabView>
    with
        TickerProviderStateMixin,
        RouteMotionHoldMixin<ProxiesTabView>,
        LivePageMixin<ProxiesTabView> {
  List<Group> _groups = const [];
  TabController? _tabController;
  final Map<String, ScrollController> _scrollControllers = {};
  int _columns = 1;

  @override
  void initState() {
    super.initState();
    ref.listenManual(proxiesTabStateProvider.select((state) => state.groups), (
      _,
      _,
    ) {
      live.showWhenStill();
    });
    takeLatest();
  }

  @override
  void takeLatest() {
    final state = ref.read(proxiesTabStateProvider);
    final names = [for (final group in state.groups) group.name];
    final shown = [for (final group in _groups) group.name];
    _groups = state.groups;
    if (!stringListEquality.equals(shown, names)) {
      _updateTabController(
        names.length,
        names.indexOf(state.currentGroupName ?? ''),
      );
    }
  }

  @override
  void dispose() {
    _destroyTabController();
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  ScrollController _scrollControllerOf(String groupName) {
    return _scrollControllers.putIfAbsent(
      groupName,
      () => sheetScrollController(context),
    );
  }

  // The page of a dropped group still holds its controller until this frame
  // unmounts it.
  void _pruneScrollControllers(List<Group> groups) {
    final names = {for (final group in groups) group.name};
    final dropped = [
      for (final entry in _scrollControllers.entries)
        if (!names.contains(entry.key)) entry,
    ];
    for (final entry in dropped) {
      _scrollControllers.remove(entry.key);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => entry.value.dispose(),
      );
    }
  }

  void scrollToGroupSelected() {
    final group = currentGroup;
    final controller = _scrollControllers[group?.name];
    if (group == null || controller == null) {
      return;
    }
    final cardType = ref.read(proxiesTabStateProvider).proxyCardType;
    final rowOffset = selectedRowOffset(
      proxies: group.all,
      selectedProxyName: ref.read(selectedProxyNameProvider(group.name)),
      columns: _columns,
      rowExtent: getRowExtent(cardType),
    );
    if (rowOffset == null) {
      return;
    }
    animateScrollTo(controller, rowOffset);
  }

  Future<void> delayTestCurrentGroup() async {
    final group = currentGroup;
    if (group == null) {
      return;
    }
    await ref
        .read(proxiesActionProvider.notifier)
        .delayTestPageGroup(group.name);
  }

  Group? get currentGroup {
    return _getGroup(_tabController?.index);
  }

  Group? _getGroup(int? index) {
    if (index == null || index < 0 || index >= _groups.length) {
      return null;
    }
    return _groups[index];
  }

  void _tabControllerListener([int? index]) {
    final group = _getGroup(index ?? _tabController?.index);
    if (group == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(group.name);
    });
  }

  void _destroyTabController() {
    _tabController?.removeListener(_tabControllerListener);
    _tabController?.dispose();
    _tabController = null;
  }

  // An empty group list keeps the previous controller: the outgoing tab bar
  // still drives it while the empty state animates in.
  void _updateTabController(int length, int index) {
    if (length == 0) {
      return;
    }
    _destroyTabController();
    final realIndex = index == -1 ? 0 : index;
    final controller = TabController(
      length: length,
      initialIndex: realIndex,
      vsync: this,
    );
    _tabController = controller;
    _tabControllerListener(realIndex);
    controller.addListener(_tabControllerListener);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    ref.watch(themeSettingProvider.select((state) => state.textScale));
    final profileId = ref.watch(currentProfileIdProvider);
    final cardType = ref.watch(
      proxiesTabStateProvider.select((state) => state.proxyCardType),
    );
    final proxiesLayout = ref.watch(
      proxiesStyleSettingProvider.select((state) => state.layout),
    );
    final isSearching = ref.watch(
      queryProvider(
        QueryTag.proxies,
      ).select((query) => SearchQuery(query).isNotEmpty),
    );
    final groups = _groups;
    final controller = _tabController;
    _pruneScrollControllers(groups);
    return NullStatusSwitcher(
      isEmpty: groups.isEmpty || controller == null,
      isSearching: isSearching,
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.proxies,
        label: appLocalizations.nullTip(appLocalizations.proxies),
      ),
      child: controller == null
          ? const SizedBox.shrink()
          : AppBarClearance(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      top: context.contentTopPadding - context.appBarInset,
                      bottom: 16,
                    ),
                    child: GroupTabs(controller: controller, groups: groups),
                  ),
                  Expanded(
                    child: WidthBuilder(
                      builder: (_, width) {
                        final gridWidth = max(
                          width - context.listInsets.margin * 2,
                          0.0,
                        );
                        final columns = getProxiesColumns(
                          gridWidth,
                          proxiesLayout,
                        );
                        final fillsDelay = fillsProxyDelay(gridWidth, columns);
                        _columns = columns;
                        return TabBarView(
                          controller: controller,
                          children: [
                            for (final group in groups)
                              MemoBuilder(
                                key: ValueKey(group.name),
                                inputs: [
                                  profileId,
                                  group,
                                  columns,
                                  cardType,
                                  fillsDelay,
                                  getItemHeight(cardType),
                                ],
                                builder: (_) => ProxyGroupView(
                                  profileId: profileId,
                                  controller: _scrollControllerOf(group.name),
                                  group: group,
                                  columns: columns,
                                  cardType: cardType,
                                  fillsDelay: fillsDelay,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class ProxyGroupView extends ConsumerWidget {
  final int? profileId;
  final Group group;
  final ScrollController controller;
  final int columns;
  final ProxyCardType cardType;
  final bool fillsDelay;

  const ProxyGroupView({
    super.key,
    required this.profileId,
    required this.group,
    required this.controller,
    required this.columns,
    required this.cardType,
    required this.fillsDelay,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proxies = group.all;
    final mobile = ViewScope.isMobileOf(context);
    final busy =
        mobile &&
        ref.watch(
          delayTestingGroupsProvider.select(
            (busy) => busy.contains(group.name),
          ),
        );
    return Scrollbar(
      controller: controller,
      thumbVisibility: true,
      child: ArrivalCacheExtentBuilder(
        builder: (cacheExtent) => RefreshScrollView(
          glyph: AppGlyphs.bolt,
          label: context.appLocalizations.delayTest,
          refreshingLabel: context.appLocalizations.testingDelay,
          refreshing: busy,
          bounces: mobile,
          onRefresh: mobile && ref.watch(coreHasConfigProvider)
              ? () {
                  HapticFeedback.selectionClick();
                  return ref
                      .read(proxiesActionProvider.notifier)
                      .delayTestPageGroup(group.name);
                }
              : null,
          semanticChildCount: proxies.length,
          key: PageStorageKey(
            '${profileId}_${ScrollPositionCacheKey.proxiesTabList.name}_${group.name}',
          ),
          controller: controller,
          scrollCacheExtent: cacheExtent,
          padding: context.listInsets.page(bottom: 16 + context.bottomInset),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: proxyGridSpacing,
              crossAxisSpacing: proxyGridSpacing,
              mainAxisExtent: getItemHeight(cardType),
            ),
            itemCount: proxies.length,
            addAutomaticKeepAlives: false,
            findChildIndexCallback: proxyIndexFinder(proxies),
            itemBuilder: (_, index) {
              final proxy = proxies[index];
              return MemoBuilder(
                key: ValueKey(proxy.name),
                inputs: [
                  proxy,
                  group.name,
                  group.type,
                  group.testUrl,
                  cardType,
                  fillsDelay,
                ],
                builder: (_) => ProxyCard(
                  testUrl: group.testUrl,
                  groupType: group.type,
                  type: cardType,
                  fillsDelay: fillsDelay,
                  proxy: proxy,
                  groupName: group.name,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

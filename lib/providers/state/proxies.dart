part of '../state.dart';

@riverpod
GroupsState currentGroupsState(Ref ref) {
  final mode = ref.watch(
    patchClashConfigProvider.select((state) => state.mode),
  );
  final groups = ref.watch(groupsProvider);
  return GroupsState(
    value: EqualUnmodifiableListView<Group>([
      for (final group in _shownGroups(mode, groups))
        _unselected[group] ??= _withoutSelection(group),
    ]),
  );
}

/// Any listing has at least GLOBAL, so none at all have not been listed yet.
@riverpod
bool groupsKnown(Ref ref) {
  final isInit = ref.watch(initProvider);
  final hasFailed = ref.watch(groupsFailureProvider.select((it) => it != null));
  final hasSome = ref.watch(groupsProvider.select((it) => it.isNotEmpty));
  return isInit && (hasSome || hasFailed);
}

/// Whether a Core can test nodes and take what is uploaded.
@riverpod
bool coreHasConfig(Ref ref) {
  return ref.watch(runStateProvider.select((run) => run.hasConfig));
}

// A group that did not change arrives as the same object.
final _unselected = Expando<Group>();

Iterable<Group> _shownGroups(Mode mode, List<Group> groups) => switch (mode) {
  Mode.direct => const <Group>[],
  Mode.global => groups,
  Mode.rule => groups.where((item) => item.hidden == false),
};

Group _withoutSelection(Group group) {
  final source = group.all;
  List<Proxy>? stripped;
  for (var i = 0; i < source.length; i++) {
    final proxy = source[i];
    if (_hasSelection(proxy)) {
      stripped ??= source.sublist(0, i);
      stripped.add(proxy.copyWith(now: ''));
    } else if (stripped != null) {
      stripped.add(proxy);
    }
  }
  final all = stripped == null
      ? source
      : EqualUnmodifiableListView<Proxy>(stripped);
  if (group.now == '' && identical(all, source)) {
    return group;
  }
  return group.copyWith(now: '', all: all);
}

bool _hasSelection(Proxy proxy) => proxy.now?.isNotEmpty ?? false;

/// Watching the delay map instead would drop nodes one probe at a time, and
/// reading it on any other rebuild would drop them whenever something
/// unrelated changed mid-test.
@riverpod
DelayMap delaysAtLastTestBatch(Ref ref) {
  ref.watch(sortNumProvider);
  ref.listen(delayDataSourceProvider.select((state) => state.isEmpty), (
    _,
    isEmpty,
  ) {
    if (isEmpty) ref.invalidateSelf();
  });
  return {
    for (final entry in ref.read(delayDataSourceProvider).entries)
      entry.key: {...entry.value},
  };
}

@riverpod
GroupsState visibleGroupsState(Ref ref) {
  return _hideTimeoutProxies(ref, ref.watch(currentGroupsStateProvider));
}

GroupsState _hideTimeoutProxies(Ref ref, GroupsState groups) {
  final hideTimeoutProxies = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.hideTimeoutProxies),
  );
  if (!hideTimeoutProxies) {
    return groups;
  }
  return groups.copyWith(
    value: computeHideTimeout(
      groups: groups.value,
      allGroups: ref.watch(groupsProvider),
      delayMap: ref.watch(delaysAtLastTestBatchProvider),
      selectedMap: ref.watch(selectedMapProvider),
      defaultTestUrl: ref.watch(realTestUrlProvider()),
    ),
  );
}

final _proxySearchCache = ProxySearchCache();

/// Searches before hiding, so a group whose matches all timed out keeps them,
/// and with them its delay test, instead of dropping out of the results.
@riverpod
GroupsState filterGroupsState(Ref ref, String query) {
  final searchQuery = SearchQuery(query);
  if (searchQuery.isEmpty) {
    return ref.watch(visibleGroupsStateProvider);
  }
  final currentGroups = ref.watch(currentGroupsStateProvider);
  final groups = _proxySearchCache.filter(currentGroups.value, searchQuery);
  return _hideTimeoutProxies(ref, currentGroups.copyWith(value: groups));
}

@riverpod
ProxiesListState proxiesListState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentUnfoldSet = ref.watch(unfoldSetProvider);
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesListState(
    groups: currentGroups.value,
    currentUnfoldSet: currentUnfoldSet,
    proxyCardType: cardType,
  );
}

@riverpod
ProxiesTabState proxiesTabState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentGroupName = ref.watch(
    currentProfileProvider.select((state) => state?.currentGroupName),
  );
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesTabState(
    groups: currentGroups.value,
    currentGroupName: currentGroupName,
    proxyCardType: cardType,
  );
}

@riverpod
bool isStart(Ref ref) =>
    ref.watch(runStateProvider.select((run) => run.running));

/// [isStart], but as soon as a start or a stop is asked of the system.
@riverpod
bool isStartShown(Ref ref) =>
    ref.watch(runStateProvider.select((run) => run.pendingRun)) ??
    ref.watch(isStartProvider);

@riverpod
bool isStarting(Ref ref) =>
    ref.watch(isStartShownProvider) && !ref.watch(isStartProvider);

@riverpod
bool runPaused(Ref ref) =>
    ref.watch(isStartProvider) && ref.watch(suspendProvider);

/// Started and not paused.
@riverpod
bool runActive(Ref ref) =>
    ref.watch(isStartProvider) && !ref.watch(suspendProvider);

@riverpod
bool currentGroupDelayTesting(Ref ref) {
  final currentGroupName = ref.watch(
    currentProfileProvider.select((state) => state?.currentGroupName),
  );
  return ref.watch(
    delayTestingGroupsProvider.select(
      (state) => state.contains(currentGroupName),
    ),
  );
}

@riverpod
String realTestUrl(Ref ref, [String? testUrl]) {
  final currentTestUrl = ref.watch(
    patchClashConfigProvider.select((state) => state.testUrl),
  );
  return testUrl.takeFirstValid([currentTestUrl]);
}

@riverpod
int? delay(Ref ref, {required String proxyName, String? testUrl}) {
  final fallback = ref.watch(realTestUrlProvider(testUrl));
  final proxy = ref.watch(realSelectedProxyStateProvider(proxyName));
  final url = proxy.testUrlOr(fallback);
  return ref.watch(
    delayDataSourceProvider.select((state) => state[url]?[proxy.proxyName]),
  );
}

/// The node [proxyName] leads to if it cannot be used, null for one that can.
@riverpod
Proxy? unavailableNode(Ref ref, String proxyName) {
  final node = ref.watch(
    realSelectedProxyStateProvider(
      proxyName,
    ).select((state) => state.proxyName),
  );
  return ref.watch(
    listedProxiesProvider.select((listed) {
      final proxy = listed[node];
      return proxy?.unavailable == null ? null : proxy;
    }),
  );
}

String _delayTestOf(Ref ref, String proxyName, String? testUrl) {
  final fallback = ref.watch(realTestUrlProvider(testUrl));
  final proxy = ref.watch(realSelectedProxyStateProvider(proxyName));
  return delayTestKey(proxy.testUrlOr(fallback), proxy.proxyName);
}

@riverpod
DelayTestPhase? delayTestPhase(
  Ref ref, {
  required String proxyName,
  String? testUrl,
}) {
  final key = _delayTestOf(ref, proxyName, testUrl);
  return ref.watch(pendingDelayTestsProvider.select((state) => state[key]));
}

@riverpod
Map<String, String> groupPicks(Ref ref) {
  final groups = ref.watch(groupsProvider);
  final selectedMap = ref.watch(selectedMapProvider);
  return {
    for (final group in groups)
      group.name: computeRealSelectedProxyState(
        group.name,
        groups: groups,
        selectedMap: selectedMap,
      ).proxyName,
  };
}

/// The [groupPicks] that [delay] was measured with.
@riverpod
Map<String, String>? delayPicks(
  Ref ref, {
  required String proxyName,
  String? testUrl,
}) {
  final key = _delayTestOf(ref, proxyName, testUrl);
  return ref.watch(testedPicksProvider.select((state) => state[key]));
}

@riverpod
Map<String, String> selectedMap(Ref ref) {
  final selectedMap = ref.watch(
    currentProfileProvider.select((state) => state?.selectedMap ?? {}),
  );
  return selectedMap;
}

@riverpod
Set<String> unfoldSet(Ref ref) {
  final unfoldSet = ref.watch(
    currentProfileProvider.select((state) => state?.unfoldSet ?? {}),
  );
  return unfoldSet;
}

@riverpod
SelectedProxyState realSelectedProxyState(Ref ref, String proxyName) {
  final groups = ref.watch(groupsProvider);
  final selectedMap = ref.watch(selectedMapProvider);
  return computeRealSelectedProxyState(
    proxyName,
    groups: groups,
    selectedMap: selectedMap,
  );
}

@riverpod
String? proxyName(Ref ref, String groupName) {
  final proxyName = ref.watch(
    selectedMapProvider.select((state) => state[groupName]),
  );
  return proxyName;
}

@riverpod
String? selectedProxyName(Ref ref, String groupName) {
  final proxyName = ref.watch(proxyNameProvider(groupName));
  final group = ref.watch(
    groupsProvider.select((state) => state.getGroup(groupName)),
  );
  return group?.getCurrentSelectedName(proxyName ?? '');
}

@riverpod
({bool isProxies, int sortNum, ProxiesSortType sortType}) needUpdateGroups(
  Ref ref,
) {
  final isProxies = ref.watch(
    currentPageLabelProvider.select((state) => state == PageLabel.proxies),
  );
  final sortNum = ref.watch(sortNumProvider);
  final sortType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.sortType),
  );
  return (isProxies: isProxies, sortNum: sortNum, sortType: sortType);
}

part of '../action.dart';

/// Thousands of nodes that all time out take longer than any other call.
const _delaysTestedWithin = Duration(hours: 1);

typedef _RunMark = ({
  CoreStatus core,
  int session,
  int applies,
  int configEdits,
});

@Riverpod(keepAlive: true)
class ProxiesAction extends _$ProxiesAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Future<void>? _groupBuild;

  Future<void>? _nextGroupBuild;

  /// Outlives a failed watch, so that the next reload reopens it.
  StreamSubscription<ProxyUpdate>? _groupsFeed;

  Completer<void> _groupsSnapshot = Completer<void>()..complete();

  @override
  void build() {
    ref.onDispose(_closeGroupsFeed);
    ref.listen(runStateProvider.select(_markOf), (_, _) => _reopenIfFailed());
    final tests = host.client
        .open(delaysWatch)
        .listen(_showDelayTests, onError: _logDelayTests);
    ref.onDispose(tests.cancel);
  }

  void _showDelayTests(
    WatchFrame<List<DelayTestChange>, DelayTestChange> frame,
  ) {
    final pending = ref.read(pendingDelayTestsProvider.notifier);
    if (frame.snapshot != null) {
      pending.clear();
    }
    final delays = <Delay>[];
    var isSettled = false;
    for (final change in [...?frame.snapshot, ...frame.events]) {
      switch (change) {
        case DelayTestChangeQueued(:final url, :final proxies):
          pending.queue(proxies.map((proxy) => delayTestKey(url, proxy)));
        case DelayTestChangeRunning(:final url, :final proxy):
          pending.start(delayTestKey(url, proxy));
        case DelayTestChangeDone(:final url, :final proxy, :final delay):
          if (delay != null) {
            delays.add(Delay(url: url, name: proxy, value: delay));
          }
          pending.finish(delayTestKey(url, proxy));
        case DelayTestChangeCleared():
          delays.clear();
          pending.clear();
        case DelayTestChangeSettled():
          isSettled = true;
      }
    }
    setDelays(delays);
    if (isSettled) {
      ref.read(sortNumProvider.notifier).add();
    }
  }

  void _logDelayTests(Object error) => commonPrint.log(
    'The delay tests are not followed: ${compactError(error)}',
    logLevel: LogLevel.warning,
  );

  void openGroupsFeed() {
    if (_groupsFeed != null) {
      return;
    }
    ref.read(proxyWorkerProvider).onFailed = _recoverGroupsFeed;
    _watchGroups();
  }

  void _closeGroupsFeed() {
    unawaited(_groupsFeed?.cancel());
    _groupsFeed = null;
    // A cancelled watch reports nothing more.
    _releaseGroupsWaiters();
  }

  /// A new watch lists at once what the open one reports only after a debounce.
  Future<void> reloadGroups() {
    if (_groupsFeed != null) {
      _watchGroups();
    }
    return groupsListed();
  }

  static _RunMark _markOf(RunStatus run) => (
    core: run.core,
    session: run.session,
    applies: run.applies,
    configEdits: run.configEdits,
  );

  /// A watch that failed has no stream left to say that the config was mended.
  void _reopenIfFailed() {
    if (_groupsFeed != null && ref.read(groupsFailureProvider) != null) {
      _watchGroups();
    }
  }

  void _onGroupsFailed(Object error) {
    commonPrint.log(
      'proxies feed: ${compactError(error)}',
      logLevel: coreFailureLogLevel(error),
    );
    ref.read(groupsFailureProvider.notifier).value = error;
    if (_isUnlisted) {
      ref.read(groupsProvider.notifier).value = const [];
      ref.read(providersProvider.notifier).value = const [];
    }
    _releaseGroupsWaiters();
  }

  /// A Core with a config still runs what it listed before its watch failed.
  bool get _isUnlisted =>
      ref.read(groupsFailureProvider) != null &&
      !ref.read(runStateProvider).hasConfig;

  Future<void> _syncProviders() async {
    try {
      await ref.read(providersProvider.notifier).syncProviders();
    } catch (error) {
      commonPrint.log(
        'providers not listed: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<void> groupsListed() async {
    await _groupsSnapshot.future;
    if (ref.mounted) {
      await updateGroups();
    }
  }

  void _watchGroups() {
    final updates = _core.api.watchProxies();
    unawaited(_groupsFeed?.cancel());
    if (_groupsSnapshot.isCompleted) {
      _groupsSnapshot = Completer<void>();
    }
    final worker = ref.read(proxyWorkerProvider);
    _groupsFeed = updates.listen(
      (update) {
        worker.apply(update);
        if (update is ProxiesReset) {
          ref.read(groupsFailureProvider.notifier).value = null;
          _releaseGroupsWaiters();
          unawaited(_syncProviders());
        }
        unawaited(updateGroups());
      },
      onError: _onGroupsFailed,
      onDone: _releaseGroupsWaiters,
    );
  }

  void _releaseGroupsWaiters() {
    if (!_groupsSnapshot.isCompleted) {
      _groupsSnapshot.complete();
    }
  }

  void _recoverGroupsFeed(Object error) {
    if (_groupsFeed == null) {
      return;
    }
    commonPrint.log(
      'proxy worker failed, reopening proxies feed: ${compactError(error)}',
      logLevel: coreFailureLogLevel(error),
    );
    final worker = ref.read(proxyWorkerProvider);
    // Rearmed only by a good build: a snapshot that always fails would loop.
    worker
      ..onFailed = null
      ..onBuilt = () {
        worker
          ..onBuilt = null
          ..onFailed = _recoverGroupsFeed;
      };
    try {
      _watchGroups();
    } catch (reopenError) {
      commonPrint.log(
        'proxies feed reopen failed: ${compactError(reopenError)}',
        logLevel: coreFailureLogLevel(reopenError),
      );
    }
  }

  void updateGroupsDebounce([Duration? duration]) {
    debouncer.call(FunctionTag.updateGroups, updateGroups, duration: duration);
  }

  /// One build at a time; a call ends with the first build begun after it.
  Future<void> updateGroups() {
    if (_nextGroupBuild case final next?) {
      return next;
    }
    final running = _groupBuild;
    if (running == null) {
      return _startGroupBuild();
    }
    return _nextGroupBuild = running.then((_) {
      _nextGroupBuild = null;
      return _startGroupBuild();
    });
  }

  Future<void> _startGroupBuild() =>
      _groupBuild = _buildGroups().whenComplete(() => _groupBuild = null);

  Future<void> _buildGroups() async {
    try {
      final sortType = ref.read(
        proxiesStyleSettingProvider.select((state) => state.sortType),
      );
      final DelayMap delayMap = sortType == ProxiesSortType.delay
          ? ref.read(delayDataSourceProvider)
          : const {};
      final groups = await ref
          .read(proxyWorkerProvider)
          .build(
            sortType: sortType,
            delayMap: delayMap,
            defaultTestUrl: ref.read(
              patchClashConfigProvider.select((state) => state.testUrl),
            ),
            selectedMap: ref.read(
              currentProfileProvider.select(
                (state) => state?.selectedMap ?? {},
              ),
            ),
          );
      if (groups == null || !ref.mounted || _isUnlisted) {
        return;
      }
      ref.read(groupsProvider.notifier).value = groups;
    } catch (e) {
      commonPrint.log(
        'updateGroups failed: $e',
        logLevel: coreFailureLogLevel(e),
      );
    }
  }

  void updateCurrentGroupName(String groupName) {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(currentGroupName: groupName));
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(unfoldSet: value));
  }

  void setDelays(Iterable<Delay> delays) {
    final listed = ref.read(listedProxiesProvider);
    final chained = [
      for (final Delay(:url, :name) in delays)
        // No group lists the proxies made for a landing.
        if (listed[name] == null || listed[name]?.dialerProxy != null)
          delayTestKey(url, name),
    ];
    if (chained.isNotEmpty) {
      final picks = ref.read(groupPicksProvider);
      ref
          .read(testedPicksProvider.notifier)
          .update((state) => {...state, for (final key in chained) key: picks});
    }
    ref.read(delayDataSourceProvider.notifier).setDelays(delays);
  }

  /// An empty [proxyName] forgets the pick.
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null) {
      return;
    }
    try {
      await ref
          .read(profilesProvider.notifier)
          .pick(profile.id, groupName, proxyName);
    } catch (error) {
      commonPrint.log(
        'changeProxy($groupName -> $proxyName) failed: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
      dialogs.showBanner(
        currentAppLocalizations.changeProxyFailedTip,
        level: BannerLevel.error,
      );
      return;
    }
    if (!ref.mounted) {
      return;
    }
    updateGroupsDebounce();
  }

  Future<void> retryRuleSets(List<String> names) => globalState.batchRun(
    names,
    (name) => host.client.updateProvider(name, ProviderKind.rule),
    concurrency: maxConcurrentImports,
    tag: LoadingTag.unloadedRuleSets,
    labelOf: (name) => name,
  );

  Future<void> updateProvider(
    ExternalProvider provider, {
    bool showLoading = false,
  }) => _changeProvider(
    provider,
    () => host.client.updateProvider(provider.name, provider.kind),
    showLoading: showLoading,
  );

  Future<void> sideLoadExternalProvider(
    ExternalProvider provider,
    String data, {
    bool showLoading = false,
  }) => _changeProvider(
    provider,
    () => host.client.sideLoadProvider(provider.name, provider.kind, data),
    showLoading: showLoading,
  );

  Future<void> _changeProvider(
    ExternalProvider provider,
    Future<void> Function() change, {
    required bool showLoading,
  }) async {
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(provider.updatingKey)
        : null;
    try {
      await change();
      ref
          .read(providersProvider.notifier)
          .setProvider(await _core.api.provider(provider.name, provider.kind));
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(provider.updatingKey, operation);
      }
    }
  }

  Future<Landing?> _movedOf(bool Function(Landing made) test) async {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) {
      return null;
    }
    final made = await ref.read(landingsProvider(profileId).future);
    return made.firstWhereOrNull((it) => it.moved != null && test(it));
  }

  /// The name the user knows a proxy by that the Core calls [name].
  Future<String> knownNameOf(String name) async =>
      (await _movedOf((made) => made.moved?.name == name))?.front ?? name;

  Future<void> addToLocalProxies(String proxyName) async {
    final appLocalizations = currentAppLocalizations;
    final overrides = ref.read(currentProfileProvider)?.overrides;
    final moved = overrides?.proxyExits.containsKey(proxyName) ?? false
        ? await _movedOf((made) => made.front == proxyName)
        : null;
    final definition = await _core.api.proxyDefinition(
      moved?.moved?.name ?? proxyName,
    );
    if (definition == null) {
      throw MessageException(
        appLocalizations.customIssueMissingProxies(proxyName),
      );
    }
    final (proxies, groupNames) = await (
      host.client.customProxies(),
      host.client.proxyGroupNames(),
    ).wait;
    final (:name, :added) = importProxy(
      moved == null
          ? definition
          : ({...definition, 'name': proxyName}..remove('standalone')),
      existing: [for (final proxy in proxies) proxy.definition],
      groupNames: groupNames,
    );
    if (added == null) {
      dialogs.showBanner(appLocalizations.alreadyInLocalProxies(name));
      return;
    }
    await host.client.send(
      HostApi.proxiesInsert(
        runs: [
          RowRun(
            after: proxies.lastOrNull?.id,
            rows: [customProxyRow(CustomProxy.fromDefinition(added))],
          ),
        ],
      ),
    );
    dialogs.showBanner(appLocalizations.addedToLocalProxies(name));
  }

  /// A tap on one node does not wait behind the tests already queued.
  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) =>
      _runDelayTests([proxy], testUrl, queued: false);

  Future<void> delayTest(List<Proxy> proxies, [String? testUrl]) =>
      _runDelayTests(proxies, testUrl);

  Future<void> delayTestPageGroup(
    String groupName, {
    bool matchSearch = true,
  }) async {
    final group = ref.read(groupsProvider).getGroup(groupName);
    if (group == null) {
      return;
    }
    final testing = ref.read(delayTestingGroupsProvider.notifier);
    if (!testing.start(groupName)) {
      return;
    }
    try {
      final query = SearchQuery(
        matchSearch ? ref.read(queryProvider(QueryTag.proxies)) : '',
      );
      await delayTest(
        group.all.whereMatches(query, (proxy) => proxy.searchFields).toList(),
        group.testUrl,
      );
    } finally {
      testing.stop(groupName);
    }
  }

  List<DelayTestBatch> _resolveDelayTests(
    List<Proxy> proxies,
    String? testUrl,
  ) {
    final groups = ref.read(groupsProvider);
    final selectedMap = ref.read(
      currentProfileProvider.select((state) => state?.selectedMap ?? {}),
    );
    final seen = <String>{};
    final tests = <DelayTestBatch>[];
    final fallbackTestUrl = ref.read(realTestUrlProvider(testUrl));
    for (final proxy in proxies) {
      final state = computeRealSelectedProxyState(
        proxy.name,
        groups: groups,
        selectedMap: selectedMap,
      );
      final url = state.testUrlOr(fallbackTestUrl);
      if (state.proxyName.isEmpty ||
          !seen.add(delayTestKey(url, state.proxyName))) {
        continue;
      }
      if (tests.lastOrNull?.url != url) {
        tests.add(DelayTestBatch(url: url, proxies: []));
      }
      tests.last.proxies.add(state.proxyName);
    }
    return tests;
  }

  Future<void> _runDelayTests(
    List<Proxy> proxies,
    String? testUrl, {
    bool queued = true,
  }) async {
    final tests = _resolveDelayTests(proxies, testUrl);
    if (tests.isEmpty) {
      return;
    }
    try {
      await host.client.send(
        HostApi.delaysTest(batches: tests, queued: queued),
        timeout: _delaysTestedWithin,
      );
    } catch (error) {
      commonPrint.log(
        'Delay test failed: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }
}

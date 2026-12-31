import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';

import 'record_feed.dart';
import 'run_notices.dart';

class CoreManager extends ConsumerStatefulWidget {
  final Widget child;

  const CoreManager({super.key, required this.child});

  @override
  ConsumerState<CoreManager> createState() => _CoreContainerState();
}

class _CoreContainerState extends ConsumerState<CoreManager>
    with WidgetsBindingObserver {
  CoreController get _core => ref.read(coreHandlerProvider);

  late final CounterDemand _demand = ref.read(connectionBookProvider).demand;

  late final _feeds = Feeds(ref, CoreRecords.pausedAway);
  late final _records = RecordFeed(ref, _feeds);

  /// The last notice there was.
  int _noticed = 0;
  RunNotice? _unseenLoss;
  bool _usageOn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tellFocus();
    _demand.addListener(_syncConnectionCounters);
    ref.read(updatingActionProvider.notifier);
    ref.read(profilesActionProvider.notifier);
    ref.listenManual(currentProfileIdProvider, (prev, next) {
      if (prev != next) {
        runAfterFrame(_forgetProfile);
      }
    });
    ref.listenManual(initProvider, (_, isInit) {
      // A session opens it sooner. Without one the host lists the config, which
      // it need not do for a Core that is still to come.
      if (isInit) {
        _openGroupsFeed();
      }
    }, fireImmediately: true);
    _records.open();
    final last = ref.read(runNoticesProvider).lastOrNull?.id ?? 0;
    _noticed = switch (left.untold) {
      final untold? => untold - 1,
      null => last,
    };
    ref.listenManual(runNoticesProvider, (_, notices) => _tell(notices));
    ref.listenManual(runStateProvider.select((run) => run.applies), (_, _) {
      unawaited(globalState.safeRun(_reloadLists));
    });
    ref.listenManual(appSettingProvider.select((state) => state.openLogs), (
      prev,
      next,
    ) {
      if (prev != next) {
        _records.logSwitched();
      }
    });
    ref.listenManual(appVisibleProvider, (_, visible) {
      _feeds.away = !visible;
      _records.away = !visible;
      _syncConnectionCounters();
      _syncUsage();
    }, fireImmediately: true);
    ref.listenManual(
      appSettingProvider.select((state) => state.trafficStatistics),
      (_, enabled) {
        _syncUsage();
        if (!enabled) {
          _endUsage();
        }
      },
    );
    // Either end of a session changes providers, which a build must not.
    runAfterFrame(_watchSession);
    if (_noticed < last) {
      runAfterFrame(() => _tell(ref.read(runNoticesProvider)));
    }
  }

  void _watchSession() {
    if (!mounted) {
      return;
    }
    ref.listenManual(
      runStateProvider.select(
        (run) => run.core == CoreStatus.connected ? run.session : null,
      ),
      (_, next) {
        if (next == null) {
          _closeSession();
        } else {
          _openSession();
        }
        _syncUsage();
      },
      fireImmediately: true,
    );
  }

  void _forgetProfile() {
    if (!mounted) {
      return;
    }
    ref.read(delayDataSourceProvider.notifier).value = {};
    ref.read(testedPicksProvider.notifier).value = const {};
  }

  /// Each is shown once, and those from before this was built were.
  void _tell(List<RunNotice> notices) {
    for (final notice in notices) {
      if (notice.id <= _noticed) {
        continue;
      }
      _noticed = notice.id;
      if (notice.port case final port?) {
        dialogs.showMixedPortReset(
          port,
          ref.read(patchClashConfigProvider).mixedPort,
        );
      } else if (notice.failures.isNotEmpty) {
        ref
            .read(profilesActionProvider.notifier)
            .showUpdateFailures(notice.failures);
      } else if (notice.kind == NoticeKind.coreLost && !_isResumed) {
        _unseenLoss = notice;
      } else if (runNoticeMessage(notice) case final message?) {
        dialogs.showBanner(message, level: BannerLevel.error);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _tellFocus();
    if (state != AppLifecycleState.resumed) {
      return;
    }
    final loss = _unseenLoss;
    _unseenLoss = null;
    if (loss != null &&
        ref.read(runStateProvider).core != CoreStatus.connected) {
      dialogs.showBanner(runNoticeMessage(loss)!, level: BannerLevel.error);
    }
  }

  /// The host notifies of a lost Core where a banner would go unseen.
  void _tellFocus() {
    if (system.isDesktop) {
      final told = host.client.send(HostApi.uiFocused(focused: _isResumed));
      unawaited(globalState.safeRun(() => told));
    }
  }

  static bool get _isResumed =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _openGroupsFeed() =>
      ref.read(proxiesActionProvider.notifier).openGroupsFeed();

  void _openSession() {
    _records.connected();
    _openGroupsFeed();
    _openFeeds();
    ref.read(commonActionProvider.notifier).reopenTrafficFeed();
    unawaited(_loadCapabilities());
    unawaited(globalState.safeRun(_reloadLists));
    if (!ref.read(appSettingProvider).trafficStatistics) {
      _endUsage();
    }
    if (!system.isDesktop && ref.read(patchClashConfigProvider).mitm.enable) {
      unawaited(ref.read(mitmTrustStateProvider.notifier).refresh());
    }
  }

  void _closeSession() {
    _feeds
      ..close('events')
      ..close('counters');
    _records.disconnected();
  }

  Future<void> _loadCapabilities() async {
    try {
      final capabilities = await _core.api.capabilities();
      if (mounted) {
        ref.read(coreCapabilitiesStateProvider.notifier).value = capabilities;
      }
    } catch (error) {
      commonPrint.log(
        'core capabilities unavailable: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  /// What a config brings, which the Core has none of before the first.
  Future<void> _reloadLists() async {
    if (mounted && ref.read(runStateProvider).hasConfig) {
      await ref.read(proxiesActionProvider.notifier).reloadGroups();
    }
  }

  /// What counts is taken by the clock of what starts the Core, and once more
  /// when the app comes to be seen.
  void _syncUsage() {
    final on =
        ref.read(coreStatusProvider) == CoreStatus.connected &&
        ref.read(appSettingProvider).trafficStatistics &&
        ref.read(appVisibleProvider);
    if (on == _usageOn) {
      return;
    }
    _usageOn = on;
    if (on) {
      _collectUsage();
    }
  }

  /// The host ends it by itself but where an extension has the Core.
  void _endUsage() {
    if (ref.read(coreHostingProvider) is TunnelHosting) {
      _collectUsage();
    }
  }

  void _collectUsage() {
    unawaited(ref.read(usageActionProvider.notifier).collect());
  }

  void _openFeeds() {
    _feeds.close('counters');
    _feeds.open('events', _core.api.watchEvents(delays: true), _onEvents);
    _syncConnectionCounters();
  }

  void _syncConnectionCounters() {
    final wanted = _demand.wanted && ref.read(appVisibleProvider);
    if (!_feeds.has('events') || wanted == _feeds.has('counters')) {
      return;
    }
    if (!wanted) {
      _feeds.close('counters');
      return;
    }
    _feeds.open(
      'counters',
      _core.api.watchConnections(maxBatchMs: 250, counters: true),
      _onCounters,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _demand.removeListener(_syncConnectionCounters);
    _feeds.closeAll();
    super.dispose();
  }

  void _onEvents(List<CoreEventDto> events) {
    List<Delay>? delays;
    for (final (index, event) in events.indexed) {
      switch (event) {
        case DelayEvent(:final delay):
          (delays ??= []).add(delay);
          if (index + 1 == events.length || events[index + 1] is! DelayEvent) {
            ref.read(proxiesActionProvider.notifier).setDelays(delays);
            delays = null;
          }
        case ResourceUpdateEvent(
          kind: ResourceKind.geo,
          :final name,
          :final phase,
          :final error,
        ):
          ref
              .read(geoResourceActionProvider.notifier)
              .handleCoreUpdate(name, phase, error);
        case ResourceUpdateEvent(
          kind: ResourceKind.mitmModule,
          :final name,
          phase: ResourcePhase.updated,
        ):
          ref.invalidate(mitmModuleStatusProvider);
          if (int.tryParse(name) case final id?) {
            ref.invalidate(mitmModuleContentProvider(id));
          }
        case ResourceUpdateEvent(kind: ResourceKind.mitmModule):
          ref.invalidate(mitmModuleStatusProvider);
        case ResourceUpdateEvent(
          :final kind,
          :final name,
          phase: ResourcePhase.updated || ResourcePhase.unchanged,
        ):
          unawaited(
            _onLoaded(
              name,
              kind == ResourceKind.ruleProvider
                  ? ProviderKind.rule
                  : ProviderKind.proxy,
            ),
          );
        case ResourceUpdateEvent():
          break;
        case DialerLoopEvent(:final name):
          unawaited(_onDialerLoop(name));
        case final ScriptNotificationEvent notice:
          _onScriptNotification(notice);
        case EventsResynced():
          unawaited(_onResynced());
        case UnknownCoreEvent():
          break;
      }
    }
  }

  Future<void> _onResynced() async {
    ref.read(geoResourceActionProvider.notifier).forgetUpdates();
    await ref.read(providersProvider.notifier).syncProviders();
  }

  void _onCounters(ConnectionUpdate update) {
    final counters = ref.read(connectionBookProvider).countersOf(update);
    if (counters.isNotEmpty) {
      ref.read(requestsProvider.notifier).updateTraffic(counters);
    }
  }

  Future<void> _onLoaded(String name, ProviderKind kind) async {
    final provider = await _core.api.provider(name, kind);
    if (!mounted) {
      return;
    }
    ref.read(providersProvider.notifier).setProvider(provider);
  }

  Future<void> _onDialerLoop(String name) async {
    final proxies = ref.read(proxiesActionProvider.notifier);
    final proxyName = await proxies.knownNameOf(name).onError((_, _) => name);
    throttler.call(
      FunctionTag.dialerLoopNotifier,
      () => dialogs.showBanner(
        currentAppLocalizations.dialerProxyLoopStopped(proxyName),
        level: BannerLevel.error,
      ),
      duration: const Duration(seconds: 3),
      fire: true,
    );
  }

  void _onScriptNotification(ScriptNotificationEvent notice) {
    if (notice.text.isEmpty || !_isResumed) {
      return;
    }
    final link = httpUri(notice.url);
    throttler.call(
      FunctionTag.scriptNotification,
      () => dialogs.showBanner(
        currentAppLocalizations.scriptNotification(notice.script, notice.text),
        onTap: link == null
            ? null
            : () => unawaited(dialogs.openUrl(link.toString())),
      ),
      duration: const Duration(seconds: 1),
      fire: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

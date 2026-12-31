import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/common/app_icon.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/ui/ui.dart' show KeptScrolls;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:system/system.dart';

export 'package:fl_clash/host/run.dart' show CoreStatus;

part 'generated/app.g.dart';

@Riverpod(keepAlive: true)
bool isDeveloperBuild(Ref ref) => developerBuild;

@Riverpod(keepAlive: true)
Set<HostFeature> hostFeatures(Ref ref) => system.features;

@Riverpod(keepAlive: true)
AppIconSource? packageIconSource(Ref ref) => switch (installedApps) {
  final apps? => AndroidAppIconSource(apps),
  null => DesktopAppIconSource(),
};

/// Android: su is there and granted FlClash's last request.
@Riverpod(keepAlive: true)
Future<bool> rootAccess(Ref ref) async {
  return await androidCertificates?.hasRootAccess() ?? false;
}

@Riverpod(keepAlive: true)
class AppUpdates extends _$AppUpdates with AutoDisposeNotifierMixin {
  @override
  AppUpdate build() => followTopic(
    ref,
    appUpdateTopic,
    usual: AppUpdate.initial,
    show: (update) => state = update,
  );
}

@Riverpod(keepAlive: true)
AppUpdateState appUpdateState(Ref ref) =>
    ref.watch(appUpdatesProvider.select((update) => update.state));

@Riverpod(keepAlive: true)
class CoreCapabilitiesState extends _$CoreCapabilitiesState
    with AutoDisposeNotifierMixin {
  @override
  CoreCapabilities build() => const CoreCapabilities.everything();
}

@Riverpod(keepAlive: true)
class Logs extends _$Logs with AutoDisposeNotifierMixin {
  @override
  FixedList<Log> build() {
    return FixedList(maxLogsLength);
  }

  void addLogs(Iterable<Log> values) {
    if (!ref.mounted || values.isEmpty) {
      return;
    }
    // The Core may hold its lines back while the app and the host add theirs.
    if (state.length > 0 &&
        values.first.dateTime.compareTo(state[state.length - 1].dateTime) < 0) {
      final logs = [...state.list, ...values];
      mergeSort(logs, compare: (a, b) => a.dateTime.compareTo(b.dateTime));
      value = FixedList(maxLogsLength, list: logs);
      return;
    }
    value = state.appendAll(values);
  }

  Future<bool> exportLogs() async {
    final logString = await encodeLogsTask(value.list);
    final tempFilePath = await appPath.tempFilePath;
    final file = File(tempFilePath);
    await file.safeWriteAsString(logString);
    bool res = false;
    res = await picker.saveFileWithPath(logFileName, tempFilePath) != null;
    return res;
  }
}

@Riverpod(keepAlive: true)
class Requests extends _$Requests with AutoDisposeNotifierMixin {
  @override
  ConnectionLog build() {
    return ConnectionLog(maxRequestsLength);
  }

  void _apply(ConnectionLog Function(ConnectionLog log) change) {
    if (!ref.mounted) {
      return;
    }
    value = change(state);
  }

  void addRequests(Iterable<TrackerInfo> values) =>
      _apply((log) => log.open(values));

  void updateTraffic(Map<int, RequestTraffic> traffic) =>
      _apply((log) => log.updateTraffic(traffic));

  void close(
    Iterable<int> ids, {
    DateTime? at,
    Map<int, ConnectionEnd> ends = const {},
  }) => _apply((log) => log.close(ids, at ?? DateTime.now(), ends: ends));

  void closeAll({DateTime? at}) =>
      _apply((log) => log.closeAll(at ?? DateTime.now()));

  void startOver() => _apply((log) => ConnectionLog(log.closedCapacity));

  void poll(List<TrackerInfo> open, Int64List details, DateTime readAt) =>
      _apply((log) => log.poll(open, details, readAt));
}

@Riverpod(keepAlive: true)
class DnsQueries extends _$DnsQueries with AutoDisposeNotifierMixin {
  @override
  FixedList<DnsQuery> build() {
    return FixedList(maxDnsQueriesLength);
  }

  void addQueries(Iterable<DnsQuery> values) {
    if (!ref.mounted) {
      return;
    }
    value = state.appendAll(values);
  }

  void startOver() {
    if (!ref.mounted) {
      return;
    }
    value = FixedList(state.maxLength);
  }
}

Duration? _noRetry(int retryCount, Object error) => null;

/// The rules the Core routes by, each named as a request names its rule;
/// listed again once a config is applied or the Core connects, never retried
/// before that.
@Riverpod(keepAlive: true, retry: _noRetry)
Future<RuleTable> activeRules(Ref ref) {
  ref.listen(runStateProvider.select((run) => (run.core, run.applies)), (
    _,
    next,
  ) {
    if (next.$1 == CoreStatus.connected) {
      ref.invalidateSelf();
    }
  });
  return ref.read(coreHandlerProvider).api.getRules();
}

@Riverpod(keepAlive: true)
class DnsQueryCount extends _$DnsQueryCount with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }
}

@Riverpod(keepAlive: true)
class RequestCount extends _$RequestCount with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }
}

@Riverpod(keepAlive: true)
class Providers extends _$Providers with AutoDisposeNotifierMixin {
  @override
  List<ExternalProvider> build() {
    return [];
  }

  void setProvider(ExternalProvider? provider) {
    if (provider == null) return;
    final index = value.indexWhere(
      (item) => item.name == provider.name && item.type == provider.type,
    );
    if (index == -1) return;
    final newState = List<ExternalProvider>.from(value)..[index] = provider;
    value = newState;
  }

  Future<void> syncProviders() async {
    value = await ref.read(coreHandlerProvider).api.providers();
  }
}

@Riverpod(keepAlive: true)
class Packages extends _$Packages with AutoDisposeNotifierMixin {
  @override
  List<Package> build() {
    return [];
  }
}

@Riverpod(keepAlive: true)
class SystemBrightness extends _$SystemBrightness
    with AutoDisposeNotifierMixin {
  @override
  Brightness build() {
    return Brightness.dark;
  }
}

@Riverpod(keepAlive: true)
class Traffics extends _$Traffics with AutoDisposeNotifierMixin {
  @override
  FixedList<Traffic> build() {
    return FixedList(trafficSampleLength);
  }

  void addTraffic(Traffic value) {
    if (!ref.mounted) {
      return;
    }
    this.value = state.append(value);
  }

  void clear() {
    value = state.cleared();
  }
}

@Riverpod(keepAlive: true)
class TotalTraffic extends _$TotalTraffic with AutoDisposeNotifierMixin {
  @override
  Traffic build() {
    return const Traffic();
  }
}

@Riverpod(keepAlive: true)
class LoadedLocale extends _$LoadedLocale with AutoDisposeNotifierMixin {
  @override
  Locale? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
class LocalIp extends _$LocalIp with AutoDisposeNotifierMixin {
  @override
  String? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
class RunTime extends _$RunTime with AutoDisposeNotifierMixin {
  @override
  int? build() {
    return null;
  }
}

/// The extension's run that is up, as its host reports it.
@Riverpod(keepAlive: true)
class TunnelUp extends _$TunnelUp with AutoDisposeNotifierMixin {
  @override
  TunnelConnected? build() => null;
}

/// False while the window is hidden or the Android activity is in the
/// background; work that only feeds the UI waits for it to come back.
@Riverpod(keepAlive: true)
class AppVisible extends _$AppVisible with AutoDisposeNotifierMixin {
  var _shown = true;

  @override
  bool build() {
    ref.listen(screensSeenProvider, (_, _) => _publish());
    return _shown && ref.read(screensSeenProvider);
  }

  set shown(bool shown) {
    _shown = shown;
    _publish();
  }

  void _publish() {
    value = _shown && ref.read(screensSeenProvider);
  }
}

extension RefreshWhileVisible on Ref {
  void refreshWhileVisible(Duration wait) {
    final timer = read(appVisibleProvider) ? Timer(wait, invalidateSelf) : null;
    onDispose(() => timer?.cancel());
    listen(
      appVisibleProvider,
      (_, visible) => visible ? invalidateSelf() : timer?.cancel(),
    );
  }
}

@Riverpod(keepAlive: true)
class ScreensSeen extends _$ScreensSeen with AutoDisposeNotifierMixin {
  @override
  bool build() {
    return true;
  }
}

@Riverpod(keepAlive: true)
class ViewSize extends _$ViewSize with AutoDisposeNotifierMixin {
  @override
  Size build() {
    return Size.zero;
  }
}

@Riverpod(keepAlive: true)
class SideWidth extends _$SideWidth with AutoDisposeNotifierMixin {
  @override
  double build() {
    return 0;
  }
}

/// The opacity the sidebar keeps its own color at over the backdrop the native
/// window draws behind the content, or null while it draws none.
@Riverpod(keepAlive: true)
class WindowBlur extends _$WindowBlur with AutoDisposeNotifierMixin {
  @override
  double? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
double viewWidth(Ref ref) {
  return ref.watch(viewSizeProvider).width;
}

@Riverpod(keepAlive: true)
ViewMode viewMode(Ref ref) {
  return getViewMode(ref.watch(viewWidthProvider));
}

@Riverpod(keepAlive: true)
bool isMobileView(Ref ref) {
  return ref.watch(viewModeProvider) == ViewMode.mobile;
}

@Riverpod(keepAlive: true)
class Init extends _$Init with AutoDisposeNotifierMixin {
  @override
  bool build() {
    return false;
  }
}

@Riverpod(keepAlive: true)
class CurrentPageLabel extends _$CurrentPageLabel
    with AutoDisposeNotifierMixin {
  @override
  PageLabel build() {
    return PageLabel.dashboard;
  }

  void toPage(PageLabel pageLabel) {
    value = pageLabel;
  }

  void toProfiles() {
    toPage(PageLabel.profiles);
  }
}

@Riverpod(keepAlive: true)
class SortNum extends _$SortNum with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }

  int add() => state++;
}

@Riverpod(keepAlive: true)
class Version extends _$Version with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }
}

@Riverpod(keepAlive: true)
class Groups extends _$Groups with AutoDisposeNotifierMixin {
  @override
  List<Group> build() {
    return [];
  }
}

/// Why the last listing of the groups failed, null once there is one.
@Riverpod(keepAlive: true)
class GroupsFailure extends _$GroupsFailure with AutoDisposeNotifierMixin {
  @override
  Object? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
class DelayDataSource extends _$DelayDataSource with AutoDisposeNotifierMixin {
  DelayMap? _owned;
  DelayMap? _published;

  @override
  DelayMap build() {
    return {};
  }

  /// Publishes a live view, so a dependent that keeps the map must copy it.
  void setDelays(Iterable<Delay> delays) {
    final delayMap = _ownedDelayMap();
    var changed = false;
    for (final delay in delays) {
      if (delayMap[delay.url]?[delay.name] == delay.value) continue;
      (delayMap[delay.url] ??= {})[delay.name] = delay.value;
      changed = true;
    }
    if (changed) {
      value = _published = UnmodifiableMapView(delayMap);
    }
  }

  DelayMap _ownedDelayMap() {
    final owned = _owned;
    if (owned != null && identical(state, _published)) {
      return owned;
    }
    return _owned = {
      for (final entry in state.entries) entry.key: {...entry.value},
    };
  }
}

/// By delay test, the proxy each group stood for when the answer came, of the
/// proxies that go out through another.
@Riverpod(keepAlive: true)
class TestedPicks extends _$TestedPicks with AutoDisposeNotifierMixin {
  @override
  Map<String, Map<String, String>> build() => const {};
}

@Riverpod(keepAlive: true)
class PendingDelayTests extends _$PendingDelayTests
    with AutoDisposeNotifierMixin {
  final Map<String, DelayTestPhase> _phases = {};

  @override
  Map<String, DelayTestPhase> build() {
    return const <String, DelayTestPhase>{};
  }

  void queue(Iterable<String> keys) {
    if (keys.isEmpty) {
      return;
    }
    for (final key in keys) {
      _phases[key] = DelayTestPhase.queued;
    }
    _publish();
  }

  void start(String key) {
    _phases[key] = DelayTestPhase.running;
    _publish();
  }

  void finish(String key) {
    if (_phases.remove(key) != null) {
      _publish();
    }
  }

  void clear() {
    if (_phases.isEmpty) {
      return;
    }
    _phases.clear();
    _publish();
  }

  // A copy per publish would make a run over n nodes O(n²). The view is live,
  // so a dependent selects what it needs instead of keeping the map.
  void _publish() {
    value = UnmodifiableMapView(_phases);
  }
}

@Riverpod(keepAlive: true)
class DelayTestingGroups extends _$DelayTestingGroups
    with AutoDisposeNotifierMixin {
  @override
  Set<String> build() {
    return const <String>{};
  }

  bool start(String groupName) {
    if (value.contains(groupName)) {
      return false;
    }
    value = {...value, groupName};
    return true;
  }

  void stop(String groupName) {
    if (!value.contains(groupName)) {
      return;
    }
    value = {...value}..remove(groupName);
  }
}

@Riverpod(keepAlive: true)
class HotKeyFailures extends _$HotKeyFailures with AutoDisposeNotifierMixin {
  @override
  Map<String, String> build() => followTopic(
    ref,
    hotkeysTopic,
    usual: const {},
    show: (failures) => state = failures,
  );
}

@Riverpod(keepAlive: true)
class HotKeyRecording extends _$HotKeyRecording with AutoDisposeNotifierMixin {
  @override
  bool build() {
    return false;
  }
}

@Riverpod(name: 'coreStatusProvider', keepAlive: true)
class _CoreStatus extends _$CoreStatus with AutoDisposeNotifierMixin {
  @override
  CoreStatus build() {
    final (core, _, _) = followRun(
      ref,
      (run) => (run.core, run.session, run.stoppedBy),
      (told) => state = told.$1,
    );
    // The window is there before the host is told to begin.
    ref.listen(initProvider, (_, _) => state = ref.read(runStateProvider).core);
    final isToBegin =
        core == CoreStatus.disconnected &&
        !ref.read(initProvider) &&
        ref.read(coreHostingProvider) is! TunnelHosting;
    return isToBegin ? CoreStatus.connecting : core;
  }
}

/// How many Core sessions have ended; each session numbers its connections
/// and requests from one again.
@Riverpod(keepAlive: true)
class EndedCoreSessions extends _$EndedCoreSessions {
  @override
  int build() {
    ref.listen(coreStatusProvider, (previous, next) {
      if (previous == CoreStatus.connected && next != CoreStatus.connected) {
        state++;
      }
    });
    return 0;
  }
}

@riverpod
class Query extends _$Query with AutoDisposeNotifierMixin {
  @override
  String build(QueryTag tag) {
    return '';
  }
}

@Riverpod(keepAlive: true)
class Loading extends _$Loading with AutoDisposeNotifierMixin {
  DateTime? _start;
  Timer? _timer;

  @override
  bool build(LoadingTag tag) {
    ref.onDispose(() {
      _timer?.cancel();
    });
    return false;
  }

  void start() {
    _timer?.cancel();
    _timer = null;
    _start = DateTime.now();
    value = true;
  }

  Future<void> stop() async {
    if (_start == null) {
      value = false;
      return;
    }
    final startedAt = _start!;
    final elapsed = DateTime.now().difference(_start!).inMilliseconds;
    const minDuration = 1000;
    if (elapsed >= minDuration) {
      value = false;
      return;
    }
    _timer = Timer(Duration(milliseconds: minDuration - elapsed), () {
      if (_start != startedAt) {
        return;
      }
      value = false;
    });
  }
}

@Riverpod(keepAlive: true)
class UpdatingKeys extends _$UpdatingKeys {
  Set<String> _ofHost = const {};
  final _operations = <String, Set<int>>{};
  int _operation = 0;

  @override
  Set<String> build() {
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        _discard(_operations.keys.toList());
      }
    });
    return _ofHost = followTopic(
      ref,
      updatingTopic,
      usual: const <String>[],
      show: (keys) {
        _ofHost = keys.toSet();
        _show();
      },
    ).toSet();
  }

  void _show() {
    final next = {..._ofHost, ..._operations.keys};
    if (!setEquals(next, state)) {
      state = next;
    }
  }

  int start(String key) {
    final operation = ++_operation;
    _operations.putIfAbsent(key, () => <int>{}).add(operation);
    _show();
    return operation;
  }

  void stop(String key, int operation) {
    final operations = _operations[key];
    if (operations == null) {
      return;
    }
    operations.remove(operation);
    if (operations.isNotEmpty) {
      return;
    }
    _discard([key]);
  }

  void stopKeys(Iterable<String> keys) {
    _discard(keys.toList());
  }

  /// Not one the host shows.
  bool isOwn(String key) => _operations.containsKey(key);

  void _discard(List<String> keys) {
    for (final key in keys) {
      _operations.remove(key);
    }
    _show();
  }
}

@Riverpod(keepAlive: true)
KeptScrolls keptScrolls(Ref ref) => KeptScrolls();

/// Why the last download of each geo file failed, until another starts or the
/// Core goes.
@Riverpod(keepAlive: true)
class GeoFailures extends _$GeoFailures {
  @override
  Map<GeoResource, String> build() => const {};

  void put(GeoResource geoResource, String reason) =>
      state = {...state, geoResource: reason};

  void clear(GeoResource geoResource) {
    if (state.containsKey(geoResource)) {
      state = {...state}..remove(geoResource);
    }
  }

  void clearAll() => state = const {};
}

@riverpod
bool isUpdating(Ref ref, String name) {
  return ref.watch(updatingKeysProvider).contains(name);
}

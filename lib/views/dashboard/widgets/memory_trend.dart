part of 'memory_info.dart';

typedef _ChartPoint = ({int id, DateTime time, int bytes});

const _breakdownInterval = Duration(seconds: 30);
const _steadyTrendInterval = Duration(seconds: 5);
const _maxChartPoints = 40;
const _window = Duration(hours: 1);

enum _Cadence {
  trend(_steadyTrendInterval),
  breakdown(_breakdownInterval);

  const _Cadence(this.maxInterval);

  final Duration maxInterval;

  DateTime next(DateTime? origin, DateTime time) {
    if (origin == null || time.isBefore(origin)) {
      return time.add(this == trend ? const Duration(seconds: 1) : maxInterval);
    }
    final elapsed = time.difference(origin).inSeconds;
    if (this == breakdown) {
      final step = _breakdownInterval.inSeconds;
      return origin.add(Duration(seconds: (elapsed ~/ step + 1) * step));
    }
    if (elapsed < 10) {
      return origin.add(Duration(seconds: elapsed + 1));
    }
    if (elapsed < 30) {
      return origin.add(Duration(seconds: 10 + ((elapsed - 10) ~/ 2 + 1) * 2));
    }
    if (elapsed < 60) {
      return origin.add(Duration(seconds: 30 + ((elapsed - 30) ~/ 3 + 1) * 3));
    }
    return origin.add(Duration(seconds: 60 + ((elapsed - 60) ~/ 5 + 1) * 5));
  }
}

typedef _ReadStart = ({DateTime time, _Cadence cadence});
typedef _Reading = ({MemorySnapshot sample, StatsView view});
typedef _Diagnostics = ({CoreMemoryStats stats, StatsView view});
typedef _Trend = ({
  int session,
  _Diagnostics? diagnostics,
  List<_ChartPoint> chart,
  Duration span,
  MemorySnapshot? current,
});

const _emptyTrend = (
  session: 0,
  diagnostics: null,
  current: null,
  chart: <_ChartPoint>[],
  span: Duration.zero,
);

final _historyProvider = NotifierProvider<_MemoryHistory, _Trend>(
  _MemoryHistory.new,
);

class _MemoryHistory extends Notifier<_Trend> with WidgetsBindingObserver {
  final chart = ListQueue<_ChartPoint>();
  int _nextPointId = 1;
  MemorySnapshot? _latest;
  _ReadStart? _lastRead;
  DateTime? _start;
  var _isContinuous = false;

  @override
  _Trend build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    ref.listen(
      coreStatusProvider.select((s) => s == CoreStatus.connected),
      (_, _) => _resetSession(),
    );
    return _emptyTrend;
  }

  void _clearSamples() {
    chart.clear();
    _latest = null;
    _lastRead = null;
    _start = null;
    _isContinuous = false;
  }

  void _resetSession() {
    _clearSamples();
    state = (
      session: state.session + 1,
      diagnostics: null,
      current: null,
      chart: const [],
      span: Duration.zero,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _clearIfTurnedBack(clock.now());
    } else {
      _isContinuous = false;
    }
  }

  bool get firstPoint => chart.length <= 1;

  Duration delay(_Cadence cadence) {
    final last = _lastRead;
    if (last == null) return cadence.maxInterval;
    final now = clock.now();
    final anchor = last.cadence == cadence || chart.isEmpty ? last.time : now;
    _lastRead = (time: anchor, cadence: cadence);
    final remaining = cadence.next(_start, anchor).difference(now);
    if (remaining > cadence.maxInterval) {
      return cadence.maxInterval;
    }
    if (remaining.isNegative) return Duration.zero;
    return Duration(
      milliseconds:
          (remaining.inMicroseconds / Duration.microsecondsPerMillisecond)
              .ceil(),
    );
  }

  bool _skipped(DateTime now) {
    final last = _lastRead;
    if (last == null) return false;
    final due = last.cadence.next(_start, last.time);
    return !now.isBefore(last.cadence.next(_start, due));
  }

  ({int total, int? coreTotal})? get baseline {
    final latest = chart.lastOrNull;
    final now = clock.now();
    if (!_isContinuous ||
        latest == null ||
        !_inWindow(latest.time, now) ||
        _skipped(now)) {
      return null;
    }
    return (total: latest.bytes, coreTotal: _latest?.coreTotal);
  }

  bool _inWindow(DateTime time, DateTime now) =>
      !time.isAfter(now) && now.difference(time) <= _window;

  void _clearIfTurnedBack(DateTime now) {
    if (chart.isNotEmpty && now.isBefore(chart.last.time)) _clearSamples();
  }

  _ReadStart begin(_Cadence cadence) => (time: clock.now(), cadence: cadence);

  MemorySnapshot? complete(_ReadStart read, MemorySnapshot? sample) {
    final now = clock.now();
    final time = read.time;
    _clearIfTurnedBack(time.isBefore(now) ? time : now);
    _lastRead = read;
    if (sample == null || !_inWindow(time, now)) {
      _isContinuous = false;
      return null;
    }
    _start ??= time;
    _latest = sample;
    final total = sample.total;
    if (total == null) {
      _isContinuous = false;
      return sample;
    }
    final previous = chart.lastOrNull?.time == time ? chart.removeLast() : null;
    final point = (
      id: previous?.id ?? _nextPointId++,
      time: time,
      bytes: total,
    );
    if (chart.length == _maxChartPoints) chart.removeFirst();
    chart.addLast(point);
    _isContinuous = true;
    return sample;
  }

  _Diagnostics? _diagnostics(_Reading reading) {
    final previous = state.diagnostics;
    final core = reading.sample.core;
    if (core == null || core == CoreMemoryStats(rss: core.rss)) return previous;
    final view =
        reading.view == StatsView.detail &&
            (core.connections != null || core.runtime != null)
        ? StatsView.detail
        : StatsView.summary;
    final last = previous?.stats;
    if (last == null) return (stats: core, view: view);

    final network = core.connections;
    final rules = core.mainTableBytes != null || core.mainCount != null;
    final mitm = core.captureBytes != null || core.bodyBytes != null;
    return (
      stats: core.copyWith(
        sharedIdleBytes:
            core.sharedIdleBytes ??
            (network == null ? null : last.sharedIdleBytes),
        connections: network == null
            ? core.sharedIdleBytes == null
                  ? null
                  : last.connections
            : (
                open: network.open ?? last.connections?.open,
                udpFlows: network.udpFlows ?? last.connections?.udpFlows,
                natSlots: network.natSlots ?? last.connections?.natSlots,
              ),
        mainTableBytes:
            core.mainTableBytes ?? (rules ? last.mainTableBytes : null),
        mainCount: core.mainCount ?? (rules ? last.mainCount : null),
        mainCache: core.mainCache ?? (rules ? last.mainCache : null),
        captureBytes: core.captureBytes ?? (mitm ? last.captureBytes : null),
        bodyBytes: core.bodyBytes ?? (mitm ? last.bodyBytes : null),
        quickJsBytes: core.quickJsBytes ?? (mitm ? last.quickJsBytes : null),
        quickJsSlots: core.quickJsSlots ?? (mitm ? last.quickJsSlots : null),
        jqTreeBytes: core.jqTreeBytes ?? (mitm ? last.jqTreeBytes : null),
        jqSlots: core.jqSlots ?? (mitm ? last.jqSlots : null),
      ),
      view: view,
    );
  }

  void publish(_Reading reading) {
    final latest = _latest;
    if (latest == null) return;
    state = (
      session: state.session,
      diagnostics: _diagnostics(reading),
      current: MemorySnapshot(app: latest.app, coreTotal: latest.coreTotal),
      chart: List.unmodifiable(chart),
      span: chart.isEmpty
          ? Duration.zero
          : chart.last.time.difference(chart.first.time),
    );
  }
}

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/records.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';

/// Streams by name, some of them held back while the app is away.
class Feeds {
  final WidgetRef ref;
  final Set<String> _pausedAway;

  final _feeds = <String, StreamSubscription<Object?>>{};
  bool _away = false;

  Feeds(this.ref, this._pausedAway);

  bool has(String name) => _feeds.containsKey(name);

  void open<T>(String name, Stream<T> stream, void Function(T value) onData) {
    close(name);
    _feeds[name] = stream.listen(
      (value) {
        if (ref.context.mounted) {
          onData(value);
        }
      },
      onError: (Object error) => commonPrint.log(
        '$name feed: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      ),
    );
    if (_away && _pausedAway.contains(name)) {
      _feeds[name]!.pause();
    }
  }

  void close(String name) => unawaited(_feeds.remove(name)?.cancel());

  void closeAll() => _feeds.keys.toList().forEach(close);

  set away(bool away) {
    if (away == _away) {
      return;
    }
    _away = away;
    for (final name in _pausedAway) {
      if (away) {
        _feeds[name]?.pause();
      } else {
        _feeds[name]?.resume();
      }
    }
  }
}

/// Fills the lists of connections, DNS queries and log lines.
sealed class RecordFeed {
  static const _hosts = 'records';

  final WidgetRef ref;
  final Feeds _feeds;
  var _shownSince = 0;
  bool _away = false;

  RecordFeed._(this.ref, this._feeds);

  factory RecordFeed(WidgetRef ref, Feeds feeds) =>
      ref.read(coreHostingProvider) is ChildProcessHosting
      ? HostRecords._(ref, feeds)
      : CoreRecords._(ref, feeds);

  ConnectionBook get _book => ref.read(connectionBookProvider);

  Requests get _requests => ref.read(requestsProvider.notifier);

  DnsQueries get _queries => ref.read(dnsQueriesProvider.notifier);

  Logs get _logs => ref.read(logsProvider.notifier);

  void open() {
    _shownSince = DateTime.now().millisecondsSinceEpoch;
    _feeds.open(_hosts, host.client.records(), (frame) {
      if (frame.snapshot case final records?) {
        _replace(records);
      }
      frame.events.forEach(_change);
    });
  }

  set away(bool away) {
    if (away == _away) {
      return;
    }
    _away = away;
  }

  void connected() {}

  void disconnected() {}

  void logSwitched() {}

  void _replace(Records records) {
    _book.replace(records.open);
    _requests.update(
      (log) => log.reread([
        ...records.closed,
        ..._book.read().trackers,
      ], DateTime.now()),
    );
    _queries.value = FixedList(maxDnsQueriesLength, list: records.queries);
    _list(records.lines);
    _count(records.connectionCount, records.queryCount);
  }

  void _change(JsonMap change) {
    switch (change) {
      case {
        'kind': 'connections',
        'change': final JsonMap delta,
        'dropped': final int dropped,
      }:
        _connections(
          ConnectionsChanged(ConnectionDelta.fromJson(delta), dropped: dropped),
        );
      case {
        'kind': 'queries',
        'entries': final Object entries,
        'dropped': final int dropped,
      }:
        _asked(rowsOf(entries, dnsQueryOf), dropped);
      case {
        'kind': 'lines',
        'entries': final Object entries,
        'own': final bool own,
      }:
        _said(rowsOf(entries, LogEntry.fromJson), own: own);
      case {'kind': 'ended'}:
        _end();
      case {'kind': 'startedOver'}:
        _startOver();
      case {'kind': 'cleared'}:
        _clear();
      default:
        throw FormatException('not a change of the records', change);
    }
  }

  void _connections(ConnectionUpdate update) {
    final change = _book.apply(update);
    _requests.update((log) {
      final next = log.open(change.opened).updateTraffic(change.counters);
      return change.closed.isEmpty
          ? next
          : next.close(change.closed, DateTime.now(), ends: change.ended);
    });
    final dropped = update is ConnectionsChanged ? update.dropped : 0;
    final count = change.opened.length + dropped;
    if (count > 0) {
      ref.read(requestCountProvider.notifier).update((total) => total + count);
    }
  }

  void _asked(List<DnsQuery> entries, int dropped) {
    _queries.addQueries(entries);
    ref
        .read(dnsQueryCountProvider.notifier)
        .update((count) => count + entries.length + dropped);
  }

  void _list(List<LogEntry> lines) =>
      _logs.value = FixedList(maxLogsLength, list: lines.map(logOf).toList());

  void _said(List<LogEntry> entries, {bool own = false}) {
    _logs.addLogs(entries.map(logOf));
    for (final entry in own ? const <LogEntry>[] : entries) {
      if (entry.level == LogLevel.error.name && entry.time >= _shownSince) {
        throttler.call(
          FunctionTag.coreErrorNotifier,
          () => dialogs.showBanner(
            coreLogMessage(entry.text, currentAppLocalizations),
            level: BannerLevel.error,
          ),
          duration: const Duration(seconds: 3),
          fire: true,
        );
        break;
      }
    }
  }

  /// The Core is gone, and every connection with it.
  void _end() {
    _book.clear();
    _requests.closeAll();
  }

  /// Another Core numbers its connections and queries anew.
  void _startOver() {
    _book.clear();
    _requests.startOver();
    _queries.startOver();
  }

  /// Another profile leaves only the open connections.
  void _clear() {
    _requests.value = ConnectionLog(
      maxRequestsLength,
    ).open(_book.read().trackers);
    _queries.startOver();
    _logs.value = FixedList(maxLogsLength);
    _count(0, 0);
  }

  void _count(int connections, int queries) {
    ref.read(requestCountProvider.notifier).value = connections;
    ref.read(dnsQueryCountProvider.notifier).value = queries;
  }
}

/// The host keeps them, and gives all it has each time the app comes back.
final class HostRecords extends RecordFeed {
  HostRecords._(super.ref, super.feeds) : super._();

  @override
  set away(bool away) {
    if (away == _away) {
      return;
    }
    super.away = away;
    away ? _feeds.close(RecordFeed._hosts) : open();
  }
}

/// The app keeps them, and the Core holds back what comes while it is away. The
/// host has only the lines that are not the Core's.
final class CoreRecords extends RecordFeed {
  static const pausedAway = {'connections', 'dns', 'logs'};

  /// The start of the run its feeds are of.
  DateTime? _servedRun;

  /// The host does not have these.
  final _coreLines = FixedList<LogEntry>(maxLogsLength);

  CoreRecords._(super.ref, super.feeds) : super._();

  @override
  set away(bool away) {
    if (_away && !away) {
      _shownSince = DateTime.now().millisecondsSinceEpoch;
    }
    super.away = away;
  }

  CoreApi get _api => ref.read(coreHandlerProvider).api;

  /// The system runs the Core, which goes on while the session is away.
  bool get _isSameRun {
    final startedAt = ref.read(runStateProvider).startedAt;
    return startedAt != null && startedAt == _servedRun;
  }

  @override
  void _replace(Records records) {
    final lines = [..._coreLines.list, ...records.lines];
    mergeSort(lines, compare: (a, b) => a.time.compareTo(b.time));
    _list(lines);
  }

  @override
  void _said(List<LogEntry> entries, {bool own = false}) {
    if (!own) {
      _coreLines.appendAll(entries);
    }
    super._said(entries, own: own);
  }

  @override
  void _clear() {
    _coreLines.clear();
    super._clear();
  }

  @override
  void connected() {
    if (!_isSameRun) {
      _startOver();
    }
    _servedRun = ref.read(runStateProvider).startedAt;
    _feeds
      ..open(
        'dns',
        _api.watchDns(),
        (batch) => _asked(batch.entries, batch.dropped),
      )
      ..open(
        'connections',
        _api.watchConnections(maxBatchMs: recordsGatheredMs, counters: false),
        _connections,
      );
    logSwitched();
  }

  @override
  void disconnected() {
    pausedAway.forEach(_feeds.close);
    if (!_isSameRun) {
      _end();
    }
  }

  @override
  void logSwitched() {
    if (ref.read(coreStatusProvider) == CoreStatus.connected &&
        ref.read(appSettingProvider).openLogs) {
      _feeds.open('logs', _api.watchLogs(), _said);
    } else {
      _feeds.close('logs');
    }
  }
}

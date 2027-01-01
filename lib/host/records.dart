import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';

import 'host_client.dart';
import 'state_rows.dart';

/// All the host has, those that closed in the order they did.
typedef Records = ({
  List<TrackerInfo> open,
  List<TrackerInfo> closed,
  List<DnsQuery> queries,
  List<LogEntry> lines,
  int connectionCount,
  int queryCount,
});

Records _recordsOf(Object? answer) {
  final json = answer! as JsonMap;
  return (
    open: rowsOf(json['open'], trackerOf),
    closed: rowsOf(json['closed'], _closedOf),
    queries: rowsOf(json['queries'], dnsQueryOf),
    lines: rowsOf(json['lines'], LogEntry.fromJson),
    connectionCount: json['connectionCount'] as int,
    queryCount: json['queryCount'] as int,
  );
}

TrackerInfo _closedOf(JsonMap json) {
  final tracker = trackerOf(json['info'] as JsonMap);
  final total = json['total'] as JsonMap?;
  final end = json['end'] as JsonMap?;
  return tracker.copyWith(
    upload: total?['upload'] as int? ?? tracker.upload,
    download: total?['download'] as int? ?? tracker.download,
    closedAt: DateTime.fromMillisecondsSinceEpoch(json['closedAt'] as int),
    end: end == null ? null : connectionEndOf(end),
  );
}

extension RecordCommands on HostClient {
  /// On a phone, of the lines only that are not the Core's.
  Stream<WatchFrame<Records, JsonMap>> records() => watch(
    'records.watch',
    decodeSnapshot: _recordsOf,
    decodeEvent: (change) => change,
  );
}

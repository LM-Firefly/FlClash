import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/generated/host_api.dart'
    show MeshState, ProviderKind;
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

export 'package:fl_clash/host/generated/host_api.dart'
    show MeshState, ProviderKind;

part 'event_dto.dart';
part 'lookup_dto.dart';
part 'mapping.dart';
part 'mesh_dto.dart';
part 'module_dto.dart';

typedef JsonMap = Map<String, Object?>;

JsonMap _map(Object? value) =>
    value is JsonMap ? value : Map<String, Object?>.from(value as Map);

List<String> _strings(Object? value) => [
  for (final item in value as List? ?? const []) item as String,
];

List<T> _list<T>(Object? value, T Function(JsonMap json) decode) => [
  for (final item in value as List? ?? const []) decode(_map(item)),
];

JsonMap? _optionalMap(Object? value) => value == null ? null : _map(value);

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return fallback;
}

/// What the answer to a session's hello says of the session itself.
abstract interface class SessionHello {
  int get maxMessage;
}

enum StatsView { summary, detail }

Map<int, String> indexedIssuesOf(JsonMap json) => {
  for (final item in json['issues'] as List? ?? const [])
    (item as Map)['index'] as int: item['message'] as String,
};

@immutable
class NodeInfo {
  final String name;
  final String type;
  final String? provider;
  final String? dialerProxy;

  /// Why it cannot be used, in the Core's words.
  final String? unavailable;

  const NodeInfo({
    required this.name,
    required this.type,
    this.provider,
    this.dialerProxy,
    this.unavailable,
  });

  factory NodeInfo.fromJson(JsonMap json) => NodeInfo(
    name: json['name'] as String,
    type: json['type'] as String,
    provider: json['provider'] as String?,
    dialerProxy: json['dialerProxy'] as String?,
    unavailable: json['unavailable'] as String?,
  );
}

@immutable
class GroupInfo {
  final String name;
  final String type;
  final String? now;
  final List<String>? all;
  final String testUrl;
  final bool hidden;
  final String icon;

  const GroupInfo({
    required this.name,
    required this.type,
    this.now,
    this.all,
    required this.testUrl,
    required this.hidden,
    required this.icon,
  });

  factory GroupInfo.fromJson(JsonMap json) => GroupInfo(
    name: json['name'] as String,
    type: json['type'] as String,
    now: json['now'] as String?,
    all: json['all'] == null ? null : _strings(json['all']),
    testUrl: json['testUrl'] as String,
    hidden: json['hidden'] as bool,
    icon: json['icon'] as String,
  );
}

@immutable
class ProxyGroupsDto {
  final List<String> order;
  final List<GroupInfo> groups;
  final List<NodeInfo> nodes;

  const ProxyGroupsDto({
    this.order = const [],
    this.groups = const [],
    this.nodes = const [],
  });

  factory ProxyGroupsDto.fromJson(JsonMap json) => ProxyGroupsDto(
    order: _strings(json['order']),
    groups: _list(json['groups'], GroupInfo.fromJson),
    nodes: _list(json['nodes'], NodeInfo.fromJson),
  );
}

@immutable
class ProxyDelta {
  final List<String>? order;
  final List<GroupInfo> groups;
  final List<NodeInfo> nodes;
  final List<String> removed;

  const ProxyDelta({
    this.order,
    this.groups = const [],
    this.nodes = const [],
    this.removed = const [],
  });

  factory ProxyDelta.fromJson(JsonMap json) => ProxyDelta(
    order: json['order'] == null ? null : _strings(json['order']),
    groups: _list(json['groups'], GroupInfo.fromJson),
    nodes: _list(json['nodes'], NodeInfo.fromJson),
    removed: _strings(json['removed']),
  );
}

@immutable
class TrafficSample {
  final int up;
  final int down;
  final int totalUp;
  final int totalDown;

  const TrafficSample({
    required this.up,
    required this.down,
    required this.totalUp,
    required this.totalDown,
  });

  factory TrafficSample.fromJson(JsonMap json) => TrafficSample(
    up: json['up'] as int,
    down: json['down'] as int,
    totalUp: json['totalUp'] as int,
    totalDown: json['totalDown'] as int,
  );
}

@immutable
class ConnectionCounter {
  final int id;
  final int upload;
  final int download;

  const ConnectionCounter({
    required this.id,
    required this.upload,
    required this.download,
  });

  factory ConnectionCounter.fromJson(JsonMap json) => ConnectionCounter(
    id: json['id'] as int,
    upload: json['upload'] as int,
    download: json['download'] as int,
  );
}

@immutable
class ConnectionSnapshot {
  final List<TrackerInfo> connections;

  const ConnectionSnapshot(this.connections);

  factory ConnectionSnapshot.fromJson(JsonMap json) =>
      ConnectionSnapshot(_list(json['connections'], trackerOf));
}

@immutable
class ConnectionDelta {
  final List<TrackerInfo> opened;
  final List<int> closed;
  final List<ConnectionCounter> counters;
  final Map<int, ConnectionEnd> ended;

  const ConnectionDelta({
    this.opened = const [],
    this.closed = const [],
    this.counters = const [],
    this.ended = const {},
  });

  factory ConnectionDelta.fromJson(JsonMap json) => ConnectionDelta(
    opened: _list(json['opened'], trackerOf),
    closed: [for (final id in json['closed'] as List? ?? const []) id as int],
    counters: _list(json['counters'], ConnectionCounter.fromJson),
    ended: {
      for (final end in json['ended'] as List? ?? const [])
        (end as Map)['id'] as int: connectionEndOf(_map(end)),
    },
  );
}

@immutable
class LogEntry {
  final String level;
  final int time;
  final String text;

  const LogEntry({required this.level, required this.time, required this.text});

  factory LogEntry.fromJson(JsonMap json) => LogEntry(
    level: json['level'] as String,
    time: json['time'] as int,
    text: json['text'] as String,
  );
}

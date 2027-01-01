import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/search.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:system/system.dart' show installedApps;

part 'generated/usage.g.dart';

const _topCount = 5;

const usageAllLimit = 2000;

/// The host that cannot tell which app a connection is of has none to rank.
@riverpod
List<UsageDimension> usageDimensions(Ref ref) => [
  if (ref.watch(hostFeaturesProvider).contains(HostFeature.processRules))
    UsageDimension.app,
  UsageDimension.domain,
  UsageDimension.node,
];

/// A label with nothing to show is no label, so the package name stands.
@visibleForTesting
String? usableLabel(String? label) {
  final text = label?.trim();
  return text == null || text.isEmpty ? null : text;
}

/// Only Android records an app by package name, which has a label to show.
@riverpod
Future<String?> appLabel(Ref ref, String name) async {
  if (name.isEmpty) {
    return null;
  }
  try {
    return usableLabel(await installedApps?.label(name));
  } on PlatformException {
    return null;
  }
}

String usageShownName(
  AppLocalizations l,
  UsageDimension dimension,
  String name, {
  String? label,
}) {
  if (name.isEmpty) {
    return dimension == UsageDimension.app ? l.unknown : l.other;
  }
  if (dimension == UsageDimension.node && name == 'DIRECT') {
    return l.direct;
  }
  return label ?? name;
}

typedef UsageTop = ({List<UsageRank> rows, int count});

/// One sum for each bar of [range].
@riverpod
Stream<List<UsageSum>> usageBars(Ref ref, UsageRange range) {
  return host.watchUsage(() async {
    if (range.period == UsagePeriod.day) {
      final hours = await host.client.usageHours(range.from);
      return [
        for (var hour = 0; hour < range.barCount; hour++)
          hours[hour] ?? const UsageSum(),
      ];
    }
    final days = await host.client.usageDays(range.from, range.to);
    return [
      for (var index = 0; index < range.barCount; index++)
        days[usageDay(range.dateOfBar(index))] ?? const UsageSum(),
    ];
  });
}

@riverpod
Stream<UsageTop> usageTop(Ref ref, UsageDimension dimension, int from, int to) {
  return host.watchUsage(() async {
    final rows = await host.client.usageRanking(
      dimension,
      from,
      to,
      limit: _topCount,
    );
    final count = rows.length < _topCount
        ? rows.length
        : await host.client.usageNameCount(dimension, from, to);
    return (rows: rows, count: count);
  });
}

/// How many names each ranking of [from] to [to] has.
@riverpod
Stream<Map<UsageDimension, int>> usageCounts(Ref ref, int from, int to) {
  final dimensions = ref.watch(usageDimensionsProvider);
  return host.watchUsage(
    () async => Map.fromIterables(
      dimensions,
      await Future.wait([
        for (final dimension in dimensions)
          host.client.usageNameCount(dimension, from, to),
      ]),
    ),
  );
}

typedef UsageDetail = ({
  UsageSum sum,
  int share,
  List<UsageSum> bars,
  List<(UsageDimension, List<UsageRank>)> parts,
});

List<UsageDimension> usageDetailDimensions(UsageDimension dimension) =>
    switch (dimension) {
      UsageDimension.app => const [UsageDimension.domain, UsageDimension.node],
      UsageDimension.domain => const [
        UsageDimension.app,
        UsageDimension.host,
        UsageDimension.node,
      ],
      UsageDimension.host ||
      UsageDimension.node => const [UsageDimension.app, UsageDimension.domain],
    };

UsageSum usageSumOf(Iterable<UsageSum> sums) =>
    sums.fold(const UsageSum(), (total, sum) => total + sum);

/// The numbers and rankings are of [from] to [to], one day of [range] or all
/// of it; the bars are always the whole range, which a day's has none of.
@riverpod
Stream<UsageDetail> usageDetail(
  Ref ref,
  UsageDimension dimension,
  String name,
  UsageRange range,
  int from,
  int to,
) {
  final item = UsageItem(dimension: dimension, name: name);
  final namesApps = ref
      .watch(usageDimensionsProvider)
      .contains(UsageDimension.app);
  return host.watchUsage(() async {
    final reads = (
      host.client.usageDays(range.from, range.to, within: item),
      host.client.usageDays(from, to),
      Future.wait([
        for (final other in usageDetailDimensions(dimension))
          if (namesApps || other != UsageDimension.app)
            host.client
                .usageRanking(other, from, to, within: item, limit: _topCount)
                .then((rows) => (other, rows)),
      ]),
    );
    // Fails with the error itself, which the wait of a record wraps.
    await Future.wait<void>([reads.$1, reads.$2, reads.$3]);
    final (days, all, parts) = (await reads.$1, await reads.$2, await reads.$3);
    final sum = usageSumOf([
      for (final MapEntry(:key, :value) in days.entries)
        if (key >= from && key <= to) value,
    ]);
    final total = usageSumOf(all.values).total;
    return (
      sum: sum,
      share: sum.total == 0 || total == 0
          ? 0
          : math.max(1, (sum.total * 200 + total) ~/ (total * 2)),
      bars: range.period == UsagePeriod.day
          ? const <UsageSum>[]
          : [
              for (var index = 0; index < range.barCount; index++)
                days[usageDay(range.dateOfBar(index))] ?? const UsageSum(),
            ],
      parts: [
        for (final (other, rows) in parts)
          if (rows.any(
            (row) => other != UsageDimension.host || row.name.isNotEmpty,
          ))
            (other, rows),
      ],
    );
  });
}

@riverpod
Stream<UsageSum> usageTotal(Ref ref, int from, int to) {
  return host.watchUsage(
    () async => usageSumOf((await host.client.usageDays(from, to)).values),
  );
}

Duration? _noRetry(int retryCount, Object error) => null;

typedef UsageAll = ({List<UsageRank> rows, bool more});

/// Domains are searched in the database, which keeps their many names off the
/// UI isolate; apps and nodes are few, and are searched by how they are shown.
/// A failed read stands as an error until the next stored batch reads again.
@Riverpod(retry: _noRetry)
Stream<List<UsageRank>> usageNames(
  Ref ref,
  UsageDimension dimension,
  int from,
  int to,
  String query, {
  UsageOrder order = UsageOrder.total,
  bool ascending = false,
}) {
  final terms = SearchQuery(query).terms;
  return host.watchUsage(
    () => host.client.usageRanking(
      dimension,
      from,
      to,
      terms: terms,
      limit: dimension == UsageDimension.domain ? usageAllLimit + 1 : null,
      order: order,
      ascending: ascending,
    ),
  );
}

@riverpod
AsyncValue<UsageAll> usageAll(
  Ref ref,
  UsageDimension dimension,
  int from,
  int to,
  String query, {
  UsageOrder order = UsageOrder.total,
  bool ascending = false,
}) {
  final search = SearchQuery(query);
  final inDatabase = dimension == UsageDimension.domain || search.isEmpty;
  String shownName(UsageRank row) => usageShownName(
    currentAppLocalizations,
    dimension,
    row.name,
    label: dimension == UsageDimension.app && row.name.isNotEmpty
        ? ref.watch(appLabelProvider(row.name)).value
        : null,
  );
  final names = ref.watch(
    usageNamesProvider(
      dimension,
      from,
      to,
      dimension == UsageDimension.domain ? search.terms.join(' ') : '',
      order: order,
      ascending: ascending,
    ),
  );
  return names.whenData((rows) {
    var kept = inDatabase
        ? rows
        : [
            for (final row in rows)
              if (search.matches([row.name, shownName(row)])) row,
          ];
    // The database knows no label, nor what a translation calls a node.
    if (order == UsageOrder.name && dimension != UsageDimension.domain) {
      final names = {for (final row in kept) row: shownName(row).toLowerCase()};
      final direction = ascending ? 1 : -1;
      kept = kept.sorted((a, b) {
        if (a.name.isEmpty || b.name.isEmpty) {
          return a.name.isEmpty ? 1 : -1;
        }
        return direction * names[a]!.compareTo(names[b]!);
      });
    }
    return (
      rows: kept.length > usageAllLimit ? kept.sublist(0, usageAllLimit) : kept,
      more: kept.length > usageAllLimit,
    );
  });
}

/// The seven days up to [today].
@riverpod
Stream<List<UsageSum>> usageRecent(Ref ref, DateTime today) {
  final dates = [
    for (var back = 6; back >= 0; back--)
      DateTime(today.year, today.month, today.day - back),
  ];
  return host.watchUsage(() async {
    final days = await host.client.usageDays(
      usageDay(dates.first),
      usageDay(dates.last),
    );
    return [for (final date in dates) days[usageDay(date)] ?? const UsageSum()];
  });
}

@riverpod
Stream<McpCalls> mcpCalls(Ref ref) =>
    host.watchUsage(() => host.client.send(HostApi.mcpCalls()));

@riverpod
Stream<bool> usageRecorded(Ref ref) =>
    host.watchUsage(() => host.client.usageRecorded());

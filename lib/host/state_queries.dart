import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/usage.dart';

import 'generated/host_api.dart';
import 'host_client.dart';
import 'state_rows.dart';

List<int> _idsOf(Object? json) => List<int>.from(json! as List);

Map<int, UsageSum> _sumsOf(Object? json) {
  final sums = <int, UsageSum>{};
  for (final row in json! as List) {
    final [key as int, direct as bool, up as int, down as int] = row as List;
    final sum = direct
        ? UsageSum(directUp: up, directDown: down)
        : UsageSum(proxyUp: up, proxyDown: down);
    sums.update(key, (other) => other + sum, ifAbsent: () => sum);
  }
  return sums;
}

UsageRank _rankOf(Object? json) {
  final [name as String, up as int, down as int, direct as int] = json! as List;
  return (name: name, up: up, down: down, direct: direct);
}

typedef OverrideNames = ({
  List<String> ruleSets,
  List<String> dns,
  String? ntp,
});

/// What `services/host` answers for the page that asks, read as it is stored
/// now. The `tables` topic says when to ask again.
extension StateQueries on HostClient {
  Future<T> _read<T>(HostCall<Object?> query, Decoder<T> decode) =>
      call(query.method, params: query.params, decode: decode);

  Future<List<T>> _rows<T>(
    HostCall<Object?> query,
    T Function(JsonMap row) read,
  ) => _read(query, (json) => rowsOf(json, read));

  Future<List<Script>> scripts() => _rows(HostApi.scriptsList(), scriptOf);

  Future<List<ClashProvider>> ruleSets() =>
      _rows(HostApi.ruleSetsList(), ruleSetOf);

  Future<List<MitmModule>> mitmModules() =>
      _rows(HostApi.modulesList(), mitmModuleOf);

  Future<List<IconSet>> iconSets() => _rows(HostApi.iconSetsList(), iconSetOf);

  Future<List<CustomProxy>> customProxies() =>
      _rows(HostApi.proxiesList(), customProxyOf);

  Future<List<ProxyGroup>> proxyGroups(int profileId) =>
      _rows(HostApi.groupsList(profile: profileId), proxyGroupOf);

  Future<int> proxyGroupsCount(int profileId) =>
      _read(HostApi.groupsCount(profile: profileId), (json) => json! as int);

  Future<Set<String>> proxyGroupNames({int? except}) => _read(
    HostApi.groupsNames(except: except),
    (json) => Set<String>.from(json! as List),
  );

  Future<List<Rule>> globalRules() => _rows(HostApi.rulesList(), ruleOf);

  Future<List<Rule>> profileRules(int profileId) =>
      _rows(HostApi.rulesList(profile: profileId), ruleOf);

  Future<List<Rule>> addedRules(int profileId) =>
      _rows(HostApi.rulesAdded(profile: profileId), ruleOf);

  Future<List<int>> disabledRuleIds(int profileId) =>
      _read(HostApi.rulesDisabled(profile: profileId), _idsOf);

  Future<Map<int, String>> dialers(int profileId) => _read(
    HostApi.dialersList(profile: profileId),
    (json) => {
      for (final row in json! as List)
        if (row case {
          'proxy_id': final int proxy,
          'target': final String target,
        })
          proxy: target,
    },
  );

  /// The profiles with a group that takes proxies from the profile [name].
  Future<List<int>> proxyProviderUsers(String name) =>
      _read(HostApi.groupsUsers(name: name), _idsOf);

  Future<List<int>> ruleSetUsers(String name) =>
      _read(HostApi.ruleSetsUsers(name: name), _idsOf);

  /// The custom profiles that name one of the app's proxies in [names].
  Future<List<int>> proxyUsers(Set<String> names) =>
      _read(HostApi.proxiesUsers(names: names.toList()), _idsOf);

  Future<OverrideNames> overrideNames(ProfileOverrides overrides) =>
      _read(HostApi.overridesNames(overrides: overridesRow(overrides)), (json) {
        final names = json! as JsonMap;
        return (
          ruleSets: List<String>.from(names['rule_sets'] as List),
          dns: List<String>.from(names['dns'] as List),
          ntp: names['ntp'] as String?,
        );
      });

  /// The icons used before whose URL holds [text], the last used first.
  Future<List<String>> usedIcons(String text) =>
      _rows(HostApi.iconsFind(text: text), (row) => row['url']! as String);

  Future<bool> usageRecorded() =>
      _read(HostApi.usageRecorded(), (json) => json! as bool);

  Future<Map<int, UsageSum>> usageHours(int day) =>
      _read(HostApi.usageHours(day: day), _sumsOf);

  /// By the day, both [from] and [to] included, of all or what passed [within].
  Future<Map<int, UsageSum>> usageDays(int from, int to, {UsageItem? within}) =>
      _read(HostApi.usageDays(from: from, to: to, within: within), _sumsOf);

  Future<int> usageNameCount(UsageDimension dimension, int from, int to) =>
      _read(
        HostApi.usageNameCount(dimension: dimension, from: from, to: to),
        (json) => json! as int,
      );

  /// The unknown name, if any, comes last in either direction. A name kept
  /// holds every one of [terms], ASCII case aside.
  Future<List<UsageRank>> usageRanking(
    UsageDimension dimension,
    int from,
    int to, {
    UsageItem? within,
    List<String> terms = const [],
    int? limit,
    UsageOrder order = UsageOrder.total,
    bool ascending = false,
  }) => _read(
    HostApi.usageRanking(
      dimension: dimension,
      from: from,
      to: to,
      within: within,
      terms: terms,
      limit: limit,
      order: order,
      ascending: ascending,
    ),
    (json) => (json! as List).map(_rankOf).toList(),
  );
}

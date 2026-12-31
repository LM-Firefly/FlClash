import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/converter.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'generated/host_api.dart' show ModuleRead;

/// Reads rows as `services/host` answers them: objects by column name, a JSON
/// column as the JSON it holds. It already left out what it could not read.
List<T> rowsOf<T>(Object? json, T Function(JsonMap row) read) => [
  for (final row in json! as List) read(row as JsonMap),
];

DateTime _timeOf(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

DateTime? _timeOrNull(Object? seconds) =>
    seconds == null ? null : _timeOf(seconds as int);

bool _flagOf(Object? value) => value == 1;

Map<String, String> _textsOf(Object? value) =>
    Map<String, String>.from(value as Map? ?? const {});

ProfileOverrides _overridesOf(Object? value) => value == null
    ? const ProfileOverrides()
    : decodeOrRestoreDefault(
        'profile overrides',
        () => ProfileOverrides.safeFromJson(value as JsonMap),
        () => const ProfileOverrides(),
      );

Profile profileOf(JsonMap row) => Profile(
  id: row['id'] as int,
  type: ProfileType.values.byName(row['type'] as String),
  label: row['label'] as String,
  currentGroupName: row['current_group_name'] as String?,
  url: row['url'] as String,
  ageSecretKey: row['age_secret_key'] as String? ?? '',
  lastUpdateDate: _timeOrNull(row['last_update_date']),
  autoUpdateDuration: Duration(
    milliseconds: row['auto_update_duration_millis'] as int,
  ),
  subscriptionInfo: switch (row['subscription_info']) {
    final JsonMap info => SubscriptionInfo.fromJson(info),
    _ => null,
  },
  autoUpdate: _flagOf(row['auto_update']),
  trustInbounds: _flagOf(row['trust_inbounds']),
  selectedMap: _textsOf(row['selected_map']),
  unfoldSet: Set<String>.from(row['unfold_set'] as List),
  scriptId: row['script_id'] as int?,
  exitTargets: _textsOf(row['exit_targets']),
  order: row['order'] as int?,
  overrides: _overridesOf(row['overrides']),
);

Rule ruleOf(JsonMap row) => Rule(
  id: row['id'] as int,
  profileId: row['profile_id'] as int?,
  ruleAction: RuleAction.values.byName(row['rule_action'] as String),
  content: row['content'] as String?,
  ruleTarget: row['rule_target'] as String?,
  ruleProvider: row['rule_provider'] as String?,
  subRule: row['sub_rule'] as String?,
  noResolve: _flagOf(row['no_resolve']),
  src: _flagOf(row['src']),
  customExit: _flagOf(row['custom_exit']),
);

ProxyGroup proxyGroupOf(JsonMap row) => decodeSalvaging(
  'proxy group options',
  row['definition'] as JsonMap,
  (options) => ProxyGroup.fromJson({
    ...options,
    'profileId': row['profile_id'],
    for (final key in ['id', 'name', 'type', 'proxies', 'use']) key: row[key],
  }),
);

final _proxyFields = ProxyField.values.asNameMap();

CustomProxy customProxyOf(JsonMap row) => CustomProxy(
  id: row['id'] as int,
  definition: row['definition'] as JsonMap,
  emptyOptions: {
    for (final name in row['empty_options'] as List? ?? const [])
      ?_proxyFields[name],
  },
);

Script scriptOf(JsonMap row) => Script(
  id: row['id'] as int,
  label: row['label'] as String,
  lastUpdateTime: _timeOf(row['last_update_time'] as int),
  url: row['url'] as String?,
  order: row['order'] as int?,
);

ClashProvider ruleSetOf(JsonMap row) => ClashProvider(
  id: row['id'] as int,
  label: row['label'] as String,
  url: row['url'] as String,
  behavior: RuleProviderBehavior.values.byName(row['behavior'] as String),
  format: RuleProviderFormat.values.byName(row['format'] as String),
  order: row['order'] as int?,
);

MitmModule mitmModuleOf(JsonMap row) => MitmModule(
  id: row['id'] as int,
  name: row['name'] as String,
  description: row['description'] as String,
  url: row['url'] as String?,
  userAgent: row['user_agent'] as String?,
  icon: row['icon'] as String?,
  enabled: _flagOf(row['enabled']),
  order: row['order'] as int?,
  arguments: _textsOf(row['arguments']),
  resources: _textsOf(row['resources']),
  system: row['system'] as String?,
  scripts: row['scripts'] as int,
  asksConsent: _flagOf(row['asks_consent']),
  accepted: switch (row['accepted']) {
    null => null,
    final value => _flagOf(value),
  },
  lastUpdateTime: _timeOf(row['last_update_time'] as int),
);

IconSet iconSetOf(JsonMap row) => IconSet(
  id: row['id'] as int,
  name: row['name'] as String,
  url: row['url'] as String,
  icons: [
    for (final icon in row['icons'] as List)
      IconSetIcon.fromJson(icon as JsonMap),
  ],
  lastUpdateTime: _timeOrNull(row['last_update_time']),
  order: row['order'] as int?,
);

int? _secondsOf(DateTime? time) =>
    time == null ? null : time.millisecondsSinceEpoch ~/ 1000;

/// The rows as `services/host` takes them, in full. It sets the columns that
/// place a row in its list itself, and derives `extend_type`.
JsonMap profileRow(Profile profile) => {
  'id': profile.id,
  'type': profile.type.name,
  'label': profile.label,
  'current_group_name': profile.currentGroupName,
  'url': profile.url,
  'age_secret_key': profile.ageSecretKey.isEmpty ? null : profile.ageSecretKey,
  'last_update_date': _secondsOf(profile.lastUpdateDate),
  'auto_update_duration_millis': profile.autoUpdateDuration.inMilliseconds,
  'subscription_info': profile.subscriptionInfo?.toJson(),
  'auto_update': profile.autoUpdate,
  'trust_inbounds': profile.trustInbounds,
  'selected_map': profile.selectedMap,
  'unfold_set': profile.unfoldSet.toList(),
  'script_id': profile.scriptId,
  'exit_targets': profile.exitTargets,
  'order': profile.order,
  'overrides': overridesRow(profile.overrides),
};

Object? overridesRow(ProfileOverrides overrides) =>
    overrides == const ProfileOverrides() ? null : _plain(overrides.toJson());

/// Only what the file brought, since the host keeps the rest as it is.
JsonMap importedOverridesRow(
  ProfileOverrides overrides, {
  required bool bringsRouting,
}) {
  final row = _plain(overrides.toJson());
  return {
    for (final key in [
      if (bringsRouting) ...['proxy-providers', 'profile-proxies'],
      if (overrides.dnsOverrideKeys.isNotEmpty) ...['dns', 'dns-override-keys'],
      if (overrides.snifferOverrideKeys.isNotEmpty) ...[
        'sniffer',
        'sniffer-override-keys',
      ],
      if (overrides.ntpOverrideKeys.isNotEmpty) ...['ntp', 'ntp-override-keys'],
    ])
      key: row[key],
  };
}

JsonMap providerOptionsRow(ProxyProviderOptions options) =>
    _plain(options.toJson());

JsonMap ruleRow(Rule rule) => {
  'id': rule.id,
  'rule_action': rule.ruleAction.name,
  'content': rule.content,
  'rule_target': rule.ruleTarget,
  'rule_provider': rule.ruleProvider,
  'sub_rule': rule.subRule,
  'no_resolve': rule.noResolve,
  'src': rule.src,
  'custom_exit': rule.customExit,
};

const _groupColumns = {'profileId', 'id', 'name', 'type', 'proxies', 'use'};

JsonMap proxyGroupRow(ProxyGroup group) => {
  'id': group.id,
  'name': group.name,
  'type': group.type.value,
  'proxies': group.proxies,
  'use': group.use,
  'definition': _plain({
    for (final MapEntry(:key, :value) in group.toJson().entries)
      if (value != null && !_groupColumns.contains(key)) key: value,
  }),
};

JsonMap customProxyRow(CustomProxy proxy) => {
  'id': proxy.id,
  'definition': proxy.definition,
  'empty_options': [for (final field in proxy.emptyOptions) field.name],
};

JsonMap scriptRow(Script script) => {
  'id': script.id,
  'label': script.label,
  'last_update_time': _secondsOf(script.lastUpdateTime),
  'url': script.url,
  'order': script.order,
};

JsonMap ruleSetRow(ClashProvider ruleSet) => {
  'id': ruleSet.id,
  'label': ruleSet.label,
  'url': ruleSet.url,
  'behavior': ruleSet.behavior.name,
  'format': ruleSet.format.name,
  'order': ruleSet.order,
};

/// Whether it is on and what it asks for come from its text, not its row.
JsonMap mitmModuleRow(MitmModule module) => {
  'id': module.id,
  'name': module.name,
  'description': module.description,
  'url': module.url,
  'user_agent': module.userAgent,
  'icon': module.icon,
  'arguments': module.arguments,
  'resources': module.resources,
  'system': module.system,
  'last_update_time': _secondsOf(module.lastUpdateTime),
};

JsonMap mitmModuleConsent(MitmModule module) => {
  'enabled': module.enabled,
  'accepted': module.accepted,
  'scripts': module.scripts,
  'asks_consent': module.asksConsent,
};

extension MitmModuleRead on MitmModule {
  /// What its text was found to do, from which the host decides on consent.
  ModuleRead get read => ModuleRead(scripts: scripts, asksConsent: asksConsent);
}

JsonMap iconSetRow(IconSet set) => {
  'id': set.id,
  'name': set.name,
  'url': set.url,
  'icons': [for (final icon in set.icons) icon.toJson()],
  'last_update_time': _secondsOf(set.lastUpdateTime),
  'order': set.order,
};

/// Generated `toJson`s leave what they nest as it is.
JsonMap _plain(JsonMap value) => json.decode(json.encode(value)) as JsonMap;

const _equality = DeepCollectionEquality();

/// Null where there is nothing of the kind.
typedef RowChanges = ({JsonMap? set, List<String>? unset});

/// What turns [before] into [after], down to the keys of its JSON columns, so
/// a key this build does not know stays as it is.
RowChanges rowChanges(JsonMap before, JsonMap after) {
  final set = <String, Object?>{};
  final unset = <String>[];
  void compare(String path, Object? from, Object? to) {
    if (from is! Map || to is! Map) {
      if (!_equality.equals(from, to)) {
        set[path] = to;
      }
      return;
    }
    // The Core matches these in their order, and a key set alone goes last.
    if (path.endsWith('nameserver-policy') &&
        !_equality.equals(from.keys.toList(), to.keys.toList())) {
      set[path] = to;
      return;
    }
    for (final key in {...from.keys, ...to.keys}) {
      final name = '$key'.replaceAll('~', '~0').replaceAll('/', '~1');
      final next = '$path/$name';
      if (!to.containsKey(key)) {
        unset.add(next);
      } else if (!from.containsKey(key)) {
        set[next] = to[key];
      } else {
        compare(next, from[key], to[key]);
      }
    }
  }

  for (final MapEntry(key: column, :value) in after.entries) {
    compare(column, before[column], value);
  }
  return (set: set.isEmpty ? null : set, unset: unset.isEmpty ? null : unset);
}

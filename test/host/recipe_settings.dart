import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/converter.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/settings.dart';
import 'package:fl_clash/models/models.dart';

import 'settings_cases.dart';

/// The names, defaults and order of what a profile sets for itself, and what
/// each value reads as when it is given one of the probes.
JsonMap settingsSample() {
  final models = {
    'overrides': (JsonMap json) => {
      'tailscale-dialer-proxy': null,
      ..._jsonOf(ProfileOverrides.safeFromJson(json)),
    },
    'provider': _salvaging(ProxyProviderOptions.fromJson),
    'sniff': (JsonMap json) => {
      'override-destination': null,
      ..._salvaging(SnifferConfig.fromJson)(json),
    },
    'group': _salvaging(
      (json) =>
          ProxyGroup.fromJson({...json, 'id': 1, 'name': '', 'type': 'select'}),
    ),
  };
  final probes = [
    true,
    false,
    7,
    7.5,
    'x',
    ..._words(),
    ['x'],
    [7],
    {'x': 'y'},
    {'x': 7},
    ..._overrideKeys.values,
  ];
  return {
    for (final MapEntry(key: name, value: read) in models.entries)
      name: read(const {}),
    'keys': {
      ..._overrideKeys,
      'refused empty dns': _paths(DnsOverrideKey.refusedEmpty),
    },
    'probes': probes,
    'taken': {
      for (final MapEntry(key: name, value: read) in models.entries)
        name: _taken(read, probes),
    },
  };
}

/// The same for the settings of the app.
JsonMap everySetting() {
  final read = _salvaging(
    (json) => {
      for (final topic in _settings)
        topic.name: topic.decode(
          json.containsKey(topic.name) ? json[topic.name] : _absent(topic),
        ),
    },
  );
  return {
    'settings': read(const {}),
    'probes': settingProbes,
    'taken': _taken(read, settingProbes),
  };
}

final _settings = <HostTopic<Object?>>[
  currentProfileTopic,
  hotKeysTopic,
  appSettingTopic,
  davTopic,
  networkTopic,
  vpnTopic,
  themeTopic,
  proxiesStyleTopic,
  windowTopic,
  patchClashTopic,
  onDemandTopic,
  tailscaleTopic,
  mcpTopic,
];

Object? _absent(HostTopic<Object?> topic) => switch (topic) {
  _ when topic == currentProfileTopic || topic == davTopic => null,
  _ when topic == hotKeysTopic => const <Object?>[],
  _ when topic == themeTopic => const {'primaryColor': defaultPrimaryColor},
  _ => const <String, Object?>{},
};

final settingProbes = <Object?>[
  true,
  false,
  7,
  7.5,
  'x',
  ...{..._words(), for (final words in otherWords.values) ...words.nonNulls},
  ['x'],
  [7],
  {'x': 'y'},
  {'x': 7},
  for (final keys in _overrideKeys.values) keys,
  ['currentOutbound'],
  ['usageToday'],
  ['trafficStatistics', 'x', 'trafficStatistics'],
  [for (final widget in DashboardWidget.values) widget.name],
  [
    {'action': 'view'},
  ],
  [
    {'label': 'x', 'regex': 'x'},
  ],
  [
    {'ssid': 'x', 'action': 'pause'},
  ],
  {
    'x': {'x': 7},
  },
  {'uri': 'x', 'user': 'x'},
  {
    'dns': {'status': 'x'},
  },
];

final _overrideKeys = {
  'dns': _paths(DnsOverrideKey.values),
  'normal dns': _paths(DnsOverrideKey.normalProfileKeys),
  'ntp': _paths(NtpOverrideKey.values),
  'sniffer': _paths(SnifferOverrideKey.values),
  'tun': _paths(TunOverrideKey.values),
  'general': _paths(GeneralOverrideKey.values),
};

typedef _Read = JsonMap Function(JsonMap json);

JsonMap _jsonOf(Object model) => jsonDecode(jsonEncode(model)) as JsonMap;

_Read _salvaging(Object Function(JsonMap json) decode) =>
    (json) => _jsonOf(decodeSalvaging('sample', json, decode));

List<String> _paths(Iterable<OverrideKey> keys) => [
  for (final key in keys) key.path,
];

/// Every word a setting may be one of.
Set<Object?> _words() => {
  for (final (key, values) in [
    ('mode', [for (final it in Mode.values) PatchClashConfig(mode: it)]),
    (
      'log-level',
      [for (final it in LogLevel.values) PatchClashConfig(logLevel: it)],
    ),
    (
      'find-process-mode',
      [
        for (final it in FindProcessMode.values)
          PatchClashConfig(findProcessMode: it),
      ],
    ),
    (
      'interface-name-mode',
      [
        for (final it in InterfaceNameMode.values)
          PatchClashConfig(interfaceNameMode: it),
      ],
    ),
    (
      'cache-algorithm',
      [for (final it in DnsCacheAlgorithm.values) Dns(cacheAlgorithm: it)],
    ),
    ('enhanced-mode', [for (final it in DnsMode.values) Dns(enhancedMode: it)]),
    (
      'fake-ip-filter-mode',
      [for (final it in FakeIpFilterMode.values) Dns(fakeIpFilterMode: it)],
    ),
    (
      'ip-version',
      [for (final it in IpVersion.values) ProviderOverride(ipVersion: it)],
    ),
    (
      'strategy',
      [
        for (final it in LoadBalanceStrategy.values)
          ProxyGroup(id: 1, name: '', type: GroupType.Selector, strategy: it),
      ],
    ),
  ])
    for (final model in values) _jsonOf(model)[key],
  ...congestionControllers,
};

/// By the path of each value, the JSON of what it reads as for each probe, by
/// index, that changes it.
JsonMap _taken(_Read read, List<Object?> probes) {
  const equality = DeepCollectionEquality();
  final taken = <String, Object?>{};
  void visit(List<String> path, Object? value) {
    if (value is Map<String, Object?> && value.isNotEmpty) {
      value.forEach((key, value) => visit([...path, key], value));
      return;
    }
    final changes = <String, Object?>{};
    for (final (index, probe) in probes.indexed) {
      final given = path.reversed.fold(probe, (value, key) => {key: value});
      Object? found = read(given as JsonMap);
      for (final key in path) {
        found = (found as JsonMap)[key];
      }
      if (!equality.equals(found, value)) {
        changes['$index'] = found;
      }
    }
    taken[path.join('/')] = jsonEncode(changes);
  }

  read(const {}).forEach((key, value) => visit([key], value));
  return taken;
}
